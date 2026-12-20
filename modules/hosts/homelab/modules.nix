{ config, ... }: {
  configurations.nixos.homelab.modules = {
    inherit (config.flake.modules.nixos)
      base
      base-server
      homelab
      ssh
      tailscale-server-mode

      steamos
      gui
      umbriel
      umbriel-steamos
      game-streaming
      ;
  };
}
