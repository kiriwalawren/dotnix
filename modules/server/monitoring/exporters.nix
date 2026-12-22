{
  flake.modules.nixos.homelab =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (config) nixflix;

      arrs = {
        sonarr = {
          port = 9708;
          url = "http://127.0.0.1:${toString nixflix.sonarr.config.hostConfig.port}";
          apiKeyFile = nixflix.sonarr.config.apiKey._secret;
        };
        radarr = {
          port = 9710;
          url = "http://127.0.0.1:${toString nixflix.radarr.config.hostConfig.port}";
          apiKeyFile = nixflix.radarr.config.apiKey._secret;
        };
        prowlarr = {
          port = 9711;
          url = "http://127.0.0.1:${toString nixflix.prowlarr.config.hostConfig.port}";
          apiKeyFile = nixflix.prowlarr.config.apiKey._secret;
        };
        sabnzbd = {
          port = 9712;
          url = "http://${nixflix.usenetClients.sabnzbd.connectionAddress}:${toString nixflix.usenetClients.sabnzbd.settings.misc.port}";
          apiKeyFile = nixflix.usenetClients.sabnzbd.apiKeyPath;
        };
      };

      # exportarr listens on 0.0.0.0 by default (its `interface` flag); keep it on loopback
      environment.INTERFACE = "127.0.0.1";

      jellyfinPort = nixflix.jellyfin.network.internalHttpPort;
    in
    {
      # Jellyfin serves Prometheus metrics at /metrics when this is on (Jellyfin.Server/Startup.cs)
      nixflix.jellyfin.system.enableMetrics = true;

      services.prometheus.exporters = lib.mapAttrs' (
        name: arr:
        lib.nameValuePair "exportarr-${name}" {
          enable = true;
          inherit (arr) port url apiKeyFile;
          inherit environment;
        }
      ) arrs;

      # Alloy runs as the dynamic user `alloy`, which reaches Postgres over the socket with peer auth.
      # pg_monitor grants read access to the statistics views the exporter queries.
      services.postgresql.ensureUsers = [ { name = "alloy"; } ];
      systemd.services.postgresql-setup.script = lib.mkAfter ''
        psql -tAc 'GRANT pg_monitor TO alloy'
      '';

      environment.etc."alloy/homelab.alloy".text = ''
        prometheus.scrape "apps" {
          targets = [
            {__address__ = "127.0.0.1:${toString jellyfinPort}", job = "jellyfin"},
            ${lib.concatStringsSep "\n    " (
              lib.mapAttrsToList (
                name: arr: ''{__address__ = "127.0.0.1:${toString arr.port}", job = "${name}"},''
              ) arrs
            )}
          ]
          forward_to = [prometheus.remote_write.homelab.receiver]
        }

        prometheus.exporter.postgres "homelab" {
          data_source_names = ["postgresql://alloy@/postgres?host=/run/postgresql&sslmode=disable"]
        }

        prometheus.scrape "postgres" {
          targets    = prometheus.exporter.postgres.homelab.targets
          forward_to = [prometheus.remote_write.homelab.receiver]
        }

        prometheus.exporter.redis "immich" {
          redis_addr = "unix://${config.services.redis.servers.immich.unixSocket}"
        }

        prometheus.scrape "redis" {
          targets    = prometheus.exporter.redis.immich.targets
          forward_to = [prometheus.remote_write.homelab.receiver]
        }
      '';

      # Immich's redis only listens on its socket (mode 660, group redis-immich)
      systemd.services.alloy.serviceConfig.SupplementaryGroups = [
        config.services.redis.servers.immich.group
      ];
    };
}
