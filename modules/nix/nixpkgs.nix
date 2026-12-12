{
  config,
  inputs,
  lib,
  self,
  ...
}:
{
  options.nixpkgs = {
    config = {
      allowUnfreePredicate = lib.mkOption {
        type = lib.types.functionTo lib.types.bool;
        default = _: false;
      };
      allowUnfreePackages = lib.mkOption {
        type = lib.types.listOf lib.types.singleLineStr;
        default = [ ];
      };
    };
    overlays = lib.mkOption {
      type = lib.types.listOf lib.types.unspecified;
      default = [ ];
    };
  };

  config = {
    perSystem = perSystem: {
      # Not overlays.default: wrappers like noctalia wrap the nixpkgs package of the same name.
      _module.args.pkgs = import inputs.nixpkgs {
        inherit (perSystem) system;
        inherit (config.nixpkgs) config overlays;
      };

      # Every flake package as pkgs.<name> in NixOS/Home Manager; easyOverlay builds them from `prev`.
      overlayAttrs = perSystem.config.packages;
    };

    flake.modules.nixos.base.nixpkgs = {
      config = {
        allowUnfreePredicate =
          pkg:
          builtins.elem (lib.getName pkg) config.nixpkgs.config.allowUnfreePackages
          || config.nixpkgs.config.allowUnfreePredicate pkg;
      };
      overlays = config.nixpkgs.overlays ++ [ self.overlays.default ];
    };
  };
}
