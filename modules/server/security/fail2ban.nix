{
  # Fail2Ban on the only internet-facing server, alongside CrowdSec (crowdsec.nix); both ban through
  # nftables in their own tables
  flake.modules.nixos.vps = {
    services.fail2ban = {
      enable = true;

      # Tailnet peers (Gatus probes, admins) are never banned, matching the GeoIP bypass in crowdsec.nix
      ignoreIP = [ "100.64.0.0/10" ];

      # The module defaults every jail to `backend = systemd`, but nginx logs to files, so these jails
      # read /var/log/nginx/*access.log (fail2ban's paths-common.conf `nginx_access_log`) instead
      jails = {
        # 400s: malformed requests from scanners
        nginx-bad-request.settings = {
          enabled = true;
          backend = "auto";
        };

        # 404s on well-known exploit paths (phpmyadmin, wp-login, ...). Every site here is a proxy, so
        # those 404s come back from the app and land in the access log, not the error log the stock
        # jail reads
        nginx-botsearch.settings = {
          enabled = true;
          backend = "auto";
          logpath = "%(nginx_access_log)s";
        };
      };
    };
  };
}
