let
  port = 9090;
  subdomain = "metricsink";
in
{
  monitoring.ports.prometheus = port;
  monitoring.subdomains.prometheus = subdomain;
  dns.records.${subdomain} = "homelab";

  flake.modules.nixos.homelab = { config, ... }: {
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
