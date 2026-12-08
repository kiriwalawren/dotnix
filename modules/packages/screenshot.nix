{
  perSystem = { pkgs, ... }: {
    # Region screenshot to the clipboard
    packages.screenshot-copy = pkgs.writeShellScriptBin "screenshot-copy" ''
      set -euo pipefail
      ${pkgs.grim}/bin/grim -g "$(${pkgs.slurp}/bin/slurp)" - | ${pkgs.wl-clipboard}/bin/wl-copy
    '';

    # Region screenshot opened in satty for annotation
    packages.screenshot-edit = pkgs.writeShellScriptBin "screenshot-edit" ''
      set -eo pipefail

      tmp=$(mktemp --suffix=.png)
      ${pkgs.grim}/bin/grim -g "$(${pkgs.slurp}/bin/slurp -d)" "$tmp"

      systemd-run --user --scope \
        ${pkgs.satty}/bin/satty \
          --filename "$tmp" \
          --output-filename "$tmp" \
          --fullscreen \
          --copy-command "${pkgs.wl-clipboard}/bin/wl-copy" \
          --early-exit \
          --init-tool line \
          --actions-on-escape "save-to-clipboard" \
          --actions-on-enter "save-to-clipboard,save-to-file"

      rm -f "$tmp"
    '';
  };
}
