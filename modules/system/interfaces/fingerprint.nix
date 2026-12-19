{
  flake.modules.nixos.fingerprint = {
    services.fprintd.enable = true;

    security.pam.services = {
      # Password-only at login: a fingerprint gives pam_gnome_keyring no password, leaving the keyring locked.
      # greetd substacks login, so both must be off.
      login.fprintAuth = false;
      greetd.fprintAuth = false;
      sudo.fprintAuth = true;
    };
  };

  flake.modules.homeManager.fingerprint = { pkgs, ... }: { home.packages = [ pkgs.polkit_gnome ]; };
}
