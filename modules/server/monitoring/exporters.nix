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

      # exportarr instances; nixpkgs only offers one exporter per app type, so sonarr-anime gets
      # its own unit below
      arrs = {
        sonarr = {
          port = 9708;
          url = "http://127.0.0.1:${toString nixflix.sonarr.config.hostConfig.port}";
          apiKeyFile = nixflix.sonarr.config.apiKey._secret;
        };
        sonarr-anime = {
          port = 9709;
          url = "http://127.0.0.1:${toString nixflix.sonarr-anime.config.hostConfig.port}";
          apiKeyFile = nixflix.sonarr-anime.config.apiKey._secret;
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
      ) (lib.removeAttrs arrs [ "sonarr-anime" ]);

      # Mirrors nixpkgs' exportarr exporter unit (prometheus/exporters/exportarr.nix)
      systemd.services.prometheus-exportarr-sonarr-anime-exporter =
        let
          arr = arrs.sonarr-anime;
        in
        {
          description = "Prometheus exportarr exporter for Sonarr Anime";
          wantedBy = [ "multi-user.target" ];
          after = [ "network.target" ];
          environment = environment // {
            PORT = toString arr.port;
            URL = arr.url;
            API_KEY_FILE = "%d/api-key";
          };
          serviceConfig = {
            ExecStart = "${pkgs.exportarr}/bin/exportarr sonarr";
            LoadCredential = "api-key:${arr.apiKeyFile}";
            Restart = "always";
            DynamicUser = true;
            PrivateTmp = true;
            WorkingDirectory = "/tmp";
            CapabilityBoundingSet = [ "" ];
            DeviceAllow = [ "" ];
            LockPersonality = true;
            MemoryDenyWriteExecute = true;
            NoNewPrivileges = true;
            PrivateDevices = true;
            ProcSubset = "pid";
            ProtectClock = true;
            ProtectControlGroups = true;
            ProtectHome = true;
            ProtectHostname = true;
            ProtectKernelLogs = true;
            ProtectKernelModules = true;
            ProtectKernelTunables = true;
            ProtectProc = "invisible";
            ProtectSystem = "strict";
            RemoveIPC = true;
            RestrictAddressFamilies = [
              "AF_INET"
              "AF_INET6"
            ];
            RestrictNamespaces = true;
            RestrictRealtime = true;
            RestrictSUIDSGID = true;
            SystemCallArchitectures = "native";
            SystemCallFilter = [
              "@system-service"
              "~@privileged"
            ];
            UMask = "0077";
          };
        };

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
