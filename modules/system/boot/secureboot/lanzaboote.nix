{ inputs, ... }: {
  flake.modules.nixos.secureboot =
    { config, lib, ... }:
    let
      rootDiskGroup = config.system.disks."/" or null;
      hasRaidRoot = rootDiskGroup != null && rootDiskGroup.raidLevel != null;
    in
    {
      imports = [ inputs.lanzaboote.nixosModules.lanzaboote ];

      boot = {
        loader = {
          # Forcefully disable grub (incompatible with lanzaboote)
          grub.enable = lib.mkForce false;

          efi = {
            canTouchEfiVariables = true;
            efiSysMountPoint = "/boot/efi";
          };
          # Use systemd-boot when lanzaboote is disabled, lanzaboote when keys exist
          systemd-boot.enable = lib.mkForce (!config.boot.lanzaboote.enable);
        };

        # Boot loader configuration
        # Lanzaboote is enabled by default for Secure Boot support.
        # During initial install, the bootstrap script uses a temporary flake that
        # overrides this to false (before keys exist), then subsequent rebuilds
        # use the real configuration with lanzaboote enabled.
        lanzaboote = {
          enable = lib.mkDefault true;
          pkiBundle = "/var/lib/sbctl";

          # Mirror to the ESPs on the other RAID members (mounted at /boot/efi-N by disko)
          extraEfiSysMountPoints = lib.optionals hasRaidRoot (
            lib.genList (i: "/boot/efi-${toString (i + 1)}") (builtins.length rootDiskGroup.devices - 1)
          );
        };
      };
    };
}
