{ config, self, ... }:
let
  noctaliaModule = config.flake.wrapperModules.noctalia;
  umbrielModule = config.flake.wrapperModules.umbriel;
in
{
  flake.wrappers.noctalia-steamos = { lib, ... }: {
    imports = [ noctaliaModule ];
    settings.idle.behavior = {
      screen-off.enabled = lib.mkForce false;
      lock.enabled = lib.mkForce false;
      lock-and-suspend.enabled = lib.mkForce false;
    };
    settings.bar.default = {
      thickness = lib.mkForce 32;
      scale = lib.mkForce 1.0;
    };
  };

  flake.wrappers.umbriel-steamos = { lib, pkgs, ... }: {
    imports = [ umbrielModule ];
    settings = {
      window_rule = lib.mkForce [ ];
      general.autostart = lib.mkForce [
        "systemctl --user import-environment WAYLAND_DISPLAY XDG_SESSION_TYPE"
        (lib.getExe self.packages.${pkgs.stdenv.hostPlatform.system}.noctalia-steamos)
      ];
    };
  };

  flake.modules.nixos.umbriel-steamos = { pkgs, lib, ... }: {
    programs.umbriel.package =
      lib.mkForce
        self.packages.${pkgs.stdenv.hostPlatform.system}.umbriel-steamos;
    environment.systemPackages = [ self.packages.${pkgs.stdenv.hostPlatform.system}.noctalia-steamos ];

    systemd.user.services.lock-on-desktop-start = {
      description = "Lock noctalia when entering desktop mode";
      unitConfig = {
        After = [ "graphical-session.target" ];
        PartOf = [ "graphical-session.target" ];
      };
      serviceConfig = {
        Type = "oneshot";
        ExecStart = pkgs.writeShellScript "lock-on-desktop-start" ''
          until ${
            lib.getExe self.packages.${pkgs.stdenv.hostPlatform.system}.noctalia-steamos
          } msg session lock 2>/dev/null; do
            sleep 0.5
          done
        '';
        TimeoutStartSec = "15";
      };
      wantedBy = [ "graphical-session.target" ];
    };
  };
}
