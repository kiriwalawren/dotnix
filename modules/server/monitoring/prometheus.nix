{
  flake.modules.nixos.homelab = { config, ... }: {
    system.backup.exclude = [ "/var/lib/${config.services.prometheus.stateDir}" ];

    # No scrape configs: every server's Alloy pushes its metrics here via remote write
    services.prometheus = {
      enable = true;
      port = 9090;
      retentionTime = "30d";
      extraFlags = [ "--web.enable-remote-write-receiver" ];
    };
  };
}
