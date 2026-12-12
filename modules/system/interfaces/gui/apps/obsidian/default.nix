{ config, ... }:
let
  inherit (config) notes;
in
{
  nixpkgs.config.allowUnfreePackages = [ "obsidian" ];

  flake.modules.homeManager.gui = { pkgs, ... }: {
    obsidian.livesync.enable = true;

    programs.obsidian = {
      enable = true;
      vaults.notes = {
        target = notes.vault;
        # Read-only once managed: Editor and "Files & links" changes in the UI won't persist.
        settings.app = {
          defaultViewMode = "preview";
          # Matches obsidian.nvim's new_notes_location.
          newFileLocation = "root";
          promptDelete = false;
          trashOption = "none";
          vimMode = true;
        };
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

        settings.communityPlugins = with pkgs.obsidianPlugins; [
          {
            pkg = journal-view;
            settings = {
              folder = notes.dailyNotes.folder;
              dateFormat = notes.dailyNotes.dateFormat;
              openJournalOnStartup = true;
              daySortDirection = "descending";
            };
          }
          tasks
          importer # one-time Logseq import; remove afterwards
        ];
      };
    };
  };
}
