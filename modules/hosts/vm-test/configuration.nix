{
  configurations.nixos.vm-test.modules.configuration = { lib, ... }: {
    imports = [ ./_hardware-configuration.nix ];

    networking.hostName = "vm-test";

    system = {
      stateVersion = "25.11";

      ddns.domain = "vm";

      disks."/" = {
        devices = [ "/dev/vda" ];
        encrypt = true;
      };

      disks."/data" = {
        devices = [
          "/dev/vdb"
          "/dev/vdc"
        ];
        raidLevel = 1;
        encrypt = true;
      };

      ddns.enable = true;

      # backup lives in base, and homelab's modules add backup paths; keep the VM out of restic/B2
      backup.paths = lib.mkForce [ ];
    };

    nixflix.nginx.domain = lib.mkForce "vm";
  };
}
