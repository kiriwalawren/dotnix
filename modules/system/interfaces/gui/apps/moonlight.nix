{ flake.modules.homeManager.gui = { pkgs, ... }: { home.packages = [ pkgs.moonlight-qt ]; }; }
