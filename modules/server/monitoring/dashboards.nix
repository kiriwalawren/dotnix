{ config, lib, ... }:
let
  # Every host shipping logs/metrics via alloy
  servers = lib.attrNames (lib.filterAttrs (_: cfg: cfg.modules ? base-server) config.configurations.nixos);

  loki = {
    type = "loki";
    uid = "loki";
  };

  logsDashboard = {
    title = "Server Logs";
    uid = "server-logs";
    schemaVersion = 41;
    refresh = "30s";
    time = {
      from = "now-1h";
      to = "now";
    };

    templating.list = [
      {
        name = "host";
        label = "Host";
        type = "custom";
        query = lib.concatStringsSep "," servers;
        multi = true;
        includeAll = true;
        current = {
          text = "All";
          value = "$__all";
        };
      }
      {
        name = "unit";
        label = "Unit (regex)";
        type = "textbox";
        query = ".+";
      }
    ];

    panels = [
      {
        id = 1;
        title = "Log volume by host";
        type = "timeseries";
        datasource = loki;
        gridPos = {
          x = 0;
          y = 0;
          w = 24;
          h = 7;
        };
        targets = [
          {
            refId = "A";
            datasource = loki;
            expr = ''sum by (host) (count_over_time({host=~"$host", unit=~"$unit"} [$__auto]))'';
            legendFormat = "{{host}}";
          }
        ];
      }
      {
        id = 2;
        title = "Errors and worse";
        type = "logs";
        datasource = loki;
        gridPos = {
          x = 0;
          y = 7;
          w = 24;
          h = 9;
        };
        options = {
          showTime = true;
          wrapLogMessage = true;
          enableLogDetails = true;
        };
        targets = [
          {
            refId = "A";
            datasource = loki;
            expr = ''{host=~"$host", unit=~"$unit", level=~"emerg|alert|crit|error"}'';
          }
        ];
      }
      {
        id = 3;
        title = "Logs";
        type = "logs";
        datasource = loki;
        gridPos = {
          x = 0;
          y = 16;
          w = 24;
          h = 20;
        };
        options = {
          showTime = true;
          wrapLogMessage = true;
          enableLogDetails = true;
        };
        targets = [
          {
            refId = "A";
            datasource = loki;
            expr = ''{host=~"$host", unit=~"$unit"}'';
          }
        ];
      }
    ];
  };
in
{
  flake.modules.nixos.homelab = { pkgs, ... }: {
    services.grafana.provision.dashboards.settings.providers = [
      {
        name = "nix";
        folder = "Nix";
        options.path = pkgs.linkFarm "grafana-dashboards" [
          {
            name = "node-exporter-full.json";
            # https://grafana.com/grafana/dashboards/1860-node-exporter-full/
            path = pkgs.fetchurl {
              name = "node-exporter-full-rev46.json";
              url = "https://grafana.com/api/dashboards/1860/revisions/46/download";
              sha256 = "18yfc6cji2yfbcc8xsbqdxxsxmg3qf5n9aadz40wkm1mqmfxr3g5";
            };
          }
          {
            name = "server-logs.json";
            path = pkgs.writeText "server-logs.json" (builtins.toJSON logsDashboard);
          }
        ];
      }
    ];
  };
}
