{
  flake.modules.nixvim.base =
    { pkgs, ... }:
    {
      plugins.obsidian = {
        enable = true;
        settings = {
          legacy_commands = false;
          # Like Obsidian: name new notes after their title so [[Link]] stays [[Link]].
          note_id_func.__raw = ''
            function(title)
              if title ~= nil and vim.trim(title) ~= "" then
                return vim.trim(title)
              end
              return require("obsidian.builtin").zettel_id()
            end
          '';
          # Vault root, matching Obsidian's newFileLocation = "root".
          new_notes_location = "notes_subdir";
          workspaces = [
            {
              name = "notes";
              path = "~/Documents/Notes";
            }
          ];
          # Match Journal View: Journals/YYYY-MM-DD.md, no template, every day.
          daily_notes = {
            folder = "Journals";
            date_format = "YYYY-MM-DD";
            workdays_only = false;
          };
          # Like Obsidian, never add properties on save (this also keeps daily notes untagged).
          frontmatter.enabled = false;
        };
      };

      keymaps = [
        {
          mode = "n";
          key = "<leader>ot";
          action = "<cmd>Obsidian today<cr>";
          options.desc = "Obsidian Today";
        }
        {
          mode = "n";
          key = "<leader>oy";
          action = "<cmd>Obsidian yesterday<cr>";
          options.desc = "Obsidian Yesterday";
        }
        {
          mode = "n";
          key = "<leader>os";
          # :Obsidian search only greps contents; also list every note by path, fuzzy-matched with
          # the same file_sorter as quick_switch. Content hits score 1 and fuzzy name hits score
          # (0, 1], so names rank best and show at the bottom (sorting_strategy "descending").
          action.__raw = ''
            function()
              local conf = require("telescope.config").values
              local vault = vim.fs.normalize("~/Documents/Notes")
              local script = [[
                rg --files --glob '*.md' | while IFS= read -r f; do printf '%s:1:1:(file name)\n' "$f"; done
                rg --vimgrep --smart-case --glob '*.md' -- "$1"
              ]]
              local vimgrep = require("telescope.make_entry").gen_from_vimgrep({ cwd = vault })
              local sorter = conf.file_sorter({})
              local fuzzy = sorter.scoring_function
              sorter.scoring_function = function(self, prompt, line, entry, ...)
                if entry.obsidian_name then
                  return fuzzy(self, prompt, line, entry, ...)
                end
                return 1
              end
              require("telescope.pickers").new({}, {
                prompt_title = "Obsidian Search (names + contents)",
                finder = require("telescope.finders").new_job(function(prompt)
                  if not prompt or prompt == "" then
                    return nil
                  end
                  return { "sh", "-c", script, "sh", prompt }
                end, function(line)
                  local entry = vimgrep(line)
                  if entry and entry.text == "(file name)" then
                    entry.obsidian_name = true
                    entry.ordinal = entry.filename
                  end
                  return entry
                end, nil, vault),
                previewer = conf.grep_previewer({}),
                sorter = sorter,
              }):find()
            end
          '';
          options.desc = "Obsidian Search (names + contents)";
        }
        {
          mode = "n";
          key = "<leader>oo";
          action = "<cmd>Obsidian open<cr>";
          options.desc = "Obsidian Open";
        }
        {
          mode = "n";
          key = "<leader>on";
          action = "<cmd>Obsidian new<cr>";
          options.desc = "Obsidian New Note";
        }
        {
          mode = "n";
          key = "<leader>ob";
          action = "<cmd>Obsidian backlinks<cr>";
          options.desc = "Obsidian Backlinks";
        }
      ];

      # Renders Obsidian Tasks query blocks; updated by ../update.sh.
      extraPlugins = [
        (pkgs.vimUtils.buildVimPlugin {
          pname = "obsidian-tasks.nvim";
          version = "0-unstable-2026-12-04";
          src = pkgs.fetchFromGitHub {
            owner = "snapwich";
            repo = "obsidian-tasks.nvim";
            rev = "435b663dc5f96ca9defc88e6d6b6504320d09b42";
            hash = "sha256-uEr5sb8Gq+ruhexrKLbEa7mBIylTTH+HtKZAE2eJ4UI=";
          };
        })
      ];
      # obsidian.nvim's UI needs conceallevel 1 or 2 (checked on BufEnter); the global default is 0.
      autoCmd = [
        {
          event = [ "FileType" ];
          pattern = [ "markdown" ];
          callback.__raw = ''
            function(ev)
              local vault = vim.fs.normalize("~/Documents/Notes")
              if vim.startswith(vim.api.nvim_buf_get_name(ev.buf), vault .. "/") then
                vim.opt_local.conceallevel = 2
              end
            end
          '';
        }
      ];

      extraConfigLua = ''
        require("obsidian-tasks").setup({})

        -- The plugin's toggle never stamps or clears ✅. Match Obsidian Tasks (Task.ts newDate):
        -- stamp on entering DONE, clear on leaving it. Mirrors cmd/_status_field.lua; dispatch
        -- requires the subcommand per call, so <leader>tt and :ObsidianTask toggle both use this.
        require("obsidian-tasks.cmd.toggle").run = function(_, range)
          local cmd = require("obsidian-tasks.cmd")
          local status = require("obsidian-tasks.task.status")
          local serialize = require("obsidian-tasks.task.serialize")
          local bufnr = vim.api.nvim_get_current_buf()
          local function is_done(symbol)
            return (status.by_symbol[symbol] or {}).type == "DONE"
          end
          for _, resolved in ipairs(cmd.bulk_range(bufnr, range)) do
            if resolved.kind == "source" or resolved.kind == "render" then
              local task = resolved.task
              local was_done = is_done(task.status_symbol)
              task.status_symbol = status.next(task.status_symbol)
              local done = is_done(task.status_symbol)
              if done and task.fields.on_completion == "delete" then
                cmd.commit_line(resolved, {})
              else
                if done and not was_done then
                  task.fields.done = require("obsidian-tasks.config").completion_date()
                  task._origin.done = "emoji"
                elseif not done then
                  task.fields.done = nil
                end
                if cmd.commit_line(resolved, { serialize.serialize(task) }) then
                  cmd._record_linger(bufnr, resolved, task)
                end
              end
            end
          end
        end
      '';
      extraPackages = [ pkgs.ripgrep ];
    };
}
