{ config, ... }: {
  configurations.nixos.framework13.modules = {
    inherit (config.flake.modules.nixos)
      backup
      base
      bluetooth
      docker
      secureboot
      fingerprint
      gui
      laptop
      umbriel
      sound
      ssh # TEMPORARY: remote reimage from homelab
      virtualisation
      yubikey
      ziti-edge-tunnel
      ;
  };
}
