{ config, lib, ... }:
let
  subdomain = "status";
  vps = config.flake.nixosConfigurations.vps.config;
  inherit (config.dns) records;
in
{
  dns.records.${subdomain} = "homelab";

  flake.modules.nixos.homelab =
    { config, ... }:
    let
      inherit (config.system) ddns;
      inherit (config.tailscale) ips;
      domain = "${subdomain}.${ddns.domain}";
      port = 8085; # 8080 is sabnzbd's (nixflix default)

      # nginx answers 502/504 when the app behind it is down; anything below 500 means it responded
      endpoint = group: vhost: {
        name = lib.removeSuffix ".${ddns.domain}" vhost;
        inherit group;
        url = "https://${vhost}/";
        interval = "1m";
        client.ignore-redirect = true;
        conditions = [ "[STATUS] < 500" ];
      };

      siteNames =
        virtualHosts: lib.filter (vhost: vhost != "_" && vhost != domain) (lib.attrNames virtualHosts);

      # vps sites with a tailnet-only DNS record (the `dns.records` register) resolve to vps's tailnet IP,
      # which homelab (a tagged device) may not reach on 443; the public ones are checked over the internet
      vpsTailnetNames = lib.mapAttrsToList (subdomain: _: "${subdomain}.${ddns.domain}") (
        lib.filterAttrs (_: host: host == "vps") records
      );
      vpsSites = lib.filter (vhost: !lib.elem vhost vpsTailnetNames) (
        siteNames vps.services.nginx.virtualHosts
      );

      overrides = {
        # CouchDB (obsidian livesync); /_up answers without a login (couchdb.nix)
        notes = {
          url = "https://notes.${ddns.domain}/_up";
          conditions = [
            "[STATUS] == 200"
            "[BODY].status == ok"
          ];
        };
      };

      # Both AdGuard Home instances, over the tailnet (the ACL lets tagged devices reach tag:dns:53)
      dnsEndpoint = host: {
        name = "adguard";
        group = host;
        url = ips.${host};
        interval = "1m";
        dns = {
          query-name = "auth.${ddns.domain}";
          query-type = "A";
        };
        conditions = [ "[DNS_RCODE] == NOERROR" ];
      };
    in
    {
      services.gatus = {
        enable = true;
        settings = {
          web = {
            address = "127.0.0.1";
            inherit port;
          };
          metrics = true;
          # Over the unix socket with peer auth (no password): the DynamicUser is named gatus, matching
          # the role; the user is named explicitly since lib/pq can't look up a DynamicUser's name
          storage = {
            type = "postgres";
            path = "postgres://gatus@/gatus?host=/run/postgresql&sslmode=disable";
          };
          ui.title = "Status";

          endpoints =
            map (e: e // (overrides.${e.name} or { })) (
              map (endpoint "homelab") (siteNames config.services.nginx.virtualHosts)
              ++ map (endpoint "vps") vpsSites
            )
            ++ map dnsEndpoint [
              "homelab"
              "vps"
            ]
            ++ map (e: { interval = "1m"; } // e) [
              # Headplane, served by vps's nginx under the headscale site (headscale.nix)
              {
                name = "headscale-admin";
                group = "vps";
                url = "https://headscale.${ddns.domain}/admin/login";
                conditions = [ "[STATUS] == 200" ];
              }

              # Services with no nginx site of their own
              {
                # Only proves the port accepts connections. Immich's redis listens only on a unix
                # socket, which gatus can't check; the redis-down alert covers it.
                name = "postgres";
                group = "homelab";
                url = "tcp://127.0.0.1:${toString config.services.postgresql.settings.port}";
                conditions = [ "[CONNECTED] == true" ];
              }
              {
                # photos keeps loading when this is down, but smart search and face detection stop
                name = "immich-machine-learning";
                group = "homelab";
                url = "http://127.0.0.1:3003/ping";
                conditions = [
                  "[STATUS] == 200"
                  "[BODY] == pong"
                ];
              }
              {
                name = "loki";
                group = "homelab";
                url = "http://127.0.0.1:${toString config.services.loki.configuration.server.http_listen_port}/ready";
                conditions = [ "[STATUS] == 200" ];
              }
              {
                name = "prometheus";
                group = "homelab";
                url = "http://127.0.0.1:${toString config.services.prometheus.port}/-/ready";
                conditions = [ "[STATUS] == 200" ];
              }
              {
                name = "alloy";
                group = "homelab";
                url = "http://127.0.0.1:12345/-/ready";
                conditions = [ "[STATUS] == 200" ];
              }
            ];
        };
      };

      services.postgresql = {
        enable = true;
        ensureUsers = [
          {
            name = "gatus";
            ensureDBOwnership = true;
          }
        ];
        ensureDatabases = [ "gatus" ];
      };

      systemd.services.gatus = {
        after = [ "postgresql.target" ];
        requires = [ "postgresql.target" ];
      };

      services.nginx.virtualHosts.${domain} = {
        forceSSL = true;
        useACMEHost = ddns.domain;

        locations."/" = {
          proxyPass = "http://127.0.0.1:${toString port}";
          recommendedProxySettings = true;
        };
      };

      # Gatus results feed Grafana's endpoint-down alert (alerting.nix)
      environment.etc."alloy/gatus.alloy".text = ''
        prometheus.scrape "gatus" {
          targets    = [{__address__ = "127.0.0.1:${toString port}", job = "gatus"}]
          forward_to = [prometheus.remote_write.homelab.receiver]
        }
      '';
    };
}
