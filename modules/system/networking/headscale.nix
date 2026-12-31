{ config, lib, ... }:
let
  # Public subdomain of the control server; clients log in through it
  subdomain = "headscale";
  inherit (config.dns) records servers;
  inherit (config.monitoring) ports;
  tailnetIps = config.tailscale.ips;
in
{
  # Tailnet IP of each host, read by the modules that need one. `dns.records`
  # (dns.nix) can only name these hosts.
  options.tailscale.ips = lib.mkOption {
    type = lib.types.attrsOf lib.types.str;
    readOnly = true;
    default = {
      homelab = "100.64.0.6";
      vps = "100.64.0.4";
      framework13 = "100.64.0.5";
      kiri-phone = "100.64.0.2";
    };
    description = "Tailnet IP of each host, as assigned by headscale.";
  };

  config.dns.records.${subdomain} = {
    host = "vps";
    visibility = "public";
  };

  # Headplane, served by vps's nginx under the headscale site
  config.monitoring.checks.headscale-admin = {
    inherit subdomain;
    path = "/admin/login";
    conditions = [ "[STATUS] == 200" ];
  };

  # Client on every host: Tailscale, logged in to headscale by default
  config.flake.modules.nixos.base =
    { config, pkgs, ... }:
    let
      cfg = config.system.tailscale;
      authKeySecret =
        if cfg.login-server == null then
          (if cfg.ephemeral then "tailscale-ephemeral-auth-key" else "tailscale-auth-key")
        else
          (if cfg.ephemeral then "headscale-ephemeral-auth-key" else "headscale-auth-key");
    in
    {
      options.system.tailscale = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
        };

        login-server = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = "https://${subdomain}.${config.system.ddns.domain}";
          description = "The URL of the control server. Leave `null` to default to Tailscale.";
        };

        mode = lib.mkOption {
          type = lib.types.enum [
            "client"
            "server"
          ];
          default = "client";
          description = ''
            Tailscale mode:
            - client: Regular Tailscale node (useRoutingFeatures = "client")
            - server: Exit node that advertises itself (useRoutingFeatures = "both" + --advertise-exit-node)
          '';
        };

        ephemeral = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Whether this is an ephemeral node (adds --force-reauth)";
        };

        exitNode = {
          enable = lib.mkEnableOption "use Tailscale exit node for VPN";

          node = lib.mkOption {
            type = lib.types.str;
            default = tailnetIps.homelab;
            description = "The Tailscale exit node to use (IP or unique node name, as required by --exit-node)";
          };
        };
      };

      config = lib.mkMerge [
        { services.headscale.settings.dns.base_domain = "hs.${config.system.ddns.domain}"; }

        (lib.mkIf cfg.enable {
          sops.secrets.${authKeySecret} = { };
          networking.firewall.trustedInterfaces = [ "tailscale0" ];

          services = {
            # resolved prevent DNS fighting between tailscale and NetworkManager
            resolved.enable = true;
            tailscale = {
              enable = true;
              authKeyFile = config.sops.secrets.${authKeySecret}.path;
              openFirewall = true;
              useRoutingFeatures = if cfg.mode == "server" then "both" else "client";
              extraUpFlags = [
                "--accept-routes=false"
                "--operator=${config.user.name}"
                "--exit-node=${if cfg.exitNode.enable then cfg.exitNode.node else ""}"
              ]
              ++ lib.optional (cfg.mode == "server") "--advertise-exit-node"
              ++ lib.optional (cfg.login-server != null) "--login-server=${cfg.login-server}"
              ++ lib.optional cfg.ephemeral "--force-reauth";
            };
          };

          systemd.services.tailscaled = {
            after = lib.optional config.services.adguardhome.enable "adguardhome.service";
            # wants, not requires: a switch restarting adguardhome would otherwise stop tailscaled and
            # drop remote deploys over the tailnet
            wants = lib.optional config.services.adguardhome.enable "adguardhome.service";
          };

          systemd.services.tailscale-operator = {
            description = "Set Tailscale operator";
            after = [ "tailscaled.service" ];
            wants = [ "tailscaled.service" ];
            wantedBy = [ "multi-user.target" ];
            serviceConfig = {
              Type = "oneshot";
              ExecStart = "${lib.getExe pkgs.tailscale} set --operator=${config.user.name}";
              RemainAfterExit = true;
            };
          };
        })
      ];
    };

  config.flake.modules.nixos.tailscale-server-mode.system.tailscale.mode = "server";

  # Control server: headscale (with Headplane) on vps
  config.flake.modules.nixos.vps = { config, pkgs, ... }: {
    sops.secrets."headplane/cookie-secret" = {
      owner = "headscale";
      group = "headscale";
    };
    sops.secrets."headplane/headscale-api-key" = {
      owner = "headscale";
      group = "headscale";
    };
    sops.secrets."pocket-id/headscale-client-secret" = {
      owner = "headscale";
      group = "headscale";
    };

    systemd.services.headscale = {
      after = [ "pocket-id.service" ];
      # wants, not requires: a failing pocket-id would otherwise take the tailnet's control server down
      wants = [ "pocket-id.service" ];
      # single restart instead of stop+start, so a switch never leaves the tailnet without control
      stopIfChanged = false;
      # OIDC is only set up at startup; give the issuer (pocket-id behind nginx) up to 60s, then start regardless
      serviceConfig.ExecStartPre = "-${
        lib.getExe (
          pkgs.writeShellApplication {
            name = "headscale-wait-for-pocket-id";
            runtimeInputs = [
              pkgs.curl
              pkgs.coreutils
            ];
            text = ''
              # wall-clock bound, well under systemd's 90s default start timeout
              while ((SECONDS < 60)); do
                curl -fsS -o /dev/null --max-time 2 \
                  ${config.system.auth.issuer}/.well-known/openid-configuration \
                  && exit 0
                sleep 1
              done
              exit 1
            '';
          }
        )
      }";
    };

    system.backup.paths = [ "/var/lib/headscale/" ];

    services.headscale = {
      enable = true;
      address = "127.0.0.1";
      port = 9090;
      settings = {
        # log.level = "debug";
        server_url = "https://${subdomain}.${config.system.ddns.domain}";

        policy = {
          mode = "file";
          path = builtins.toFile "acl-policy.json" (
            builtins.toJSON {
              tagOwners = {
                "tag:nixflix" = [ "kiriwalawren@" ];
                "tag:dns" = [ "kiriwalawren@" ];
                "tag:ci" = [ "kiriwalawren@" ];
              };

              acls = [
                # kiri can ssh into her tagged machines, or use http(s)
                {
                  action = "accept";
                  src = [ "kiriwalawren@" ];
                  dst = [
                    "tag:nixflix:22,80,443"
                    "tag:dns:22,80,443"
                  ];
                }

                # CI can ssh into kiri's and tagged devices
                {
                  action = "accept";
                  src = [ "tag:ci" ];
                  dst = [
                    "kiriwalawren@:22"
                    "autogroup:tagged:22"
                  ];
                }

                # CI pushes to niks3 on homelab, and nothing else over https
                {
                  action = "accept";
                  src = [ "tag:ci" ];
                  dst = [ "${tailnetIps.homelab}:443" ];
                }

                # all users can reach http(s) on 80 and 443
                {
                  action = "accept";
                  src = [ "autogroup:member" ];
                  dst = [ "tag:nixflix:80,443" ];
                }

                # all users can stream games (wolf; pairing PIN page is also behind nginx)
                {
                  action = "accept";
                  src = [ "autogroup:member" ];
                  dst = [ "tag:nixflix:47984,47989,47999,48010,48100,48200" ];
                }

                # all users and devices can reach DNS on dns-tagged machines
                {
                  action = "accept";
                  src = [
                    "autogroup:member"
                    "autogroup:tagged"
                  ];
                  dst = [ "tag:dns:53" ];
                }

                # vps and the laptop ship logs to homelab's loki and metrics to its prometheus, and
                # nothing else
                {
                  action = "accept";
                  src = [
                    tailnetIps.vps
                    tailnetIps.framework13
                  ];
                  dst = [
                    "${tailnetIps.homelab}:${toString ports.loki}"
                    "${tailnetIps.homelab}:${toString ports.prometheus}"
                  ];
                }

                # all users can route through exit nodes
                {
                  action = "accept";
                  src = [ "autogroup:member" ];
                  dst = [ "autogroup:internet:*" ];
                }
              ];
            }
          );
        };

        dns = {
          override_local_dns = true;
          magic_dns = true;
          # AdGuard Home instances (dns.nix)
          nameservers.global = map (host: tailnetIps.${host}) (lib.attrNames servers);
          # Private records from the global `dns.records` register (dns.nix)
          extra_records = lib.mapAttrsToList (subdomain: r: {
            name = "${subdomain}.${config.system.ddns.domain}";
            type = "A";
            value = tailnetIps.${r.host};
          }) (lib.filterAttrs (_: r: r.visibility == "private") records);
        };

        oidc = {
          # fall back to CLI auth instead of exiting; hosts and CI log in with pre-auth keys
          only_start_if_oidc_is_available = false;
          inherit (config.system.auth) issuer;
          client_id = config.system.auth.headscaleClientId;
          client_secret_path = config.sops.secrets."pocket-id/headscale-client-secret".path;
          scope = [
            "openid"
            "profile"
            "email"
            "groups"
          ];
          pkce = {
            enabled = true;
            method = "S256";
          };
        };
      };
    };

    services.headplane = {
      enable = true;
      # debug = true;

      settings = {
        server = {
          host = "127.0.0.1";
          port = 4040;
          base_url = "https://${subdomain}.${config.system.ddns.domain}";
          cookie_secret_path = config.sops.secrets."headplane/cookie-secret".path;
          cookie_secure = true;
        };

        headscale = {
          api_key_path = config.sops.secrets."headplane/headscale-api-key".path;
          config_path = config.services.headscale.configFile;
          public_url = "https://${subdomain}.${config.system.ddns.domain}";
        };

        integration.agent.enabled = true;

        oidc = {
          enabled = true;
          inherit (config.system.auth) issuer;
          use_pkce = true;
          client_id = config.system.auth.headscaleClientId;
          client_secret_path = config.sops.secrets."pocket-id/headscale-client-secret".path;
        };
      };
    };

    services.nginx.virtualHosts."${subdomain}.${config.system.ddns.domain}" = {
      useACMEHost = config.system.ddns.domain;
      forceSSL = true;

      locations = {
        "/" = {
          proxyPass = "http://127.0.0.1:${toString config.services.headscale.port}";
          recommendedProxySettings = true;
          proxyWebsockets = true;
          # Tailscale's control/Noise traffic, not browser requests: CrowdSec still enforces IP bans
          # here, but the AppSec WAF is skipped (crowdsec.nix)
          extraConfig = ''
            set $crowdsec_disable_appsec 1;
            proxy_buffering off;
            add_header Strict-Transport-Security "max-age=15552000; includeSubDomains" always;
          '';
        };

        "/admin" = {
          proxyPass = "http://127.0.0.1:${toString config.services.headplane.settings.server.port}";
          recommendedProxySettings = true;
          extraConfig = ''
            proxy_buffering off;
          '';
        };
      };
    };
  };
}
