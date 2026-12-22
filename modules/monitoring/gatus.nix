{ config, lib, ... }:
let
  subdomain = "status";
  vps = config.flake.nixosConfigurations.vps.config;
  inherit (config.dns) records servers;
  inherit (config.monitoring) checks;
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

      mkCheck = group: vhost: name: check: {
        inherit name group;
        url = "https://${vhost}${check.path or "/"}";
        interval = "1m";
        client.ignore-redirect = true;
        conditions = check.conditions or [ "[STATUS] < 500" ];
      };

      # Every site gets a check: nginx answers 502/504 when the app behind it is down, so anything
      # below 500 means it responded. A `monitoring.checks` entry named after the site replaces it;
      # entries with other names that point at the site are added alongside.
      siteChecks =
        group: vhost:
        let
          site = lib.removeSuffix ".${ddns.domain}" vhost;
          own = checks.${site} or null;
          extra = lib.filterAttrs (name: c: name != site && c.subdomain == site) checks;
        in
        [ (mkCheck group vhost site (if own != null && own.subdomain == site then own else { })) ]
        ++ lib.mapAttrsToList (mkCheck group vhost) extra;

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

      # Every AdGuard Home instance (dns.nix), over the tailnet (the ACL lets tagged devices reach tag:dns:53)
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
            lib.concatMap (siteChecks "homelab") (siteNames config.services.nginx.virtualHosts)
            ++ lib.concatMap (siteChecks "vps") vpsSites
            ++ map dnsEndpoint (lib.attrNames servers)
            ++ map (e: { interval = "1m"; } // e) [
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
