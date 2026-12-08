# An umbriel bind with a title, e.g.
#   "Mod+Ctrl+Alt+Shift+Q" = bind "Close window" "window-close";
# Umbriel keybinds have no title field; the title only feeds the Noctalia
# shortcut legend (modules/gui/desktop/noctalia/keyboard-overlay.nix).
title: action: { inherit title action; }
