{ lib, config, ... }: {
  options.nix.settings = {
    keep-outputs = lib.mkOption { type = lib.types.bool; };
    warn-dirty = lib.mkOption { type = lib.types.bool; };
    experimental-features = lib.mkOption {
      type = lib.types.listOf lib.types.singleLineStr;
      default = [ ];
    };
    extra-system-features = lib.mkOption {
      type = lib.types.listOf lib.types.singleLineStr;
      default = [ ];
    };
  };
  config = {
    nix.settings = {
      keep-outputs = true;
      warn-dirty = false;
      experimental-features = [
        "nix-command"
        "flakes"
      ];
    };
    flake.modules = {
      nixos.base.nix = {
        inherit (config.nix) settings;
        optimise.automatic = true;
      };

      homeManager.base.nix = { inherit (config.nix) settings; };
    };
  };
}
