{
  configurations.nixos.homelab.modules.configuration = {
    imports = [ ./_hardware-configuration.nix ];

    networking.hostName = "homelab";

    # ESP is 512M and each kernel+initrd is ~87MB; GRUB copies new files before pruning old ones
    boot.loader.grub.configurationLimit = 4;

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
    };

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
