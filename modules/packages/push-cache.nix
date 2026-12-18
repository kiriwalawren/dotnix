{
  perSystem = { pkgs, ... }: {
    packages.push-cache = pkgs.writeShellApplication {
      name = "push-cache";

      runtimeInputs = with pkgs; [
        cachix
        coreutils
        findutils
        gnugrep
        jq
        nix
      ];

      # Never push anything that depends on the secrets input: the cache is public.
      text = ''
        tmp=$(mktemp -d)
        trap 'rm -rf "$tmp"' EXIT

        secrets=$(nix eval --raw --impure --expr '(builtins.getFlake (toString ./.)).inputs.secrets.outPath')
        nix-store --query --referrers-closure "$secrets" | sort -u >"$tmp/blocked"

        nix path-info --all --json >"$tmp/info.json"
        jq -r 'to_entries[] | select(.value.ultimate) | .key | select(endswith(".drv") | not)' \
          "$tmp/info.json" | sort -u >"$tmp/built"
        comm -23 "$tmp/built" "$tmp/blocked" >"$tmp/push"

        # Check the full closure before uploading.
        xargs -r nix-store --query --requisites <"$tmp/push" >"$tmp/closure"
        if grep -qxF "$secrets" "$tmp/closure"; then
          echo "Refusing to push: secrets are in the closure" >&2
          exit 1
        fi

        echo "Pushing $(wc -l <"$tmp/push") paths"
        if [[ "''${1:-}" != "--dry-run" && -s "$tmp/push" ]]; then
          cachix push kiriwalawren <"$tmp/push"
        fi
      '';
    };
  };
}
