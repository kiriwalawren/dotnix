{ config, ... }: {
  perSystem = { inputs', final, ... }: {
    packages.nixvim = inputs'.nixvim.legacyPackages.makeNixvimWithModule {
      # easyOverlay's `final`: perSystem pkgs plus overlays.default, so pkgs.<flake package> resolves.
      pkgs = final;
      module = config.flake.modules.nixvim.base;
    };
  };
}
