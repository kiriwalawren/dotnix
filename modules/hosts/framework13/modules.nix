{ config, ... }: {
  configurations.nixos.framework13.modules = {
    inherit (config.flake.modules.nixos)
      backup
      base
      bluetooth
      docker
      # TODO: uncomment when on homelab: secureboot
      fingerprint
      gui
      laptop
      umbriel
      sound
      # TODO: uncomment when on homelab: ssh # TEMPORARY: remote reimage from homelab
      virtualisation
      yubikey
      ziti-edge-tunnel
      ;
  };
}
