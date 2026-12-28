{
  nixpkgs.config.allowUnfreePackages = [
    "broadcom-bt-firmware"
    "b43-firmware"
    "xone-dongle-firmware"
    "facetimehd-calibration"
    "facetimehd-firmware"
  ];

  configurations.nixos.framework13.modules.configuration = { config, ... }: {
    imports = [ ./_hardware-configuration.nix ];

    networking.hostName = "framework13";
    nixpkgs.hostPlatform = "x86_64-linux";

    user.name = "kiri";

    system = {
      stateVersion = "25.05";

      backup = {
        paths = [
          "${config.users.users.${config.user.name}.home}/Documents"
          "${config.users.users.${config.user.name}.home}/photos-staging"
        ];
      };

      disks."/" = {
        devices = [ "/dev/nvme0n1" ];
        encrypt = true;
      };

      tailscale.exitNode.enable = true;
    };

    # Wi-Fi only connects after login
    systemd.services.tailscaled-autoconnect.serviceConfig.TimeoutStartSec = "infinity";
  };
}
