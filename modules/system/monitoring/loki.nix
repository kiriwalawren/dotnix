let
  port = 3100;
  subdomain = "logsink";
in
{
  monitoring.ports.loki = port;
  monitoring.subdomains.loki = subdomain;
  dns.records.${subdomain}.host = "homelab";
  # raw API port, not a website
  monitoring.checks.${subdomain}.enable = false;

  flake.modules.nixos.homelab =
    { config, ... }:
    let
      inherit (config.services.loki) dataDir;
    in
    {
      monitoring.localChecks.loki = {
        url = "http://127.0.0.1:${toString port}/ready";
        conditions = [ "[STATUS] == 200" ];
      };

      # logs are disposable and churn constantly; keep them out of restic
      system.backup.exclude = [ dataDir ];

      services.loki = {
        enable = true;
        configuration = {
          auth_enabled = false;

          server = {
            http_listen_port = port;
            grpc_listen_address = "127.0.0.1";
            grpc_listen_port = 9096;
            log_level = "info";
          };

          common = {
            instance_addr = "127.0.0.1";
            path_prefix = dataDir;
            storage.filesystem = {
              chunks_directory = "${dataDir}/chunks";
              rules_directory = "${dataDir}/rules";
            };
            replication_factor = 1;
            ring.kvstore.store = "inmemory";
          };

          schema_config.configs = [
            {
              from = "2026-12-01";
              store = "tsdb";
              object_store = "filesystem";
              schema = "v13";
              index = {
                prefix = "index_";
                # retention requires a 24h index period
                period = "24h";
              };
            }
          ];

          # https://grafana.com/docs/loki/latest/operations/storage/retention/
          compactor = {
            working_directory = "${dataDir}/compactor";
            retention_enabled = true;
            delete_request_store = "filesystem";
          };

          limits_config.retention_period = "720h";

          analytics.reporting_enabled = false;
        };
      };
    };
}
