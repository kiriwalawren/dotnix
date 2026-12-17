{
  flake.modules.nixvim.base.plugins = {
    lsp.servers.lua_ls.enable = true;
    conform-nvim.settings.formatters_by_ft.lua = [ "stylua" ];
  };

  flake.modules.homeManager.base = { pkgs, ... }: { home.packages = [ pkgs.stylua ]; };
}
