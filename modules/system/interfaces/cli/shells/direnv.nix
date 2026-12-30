{ inputs, ... }:
{
  flake.modules.homeManager.base = {
    imports = [ inputs.direnv-instant.homeModules.direnv-instant ];

    programs.direnv = {
      enable = true;
      nix-direnv.enable = true;
      config.global.hide_env_diff = true;
    };

    # Loads direnv in the background; disables direnv's own shell hooks
    programs.direnv-instant.enable = true;
  };
}
