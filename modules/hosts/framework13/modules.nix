{ config, ... }: {
  configurations.nixos.framework13.modules = {
    inherit (config.flake.modules.nixos)
      alloy
      base
      bluetooth
      docker
      secureboot
      fingerprint
      gui
      laptop
      umbriel
      sound
      virtualisation
      yubikey
      ziti-edge-tunnel
      ;
  };
}
