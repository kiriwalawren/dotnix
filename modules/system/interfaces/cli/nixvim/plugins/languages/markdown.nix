{ config, ... }:
let
  inherit (config) notes;
in
{
  flake.modules.nixvim.base = { lib, pkgs, ... }: {
    plugins = {
      lsp.servers.marksman.enable = true;

      conform-nvim.settings = {
        formatters_by_ft.markdown = [ "mdformat" ];
        formatters.mdformat = {
          # Vault notes use the Obsidian-aware build (plain mdformat escapes [[wikilinks]]);
          # elsewhere whatever mdformat is on PATH.
          command.__raw = ''
            function(self, ctx)
              local vault = vim.fs.normalize("~/${notes.vault}") .. "/"
              if vim.startswith(ctx.filename, vault) then
                return "${lib.getExe pkgs.obsidian-mdformat}"
              end
              return "mdformat"
            end
          '';
          condition.__raw = ''
            function(self, ctx)
              local relative = vim.fn.fnamemodify(ctx.filename, ":.")
              return not relative:match("^docs/.*%.md$")
            end
          '';
        };
      };
    };
  };
}
