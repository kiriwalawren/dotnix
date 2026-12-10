{
  flake.modules.nixos.yubikey = { pkgs, ... }: {
    environment.systemPackages = [ pkgs.yubikey-manager ];
    services.pcscd.enable = true;
    services.udev.packages = [ pkgs.libfido2 ];
  };
}
