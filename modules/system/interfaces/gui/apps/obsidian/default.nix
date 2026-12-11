{
  nixpkgs.config.allowUnfreePackages = [ "obsidian" ];

  flake.modules.homeManager.gui = { pkgs, ... }: {
    programs.obsidian = {
      enable = true;
      vaults.notes = {
        target = "Documents/Notes";
        # Setting this rewrites core-plugins.json: every core plugin not listed is disabled.
        settings.corePlugins = [
          "bases"
          {
            name = "backlink";
            settings.backlinkInDocument = true;
          }
          "bookmarks"
          "canvas"
          "command-palette"
          "editor-status"
          "file-explorer"
          "file-recovery"
          "global-search"
          "graph"
          "note-composer"
          "outgoing-link"
          "outline"
          {
            name = "page-preview";
            # Per hover source: true requires Ctrl to preview. Editing view defaults to true.
            settings.editor = false;
          }
          "properties"
          "slash-command"
          "switcher"
          "tag-pane"
          "templates"
          "word-count"
        ];

        # Never set `settings` on livesync: its data.json holds credentials and must stay writable.
        settings.communityPlugins = with pkgs.obsidianPlugins; [
          livesync
          {
            pkg = journal-view;
            settings = {
              folder = "Journals";
              openJournalOnStartup = true;
              daySortDirection = "descending";
            };
          }
          tasks
          task-board
          importer # one-time Logseq import; remove afterwards
        ];
      };
    };
  };
}
