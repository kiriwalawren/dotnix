{
  flake.modules.nixos.homelab =
    { config, ... }:
    let
      inherit (config.system) ddns;
      subdomain = "notes";
      domain = "${subdomain}.${ddns.domain}";
      cfg = config.services.couchdb;
    in
    {
      sops.secrets."couchdb/admin-password" = { };

      # Keeps the admin password out of the nix store (adminPass would land in couchdb.ini).
      sops.templates."couchdb-admin.ini" = {
        owner = cfg.user;
        inherit (cfg) group;
        mode = "0440";
        content = ''
          [admins]
          ${cfg.adminUser} = ${config.sops.placeholder."couchdb/admin-password"}
        '';
      };

      system.backup.paths = [ cfg.databaseDir ];

      # Settings from obsidian-livesync utils/couchdb/provision.ts
      services.couchdb = {
        enable = true;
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
