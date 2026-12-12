{
  # mdformat with plugins that keep Obsidian syntax ([[wikilinks]], task lists, frontmatter, footnotes).
  perSystem = { pkgs, ... }: {
    packages.obsidian-mdformat = pkgs.mdformat.withPlugins (
      ps: with ps; [
        mdformat-gfm
        mdformat-wikilink
        mdformat-frontmatter
        mdformat-footnote
      ]
    );
  };

  flake.modules.homeManager.base = { pkgs, ... }: { home.packages = [ pkgs.obsidian-mdformat ]; };
}
