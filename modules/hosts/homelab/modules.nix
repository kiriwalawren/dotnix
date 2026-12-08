{ config, ... }: {
  configurations.nixos.homelab.modules = {
    inherit (config.flake.modules.nixos)
      adguardhome
      auto-deploy
      backup
      base
      # ffxiv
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
