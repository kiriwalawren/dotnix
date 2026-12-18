{
  configurations.nixos.homelab.modules.configuration = { lib, ... }: {
    imports = [ ./_hardware-configuration.nix ];

    networking.hostName = "homelab";

    # ESP is 512M and each kernel+initrd is ~87MB; GRUB copies new files before pruning old ones
    boot.loader.grub.configurationLimit = 4;

    # prefer the TV on HDMI-A-1, and render games at 2560x1440 instead of the Steam Deck panel's
    # 1280x800
    nixpkgs.overlays = lib.mkAfter [
      (_final: prev: {
        jovianPackages = prev.jovianPackages.overrideScope (
          _: sp: {
            gamescope-session = sp.gamescope-session.overrideAttrs (old: {
              postPatch = old.postPatch + ''
                substituteInPlace gamescope-session \
                  --replace-fail "-O '*',eDP-1" "-O HDMI-A-1,'*',eDP-1" \
                  --replace-fail "-w 1280 -h 800" "-w 2560 -h 1440"
              '';
            });
          }
        );
      })
    ];

    system = {
      stateVersion = "25.11";

      disks."/" = {
        devices = [
          "/dev/nvme0n1"
          "/dev/nvme1n1"
        ];
        raidLevel = 0;
      };

      ddns.enable = true;

      backup.paths = [ "/var/lib" ];

      uptimeMonitor.enable = true;
    };

    # Wolf's udev rules hide its virtual pads from the TV session by group alone; with `input`,
    # the TV's Steam also takes Moonlight input and launches games on the host
    user.inputGroup = false;

    server.adguardhome = {
      serverIP = "100.64.0.6";
      subdomain = "dns2";
    };

    # Hardware & host specific media server settings
    nixflix = {
      usenetClients.sabnzbd.settings.misc.cache_limit = "8G";
      jellyfin = {
        encoding = {
          allowHevcEncoding = true;
          enableHardwareEncoding = true;
          hardwareAccelerationType = "vaapi"; # AMD Graphics Card
          enableTonemapping = true;
        };
        system.trickplayOptions.enableHwEncoding = true;
      };
    };
  };
}
