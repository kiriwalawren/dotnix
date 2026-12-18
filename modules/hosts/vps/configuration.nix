{
  configurations.nixos.vps.modules.configuration = { pkgs, inputs, ... }: {
    imports = [ ./_hardware-configuration.nix ];

    # No vault on the VPS.
    home-manager.sharedModules = [ { notes.sync.enable = false; } ];

    networking = {
      hostName = "vps";
      firewall.allowedTCPPorts = [ 443 ];

      # https://docs.hetzner.com/cloud/servers/static-configuration/
      defaultGateway = {
        address = "172.31.1.1";
        interface = "enp1s0";
      };

      defaultGateway6 = {
        address = "fe80::1";
        interface = "enp1s0";
      };

      interfaces.enp1s0.ipv4.addresses = [
        {
          address = inputs.secrets.ipv4.vps;
          prefixLength = 32;
        }
      ];

      interfaces.enp1s0.ipv6.addresses = [
        {
          address = inputs.secrets.ipv6.vps;
          prefixLength = 64;
        }
      ];
    };

    documentation.man.enable = false;

    environment.systemPackages = [ pkgs.vim ];

    system = {
      stateVersion = "25.11";

      disks."/" = {
        devices = [ "/dev/sda" ];
      };

      ddns.enable = true;

      backup.paths = [ "/var/lib" ];

      uptimeMonitor.enable = true;
    };

    server.adguardhome.serverIP = "100.64.0.4";

    services.nginx.enable = true;
  };
}
