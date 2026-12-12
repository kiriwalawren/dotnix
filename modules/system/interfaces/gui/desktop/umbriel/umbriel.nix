{ config, ... }:
let
  inherit (config) theme;
  c = config.catppuccin.colors;
in
{
  flake.wrappers.umbriel =
    {
      config,
      lib,
      pkgs,
      wlib,
      ...
    }:
    let
      rgba = color: "#${color}ee";

      # Catppuccin hex -> GLSL vec3
      vec3 =
        hex:
        let
          channel = i: toString ((lib.fromHexString (lib.substring i 2 hex)) / 255.0);
        in
        "vec3(${channel 0}, ${channel 2}, ${channel 4})";

      # Primary, secondary and tertiary accents rotating around the focused
      # window's border, one turn every 10 s
      rotateShader = pkgs.writeText "umbriel-border-rotate.glsl" ''
        const vec3 C0 = ${vec3 c.primaryAccent};
        const vec3 C1 = ${vec3 c.secondaryAccent};
        const vec3 C2 = ${vec3 c.tertiaryAccent};

        vec4 border(vec2 uv) {
          // Native ring alpha, so the shape and `ee` opacity follow the border
          float ring = umbriel_sample(uv).a;
          float t = fract(atan(uv.y - 0.5, uv.x - 0.5) / 6.2831853 + umbriel_time / 10.0);
          vec3 color = t < 1.0 / 3.0 ? mix(C0, C1, t * 3.0)
                     : t < 2.0 / 3.0 ? mix(C1, C2, t * 3.0 - 1.0)
                     :                 mix(C2, C0, t * 3.0 - 2.0);
          return vec4(color * ring, ring);
        }
      '';

      # Near-instant animations. Springs ignore duration_ms, so each
      # spring-defaulted event gets a timed curve
      fast = {
        curve = "easeout";
        duration_ms = 25;
      };
    in
    {
      imports = [ wlib.wrapperModules.umbriel ];

      options = {
        binds = lib.mkOption {
          description = "Keybinds with an optional legend title; written to `settings.keybinds`.";
          default = { };
          type = lib.types.attrsOf (
            lib.types.coercedTo lib.types.str (action: { inherit action; }) (
              lib.types.submodule {
                options = {
                  title = lib.mkOption {
                    type = lib.types.nullOr lib.types.str;
                    default = null;
                  };
                  action = lib.mkOption { type = lib.types.str; };
                  extra = lib.mkOption {
                    type = lib.types.attrsOf lib.types.anything;
                    default = { };
                    description = "Extra keybind table fields, e.g. `allow_when_locked`.";
                  };
                };
              }
            )
          );
        };
      };

      config = {
        settings = {
          keybinds = lib.mapAttrs (
            _: b: if b.extra == { } then b.action else b.extra // { inherit (b) action; }
          ) config.binds;

          general = {
            show_cheatsheet = false;
            autostart = [ "systemctl --user import-environment WAYLAND_DISPLAY XDG_SESSION_TYPE" ];
          };

          hot_corners.top_left = {
            enabled = true;
            action = "overview-toggle";
          };

          input = {
            mouse = {
              accel_profile = "adaptive";
              sensitivity = 0.4;
            };
            touchpad = {
              click_method = "clickfinger";
              accel_profile = "adaptive";
              sensitivity = 0.4;
              natural_scroll = true;
              disable_while_typing = true;
            };
          };

          # Umbriel never picks a scale; unmatched outputs run at 1.0
          output = {
            "BOE NE135A1M-NY1 Unknown".scale = 1.85; # framework13 panel
            "Samsung Electric Company SAMSUNG 0x01000600".scale = 2.0; # homelab TV
          };

          layout = {
            mode = "scrolling";
            gap = 2;
            scrolling.default_extent_fraction = 0.5;
          };

          appearance = {
            prefer_no_csd = true;
            border_width = 2;
            corner_radius = builtins.floor theme.radius;
            shadow.enabled = false;
          };

          colors = {
            border = {
              focused = rgba c.primaryAccent;
              unfocused = rgba c.crust;
            };
            overview.background_tint = rgba c.base;
            tab_bar.urgent = rgba c.red;
          };

          effects = {
            preset.rotate = {
              kind = "border";
              shader = "${rotateShader}";
              speed = 1.0;
              animated = true;
            };
            border = "rotate";
          };

          # First, so feature modules' rules (applied later) win
          window_rule = lib.mkBefore [
            { opacity = 0.85; }
            {
              match.app_id = [
                "^\\.gimp-2\\.10-wrapped_$"
                "^Geeqie$"
                "^Loupe$"
                "^darktable$"
                "^firefox$"
                "^imv$"
                "^com\\.jeffser\\.Nocturne$"
                "^plezy$"
                "^qimgv$"
                "^rapidraw$"
                "^zen$"
                "^zen-beta$"
                "^blender$"
              ];
              opacity = 1.0;
            }
          ];

          animation = fast // {
            windows_in = fast;
            windows_out = fast;
            windows_move = fast;
            windows_resize = fast;
            windows_opacity = fast;
            workspaces = fast;
            overview = fast // {
              workspace_curve = "easeout";
            };
            scratchpad = fast;
            border = fast;
          };
        };

        binds =
          let
            bind = import ./_bind.nix;
          in
          {
            "Mod+Ctrl+Alt+Shift+Q" = bind "Close window" "window-close";
            "Mod+Ctrl+Alt+Shift+F" = bind "Maximize column" "window-toggle-maximize";
            "Ctrl+Alt+Shift+F" = bind "Maximize column" "window-toggle-maximize";

            # Movement
            "Mod+Ctrl+Alt+Shift+H" = bind "Focus column left" "window-focus-left";
            "Mod+Ctrl+Alt+Shift+L" = bind "Focus column right" "window-focus-right";
            "Mod+Ctrl+Alt+Shift+J" = bind "Focus window down" "window-focus-down";
            "Mod+Ctrl+Alt+Shift+K" = bind "Focus window up" "window-focus-up";

            "Mod+Ctrl+Alt+Shift+U" = bind "Focus workspace up" "workspace-previous";
            "Mod+Ctrl+Alt+Shift+D" = bind "Focus workspace down" "workspace-next";

            "Ctrl+Alt+Shift+H" = bind "Move column left" "column-move-left";
            "Ctrl+Alt+Shift+L" = bind "Move column right" "column-move-right";
            "Ctrl+Alt+Shift+J" = bind "Move window down" "window-move-down";
            "Ctrl+Alt+Shift+K" = bind "Move window up" "window-move-up";

            "Ctrl+Alt+Shift+U" = bind "Move column to workspace up" "column-move-to-workspace-previous";
            "Ctrl+Alt+Shift+D" = bind "Move column to workspace down" "column-move-to-workspace-next";

            # Resize
            "Ctrl+Alt+Shift+B" = bind "Widen column" "window-modify-primary-extent +0.1";
            "Ctrl+Alt+Shift+S" = bind "Narrow column" "window-modify-primary-extent -0.1";

            "Mod+Ctrl+Alt+Shift+P" = bind "Color picker" "spawn ${pkgs.hyprpicker}/bin/hyprpicker -a";
          };
      };
    };

  flake.modules.nixos.umbriel = { pkgs, ... }: {
    programs.umbriel = {
      enable = true;
      package = pkgs.umbriel;
    };

    services.greetd.cmd = "start-umbriel";

    environment.sessionVariables.NIXOS_OZONE_WL = "1";

    hardware.graphics.enable = true;
    services.dbus.enable = true;
  };
}
