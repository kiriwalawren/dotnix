{ config, ... }:
let
  inherit (config) notes;
in
{
  flake.modules.nixvim.base =
    { pkgs, ... }:
    let
      # Plain mdformat escapes Obsidian [[wikilinks]] and task lists; these plugins keep them.
      obsidianMdformat = pkgs.mdformat.withPlugins (
        ps: with ps; [
          mdformat-gfm
          mdformat-wikilink
          mdformat-frontmatter
          mdformat-footnote
        ]
      );
    in
    {
      plugins = {
        lsp.servers.marksman.enable = true;

        conform-nvim.settings = {
          formatters_by_ft.markdown = [ "mdformat" ];
          formatters.mdformat = {
            # Vault notes use the Obsidian-aware build; elsewhere whatever mdformat is on PATH.
            command.__raw = ''
              function(self, ctx)
                local vault = vim.fs.normalize("~/${notes.vault}") .. "/"
                if vim.startswith(ctx.filename, vault) then
                  return "${obsidianMdformat}/bin/mdformat"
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
