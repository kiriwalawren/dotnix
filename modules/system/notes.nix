{ config, lib, ... }:
let
  inherit (config) notes;

  # Shared by the CouchDB server and the LiveSync clients
  subdomain = "notes";
  adminUser = "admin";
  passwordSecret = "couchdb/admin-password";
in
{
  config.dns.records.${subdomain}.host = "homelab";
  # /_up answers without a login (require_valid_user_except_for_up below)
  config.monitoring.checks.${subdomain} = {
    path = "/_up";
    conditions = [
      "[STATUS] == 200"
      "[BODY].status == ok"
    ];
  };

  # Flake-level so Home Manager, NixOS and Nixvim modules can all read them.
  options.notes = {
    vault = lib.mkOption {
      type = lib.types.str;
      default = "Documents/Notes";
      description = "Obsidian vault path, relative to the home directory.";
    };

    dailyNotes = {
      folder = lib.mkOption {
        type = lib.types.str;
        default = "Journals";
        description = "Vault folder holding daily notes.";
      };

      dateFormat = lib.mkOption {
        type = lib.types.str;
        default = "YYYY-MM-DD";
        description = "Daily note file name format (moment.js tokens; used by Journal View and obsidian.nvim).";
      };
    };
  };

  # Client: LiveSync CLI daemon on every host (vps opts out)
  config.flake.modules.homeManager.base =
    {
      config,
      lib,
      osConfig,
      pkgs,
      ...
    }:
    let
      cfg = config.notes.sync;
      dataDir = "${config.xdg.dataHome}/livesync-cli";
      vaultPath = "${config.home.homeDirectory}/${notes.vault}";
      secretPath = name: config.sops.secrets.${name}.path;

      baseSettings = pkgs.writeText "livesync-cli-settings.json" (
        builtins.toJSON (
          {
            couchDB_URI = cfg.url;
            couchDB_USER = cfg.user;
            couchDB_DBNAME = cfg.database;
          }
          // cfg.settings
        )
      );

      # Writable copy: the CLI rewrites settings.json when it migrates them.
      # Start from `init-settings` (new-vault defaults); unset keys otherwise
      # fall back to older built-in defaults.
      prepare = pkgs.writeShellScript "livesync-cli-prepare" ''
        set -euo pipefail
        settings=${dataDir}/settings.json
        fetched=${dataDir}/.fetched
        mkdir -p ${dataDir}
        umask 077
        tmp=$(mktemp -d)
        trap 'rm -rf "$tmp"' EXIT
        (cd "$tmp" && ${lib.getExe pkgs.livesync-cli} init-settings "$tmp/defaults.json" >/dev/null)
        # Fetch picks the local database suffix; keep it across rewrites.
        if [ -f "$settings" ]; then
          ${lib.getExe pkgs.jq} '{additionalSuffixOfDatabaseName} | with_entries(select(.value != null))' "$settings" > "$tmp/keep.json"
        else
          echo '{}' > "$tmp/keep.json"
        fi
        ${lib.getExe pkgs.jq} \
          --slurpfile base ${baseSettings} \
          --slurpfile keep "$tmp/keep.json" \
          --rawfile password ${secretPath cfg.secrets.password} \
          --rawfile passphrase ${secretPath cfg.secrets.passphrase} \
          --rawfile idKey ${secretPath cfg.secrets.idDerivationKey} \
          '. + $base[0] + $keep[0] + {
            couchDB_PASSWORD: ($password | rtrimstr("\n")),
            passphrase: ($passphrase | rtrimstr("\n")),
            encryptedIdDerivationKey: ($idKey | rtrimstr("\n"))
          }' "$tmp/defaults.json" > "$settings"
        if [ -e "$fetched" ]; then
          ${lib.getExe pkgs.livesync-cli} ${dataDir} --settings "$settings" sync
        else
          # First run: reset the local database from the server, which also gets
          # this device accepted by a remote locked after a rebuild.
          ${lib.getExe pkgs.livesync-cli} ${dataDir} --settings "$settings" fetch --force --vault ${vaultPath}
          touch "$fetched"
        fi
      '';
    in
    {
      options.notes = {
        sync = {
          enable = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Sync the vault with the LiveSync CLI daemon instead of the Obsidian plugin. Hosts opt out by setting it to false.";
          };

          url = lib.mkOption {
            type = lib.types.str;
            default = "https://${subdomain}.${osConfig.system.ddns.domain}";
            description = "CouchDB server URL.";
          };

          database = lib.mkOption {
            type = lib.types.str;
            default = "notes";
            description = "CouchDB database name.";
          };

          user = lib.mkOption {
            type = lib.types.str;
            default = adminUser;
            description = "CouchDB user.";
          };

          secrets = {
            password = lib.mkOption {
              type = lib.types.str;
              default = passwordSecret;
              description = "sops key holding the CouchDB password.";
            };

            passphrase = lib.mkOption {
              type = lib.types.str;
              default = "obsidian/livesync-passphrase";
              description = "sops key holding the end-to-end encryption passphrase.";
            };

            idDerivationKey = lib.mkOption {
              type = lib.types.str;
              default = "obsidian/livesync-id-derivation-key";
              description = "sops key holding the plugin's `encryptedIdDerivationKey` value.";
            };
          };

          settings = lib.mkOption {
            type = lib.types.attrsOf lib.types.anything;
            description = "Extra LiveSync settings; must match the other devices' database format.";
          };
        };
      };

      config = lib.mkIf cfg.enable {
        notes.sync.settings = lib.mapAttrs (_: lib.mkDefault) {
          isConfigured = true;
          # The daemon only follows the _changes feed with liveSync on.
          liveSync = true;
          syncOnStart = true;
          # Mismatches in these pause sync until resolved by hand.
          encrypt = true;
          E2EEAlgorithm = "v2";
          usePathObfuscation = true;
          idDerivationVersion = 1;
          handleFilenameCaseSensitive = false;
          pathNormalizationVersion = 1;
          hashAlg = "xxhash64";
          chunkSplitterVersion = "v3-rabin-karp";
        };

        sops.secrets = lib.genAttrs [
          cfg.secrets.password
          cfg.secrets.passphrase
          cfg.secrets.idDerivationKey
        ] (_: { });

        # For conflict work (`info`, `resolve`).
        home.packages = [ pkgs.livesync-cli ];

        systemd.user.services.livesync-cli = {
          Unit = {
            Description = "Self-hosted LiveSync daemon for ${notes.vault}";
            After = [
              "network-online.target"
              "sops-nix.service"
            ];
            Wants = [
              "network-online.target"
              "sops-nix.service"
            ];
          };
          Service = {
            ExecStartPre = "${prepare}";
            ExecStart = "${lib.getExe pkgs.livesync-cli} ${dataDir} --settings ${dataDir}/settings.json daemon --vault ${vaultPath}";
            Restart = "on-failure";
            RestartSec = 10;
            TimeoutStartSec = 300;
            LimitNOFILE = 65536;
          };
          Install.WantedBy = [ "default.target" ];
        };
      };
    };

  # Server: CouchDB for Obsidian LiveSync
  config.flake.modules.nixos.homelab =
    { config, ... }:
    let
      inherit (config.system) ddns;
      domain = "${subdomain}.${ddns.domain}";
      cfg = config.services.couchdb;
    in
    {
      sops.secrets.${passwordSecret} = { };

      # Keeps the admin password out of the nix store (adminPass would land in couchdb.ini).
      sops.templates."couchdb-admin.ini" = {
        owner = cfg.user;
        inherit (cfg) group;
        mode = "0440";
        content = ''
          [admins]
          ${cfg.adminUser} = ${config.sops.placeholder.${passwordSecret}}
        '';
      };

      system.backup.paths = [ cfg.databaseDir ];

      # Settings from obsidian-livesync utils/couchdb/provision.ts
      services.couchdb = {
        enable = true;
        inherit adminUser;
        extraConfigFiles = [ config.sops.templates."couchdb-admin.ini".path ];
        extraConfig = {
          couchdb = {
            single_node = true;
            max_document_size = 50000000;
          };
          chttpd = {
            require_valid_user = true;
            # Lets /_up answer without a login, for gatus (chttpd_auth.erl party_mode_handler)
            require_valid_user_except_for_up = true;
            enable_cors = true;
            max_http_request_size = 4294967296;
          };
          chttpd_auth.require_valid_user = true;
          httpd = {
            WWW-Authenticate = ''Basic realm="couchdb"'';
            enable_cors = true;
          };
          cors = {
            credentials = true;
            origins = "app://obsidian.md,capacitor://localhost,http://localhost";
          };
        };
      };

      services.nginx.virtualHosts.${domain} = {
        forceSSL = true;
        useACMEHost = ddns.domain;

        locations."/" = {
          proxyPass = "http://127.0.0.1:${toString cfg.port}";
          recommendedProxySettings = true;
          extraConfig = ''
            proxy_buffering off;
            client_max_body_size 50M;
          '';
        };
      };
    };
}
