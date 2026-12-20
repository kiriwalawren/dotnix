{ config, ... }: {
  # Every server ships logs and metrics; other machines (the laptop) add the alloy aspect directly
  flake.modules.nixos.base-server.imports = [ config.flake.modules.nixos.alloy ];

  flake.modules.nixos.alloy =
    { config, ... }:
    let
      lokiUrl =
        if config.services.loki.enable then
          "http://127.0.0.1:3100"
        else
          "http://logsink.${config.system.ddns.domain}:3100";

      prometheusUrl =
        if config.services.prometheus.enable then
          "http://127.0.0.1:9090"
        else
          "http://metricsink.${config.system.ddns.domain}:9090";
    in
    {
      services.alloy = {
        enable = true;
        extraFlags = [ "--disable-reporting" ];
      };

      # Journal fields arrive as `__journal_*` labels, which are dropped before sending unless
      # relabeled; https://grafana.com/docs/alloy/latest/reference/components/loki/loki.source.journal/
      environment.etc."alloy/config.alloy".text = ''
        loki.relabel "journal" {
          forward_to = []

          rule {
            source_labels = ["__journal__systemd_unit"]
            target_label  = "unit"
          }

          rule {
            source_labels = ["__journal_priority_keyword"]
            target_label  = "level"
          }

          rule {
            source_labels = ["__journal_syslog_identifier"]
            target_label  = "syslog_identifier"
          }
        }

        loki.source.journal "journal" {
          forward_to    = [loki.write.homelab.receiver]
          relabel_rules = loki.relabel.journal.rules
        }

        loki.write "homelab" {
          external_labels = {
            host = "${config.networking.hostName}",
          }

          endpoint {
            url = "${lokiUrl}/loki/api/v1/push"
          }
        }

        prometheus.exporter.unix "host" { }

        prometheus.scrape "host" {
          targets    = prometheus.exporter.unix.host.targets
          forward_to = [prometheus.remote_write.homelab.receiver]
        }

        prometheus.remote_write "homelab" {
          external_labels = {
            host = "${config.networking.hostName}",
          }

          endpoint {
            url = "${prometheusUrl}/api/v1/write"
          }
        }
      '';
    };
}
