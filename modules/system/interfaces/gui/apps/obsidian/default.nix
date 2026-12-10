{
  nixpkgs.config.allowUnfreePackages = [ "obsidian" ];

  flake.modules.homeManager.gui = { pkgs, ... }: {
    programs.obsidian = {
      enable = true;
      vaults.notes = {
        target = "Documents/Notes";
        # Never set `settings` on livesync: its data.json holds credentials and must stay writable.
        settings.communityPlugins = with pkgs.obsidianPlugins; [
          livesync
          journal-view
          importer # one-time Logseq import; remove afterwards
        ];
      };
    };
  };
}
