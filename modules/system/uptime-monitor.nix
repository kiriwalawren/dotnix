{
  flake.modules.nixos.base =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.system.uptimeMonitor;
    in
    {
      options.system.uptimeMonitor.enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Whether to ping healthchecks.io with <hostname>-running every minute.";
      };

      config = lib.mkIf cfg.enable {
        sops.secrets."healthchecks/ping-key" = { };

        systemd.services.uptime-ping-healthchecks = {
          description = "Ping healthchecks.io uptime check";
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = pkgs.writeShellScript "uptime-ping-healthchecks" ''
              ${pkgs.curl}/bin/curl -fsS --retry 3 https://hc-ping.com/$(cat ${
                config.sops.secrets."healthchecks/ping-key".path
              })/${config.networking.hostName}-running
            '';
          };
        };

        systemd.timers.uptime-ping-healthchecks = {
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnBootSec = "1m";
            OnUnitActiveSec = "1m";
            # Default is 1min, which could stretch the interval to 2m and trip a 1m grace period
            AccuracySec = "1s";
          };
        };
      };
    };
}
