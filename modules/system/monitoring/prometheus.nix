let
  port = 9090;
  subdomain = "metricsink";
in
{
  monitoring.ports.prometheus = port;
  monitoring.subdomains.prometheus = subdomain;
  dns.records.${subdomain}.host = "homelab";
  # raw API port, not a website
  monitoring.checks.${subdomain}.enable = false;

  flake.modules.nixos.homelab = { config, ... }: {
    monitoring.localChecks.prometheus = {
      url = "http://127.0.0.1:${toString port}/-/ready";
      conditions = [ "[STATUS] == 200" ];
    };

    system.backup.exclude = [ "/var/lib/${config.services.prometheus.stateDir}" ];

    # No scrape configs: every server's Alloy pushes its metrics here via remote write
    services.prometheus = {
      enable = true;
      inherit port;
      retentionTime = "30d";
      extraFlags = [ "--web.enable-remote-write-receiver" ];
    };
  };
}
