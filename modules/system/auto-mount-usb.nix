{
  flake.modules.nixos.gui = { pkgs, ... }: {
    services.udisks2.enable = true;
    services.udev.extraRules = ''
      ACTION=="add", SUBSYSTEM=="block", ENV{ID_FS_TYPE}!="", RUN+="${pkgs.systemd}/bin/systemd-run --user --machine=1000@ ${pkgs.libnotify}/bin/notify-send 'SD Card Inserted' 'Device: $devnode'"
    '';
  };

  flake.wrappers.niri = { pkgs, lib, ... }: {
    settings.spawn-at-startup = [
      "${(lib.getExe pkgs.udiskie)}"
      "--notify"
    ];
  };

  flake.wrappers.umbriel = { pkgs, lib, ... }: {
    settings.general.autostart = [ "${lib.getExe pkgs.udiskie} --notify" ];
  };
}
