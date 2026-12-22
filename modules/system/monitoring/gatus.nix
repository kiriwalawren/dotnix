{ config, lib, ... }:
let
  subdomain = "status";
  inherit (config.dns) records servers;
  inherit (config.monitoring) checks;
in
{
  dns.records.${subdomain}.host = "homelab";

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
      # below 500 means it responded. A `monitoring.checks` entry named after the site replaces it
      # (or turns it off with `enable = false`); entries with other names that point at the site
      # are added alongside.
      siteChecks =
        site: host:
        let
          vhost = "${site}.${ddns.domain}";
          own = checks.${site} or null;
          extra = lib.filterAttrs (name: c: name != site && c.subdomain == site) checks;
        in
        lib.optional (own == null || own.enable) (
          mkCheck host vhost site (if own != null && own.subdomain == site then own else { })
        )
        ++ lib.mapAttrsToList (mkCheck host vhost) extra;

      # Sites come from `dns.records` (dns.nix), as subdomain -> host serving it: every public site,
      # and the private ones on this host. Other hosts' private sites resolve to their tailnet IPs,
      # which this host (a tagged device) may not reach on 443.
      sites = lib.mapAttrs (_: r: r.host) (
        removeAttrs (lib.filterAttrs (
          _: r: r.visibility == "public" || r.host == config.networking.hostName
        ) records) [ subdomain ] # not Gatus itself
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
            lib.concatLists (lib.mapAttrsToList siteChecks sites)
            ++ map dnsEndpoint (lib.attrNames servers)
            # Services with no website, registered by their own modules (`monitoring.localChecks`)
            ++ lib.mapAttrsToList (name: check: {
              inherit name;
              inherit (check) url conditions;
              group = config.networking.hostName;
              interval = "1m";
            }) config.monitoring.localChecks;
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
