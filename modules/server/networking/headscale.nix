{ lib, ... }: {
  flake.modules.nixos.base = { config, ... }: {
    options.tailscale.ips = {
      homelab = lib.mkOption {
        type = lib.types.str;
        default = "100.64.0.6";
        description = "IP Address of homelab.";
        readOnly = true;
      };

      vps = lib.mkOption {
        type = lib.types.str;
        default = "100.64.0.4";
        description = "IP Address of vps.";
        readOnly = true;
      };

      framework13 = lib.mkOption {
        type = lib.types.str;
        default = "100.64.0.5";
        description = "IP Address of framework13.";
        readOnly = true;
      };

      kiri-phone = lib.mkOption {
        type = lib.types.str;
        default = "100.64.0.2";
        description = "IP Address of Kiri's phone.";
        readOnly = true;
      };
    };

    config.services.headscale.settings.dns.base_domain = "hs.${config.system.ddns.domain}";
  };

  flake.modules.nixos.vps = { config, ... }: {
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

    system.ddns.subdomains = [ "headscale" ];

    systemd.services.headscale = {
      after = [ "pocket-id.service" ];
      requires = [ "pocket-id.service" ];
    };

    system.backup.paths = [ "/var/lib/headscale/" ];

    services.headscale = {
      enable = true;
      address = "127.0.0.1";
      port = 9090;
      settings = {
        # log.level = "debug";
        server_url = "https://headscale.${config.system.ddns.domain}";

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
                    config.tailscale.ips.vps
                    config.tailscale.ips.framework13
                  ];
                  dst = [
                    "${config.tailscale.ips.homelab}:3100"
                    "${config.tailscale.ips.homelab}:9090"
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
          nameservers.global = [
            config.tailscale.ips.homelab
            config.tailscale.ips.vps
          ];
          extra_records = [
            {
              name = "nzb.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "torrent.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "slskd.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "tv.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "anime.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "cleanup.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "movies.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "music.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "indexers.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "watch.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "request.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "photos.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "streamgames.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "vault.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "notes.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "logs.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "logsink.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "metricsink.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "ntfy.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "status.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
            {
              name = "dns.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.vps;
            }
            {
              name = "dns2.${config.system.ddns.domain}";
              type = "A";
              value = config.tailscale.ips.homelab;
            }
          ];
        };

        oidc = {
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
          base_url = "https://headscale.${config.system.ddns.domain}";
          cookie_secret_path = config.sops.secrets."headplane/cookie-secret".path;
          cookie_secure = true;
        };

        headscale = {
          api_key_path = config.sops.secrets."headplane/headscale-api-key".path;
          config_path = config.services.headscale.configFile;
          public_url = "https://headscale.${config.system.ddns.domain}";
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

    services.nginx.virtualHosts."headscale.${config.system.ddns.domain}" = {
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
