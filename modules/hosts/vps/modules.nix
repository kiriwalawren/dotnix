{ config, ... }: {
  configurations.nixos.vps.modules = {
    inherit (config.flake.modules.nixos)
      base
      base-server # adguardhome is an offsite backup incase homelab goes down
      # expose-ssh
      ssh
      tailscale-server-mode
      vps
      ;
  };
}
