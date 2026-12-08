{ inputs, lib, ... }: {
  nixpkgs.config.allowUnfreePackages = [
    "steamdeck-hw-theme"
    "steam-jupiter-unwrapped"
  ];

  flake.modules.nixos.steamos = { config, ... }: {
    imports = [ inputs.jovian.nixosModules.jovian ];

    jovian.steam = {
      user = config.user.name;
      enable = true;
      autoStart = true;

      desktopSession = if config.programs.umbriel.enable or false then "umbriel" else "gamescope-wayland";
    };

    services.greetd.enable = lib.mkForce false;
  };

  flake.modules.homeManager.steamos = { pkgs, ... }: { home.packages = [ pkgs.sgdboop ]; };
}
