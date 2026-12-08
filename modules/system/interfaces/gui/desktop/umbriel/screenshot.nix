{ self, ... }: {
  flake.wrappers.umbriel =
    { pkgs, lib, ... }:
    let
      bind = import ./_bind.nix;
      pkgs' = self.packages.${pkgs.stdenv.hostPlatform.system};
    in
    {
      binds = {
        "Mod+Ctrl+Alt+Shift+C" = bind "Screenshot to clipboard" "spawn ${lib.getExe pkgs'.screenshot-copy}";
        "Mod+Ctrl+Alt+Shift+E" = bind "Screenshot and edit" "spawn ${lib.getExe pkgs'.screenshot-edit}";
      };
    };
}
