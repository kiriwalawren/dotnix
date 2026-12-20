{ config, lib, ... }:
let
  # Every host shipping logs/metrics via alloy: servers get it from base-server, others add it directly
  servers = lib.attrNames (
    lib.filterAttrs (
      _: cfg: cfg.modules ? base-server || cfg.modules ? alloy
    ) config.configurations.nixos
  );

  loki = {
    type = "loki";
    uid = "loki";
  };

  hostVariable = {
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
  };

  servicesDashboard =
    let
      selector = ''host=~"$host", unit=~"$unit"'';
      errors = ''level=~"emerg|alert|crit|error"'';

      timeseries = id: title: y: expr: {
        inherit id title;
        type = "timeseries";
        datasource = loki;
        gridPos = {
          inherit y;
          x = 0;
          w = 24;
          h = 8;
        };
        targets = [
          {
            refId = "A";
            datasource = loki;
            inherit expr;
            legendFormat = "{{unit}}";
          }
        ];
      };

      logs = id: title: y: h: expr: {
        inherit id title;
        type = "logs";
        datasource = loki;
        gridPos = {
          inherit y h;
          x = 0;
          w = 24;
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
            inherit expr;
          }
        ];
      };
    in
    {
      title = "Service Logs";
      uid = "service-logs";
      schemaVersion = 41;
      refresh = "30s";
      time = {
        from = "now-1h";
        to = "now";
      };

      templating.list = [
        hostVariable
        {
          # LokiVariableQuery from grafana/grafana-loki-datasource src/types.ts; type 1 = LabelValues
          name = "unit";
          label = "Unit";
          type = "query";
          datasource = loki;
          query = {
            refId = "LokiVariableQueryEditor-VariableQuery";
            type = 1;
            label = "unit";
            stream = ''{host=~"$host"}'';
          };
          refresh = 1;
          sort = 1;
          multi = true;
          includeAll = true;
          current = {
            text = "All";
            value = "$__all";
          };
        }
      ];

      panels = [
        (timeseries 1 "Log volume by unit" 0 "sum by (unit) (count_over_time({${selector}} [$__auto]))")
        (timeseries 2 "Errors by unit" 8
          "sum by (unit) (count_over_time({${selector}, ${errors}} [$__auto]))"
        )
        (logs 3 "Errors and worse" 16 9 "{${selector}, ${errors}}")
        (logs 4 "Logs" 25 20 "{${selector}}")
      ];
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
      hostVariable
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
            # Media Dashboard (Sonarr, Radarr, Prowlarr, SABnzbd) shipped with the exportarr we run
            name = "exportarr.json";
            path = "${pkgs.exportarr.src}/examples/grafana/dashboard2.json";
          }
          {
            # postgres_exporter's own mixin dashboard; its job/instance variables come from pg_up
            name = "postgres-overview.json";
            path = pkgs.fetchurl {
              name = "postgres-overview-90a293c.json";
              url = "https://raw.githubusercontent.com/prometheus-community/postgres_exporter/90a293ce964965ad2f9bcde28cf257eed1070019/postgres_mixin/dashboards/postgres-overview.json";
              sha256 = "1vjwhrxchps402pk2j2i2n1njrr7bkxhqihl33kc2v4nmx4jlq6c";
            };
          }
          {
            name = "server-logs.json";
            path = pkgs.writeText "server-logs.json" (builtins.toJSON logsDashboard);
          }
          {
            name = "service-logs.json";
            path = pkgs.writeText "service-logs.json" (builtins.toJSON servicesDashboard);
          }
        ];
      }
    ];
  };
}
