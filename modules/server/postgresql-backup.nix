{
  flake.modules.nixos.homelab =
    { config, lib, ... }:
    {
      config = lib.mkIf config.services.postgresql.enable {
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
