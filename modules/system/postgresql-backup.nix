{
  flake.modules.nixos.homelab = { config, lib, ... }: {
    config = lib.mkIf config.services.postgresql.enable {
      # Only proves the port accepts connections. Immich's redis listens only on a unix
      # socket, which gatus can't check; the redis-down alert covers it.
      monitoring.localChecks.postgres = {
        url = "tcp://127.0.0.1:${toString config.services.postgresql.settings.port}";
        conditions = [ "[CONNECTED] == true" ];
      };

      # pg_dumpall: consistent per database, and includes roles and grants
      services.postgresqlBackup = {
        enable = true;
        # restic starts the dump below, so no separate timer
        startAt = [ ];
      };

      system.backup = {
        paths = [ config.services.postgresqlBackup.location ];
        # a live data folder copy can't be restored; the dump above replaces it
        exclude = [ config.services.postgresql.dataDir ];
      };

      # Wants: dump at the start of every backup, but a failed dump doesn't stop the backup
      # After: wait for the oneshot dump to finish
      systemd.services."restic-backups-${config.networking.hostName}" = {
        wants = [ "postgresqlBackup.service" ];
        after = [ "postgresqlBackup.service" ];
      };
    };
  };
}
