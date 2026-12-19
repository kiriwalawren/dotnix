{ self, ... }: {
  # Toggles caffeine and notifies its new state; noctalia's `status` doesn't report caffeine,
  # but while on it holds a logind idle inhibitor named "Caffeine"
  perSystem = { pkgs, self', ... }: {
    packages.caffeine-toggle = pkgs.writeShellApplication {
      name = "caffeine-toggle";
      runtimeInputs = [
        self'.packages.noctalia
        self'.packages.notify-replace
        pkgs.jq
        pkgs.systemd # busctl
      ];
      text = ''
        noctalia msg caffeine-toggle >/dev/null

        if busctl call --json=short org.freedesktop.login1 /org/freedesktop/login1 \
          org.freedesktop.login1.Manager ListInhibitors |
          jq -e 'any(.data[0][]; .[0] == "idle" and .[1] == "noctalia" and .[2] == "Caffeine")' >/dev/null; then
          state=on
        else
          state=off
        fi

        notify-replace caffeine-toggle --app-name=noctalia "Caffeine" "$state"
      '';
    };
  };

  flake.wrappers.umbriel =
    { pkgs, lib, ... }:
    let
      bind = import ../umbriel/_bind.nix;
      pkgs' = self.packages.${pkgs.stdenv.hostPlatform.system};
      noctalia = cmd: "spawn ${lib.getExe pkgs'.noctalia} msg ${cmd}";
      # Media and brightness keys stay usable on the lock screen
      locked = cmd: {
        action = noctalia cmd;
        extra.allow_when_locked = true;
      };
    in
    {
      binds = {
        # Core Noctalia Bindings
        "Ctrl+Alt+Shift+Space" = bind "App launcher" (noctalia "panel-toggle launcher");
        "Mod+Space" = bind "App launcher" (noctalia "panel-toggle launcher");
        "Ctrl+Alt+Shift+V" = bind "Clipboard history" (noctalia "panel-toggle clipboard");
        "Mod+Ctrl+Alt+Shift+S" = bind "Control center" (noctalia "panel-toggle control-center");
        "Mod+Ctrl+Alt+Shift+X" = bind "Session menu" (noctalia "panel-toggle session");
        "Mod+Ctrl+Alt+Shift+Comma" = bind "Noctalia settings" (noctalia "settings-toggle");
        "Mod+Ctrl+Alt+Shift+B" = bind "Toggle bar" (noctalia "bar-toggle");
        "Ctrl+Alt+Shift+C" = bind "Toggle caffeine" "spawn ${lib.getExe pkgs'.caffeine-toggle}";

        # Media
        "XF86AudioPlay" = locked "media toggle";
        "XF86AudioPrev" = locked "media previous";
        "XF86AudioNext" = locked "media next";

        # Brightness
        "XF86MonBrightnessUp" = locked "brightness-up";
        "XF86MonBrightnessDown" = locked "brightness-down";

        # Wallpaper
        "Mod+Ctrl+Alt+Shift+R" = bind "Random wallpaper" (noctalia "wallpaper-random");
      };
    };
}
