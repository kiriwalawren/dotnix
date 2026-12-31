{
  perSystem = { pkgs, inputs', ... }: {
    packages.push-cache = pkgs.writeShellApplication {
      name = "push-cache";

      runtimeInputs = [
        inputs'.niks3.packages.niks3
      ]
      ++ (with pkgs; [
        coreutils
        findutils
        gnugrep
        jq
        nix
      ]);

      # Usage: push-cache [--dry-run] [--secrets PATH] [ROOT...]
      # Pushes the closures of ROOTs, or every locally built path if none are given.
      # Never push anything that depends on the secrets input: the cache is public.
      text = ''
        dry_run=
        secrets=
        roots=()
        while (($#)); do
          case "$1" in
            --dry-run) dry_run=1 ;;
            --secrets)
              secrets=$2
              shift
              ;;
            *) roots+=("$1") ;;
          esac
          shift
        done

        tmp=$(mktemp -d)
        trap 'rm -rf "$tmp"' EXIT

        secrets_given=''${secrets:+1}
        if [[ -z "$secrets" ]]; then
          secrets=$(nix eval --raw --impure --expr '(builtins.getFlake (toString ./.)).inputs.secrets.outPath')
        fi

        # Locally built paths, including ones only read at eval time (e.g. importJSON),
        # which other systems' evaluations need but no runtime closure contains
        nix path-info --all --json >"$tmp/info.json"
        jq -r 'to_entries[] | select(.value.ultimate) | .key | select(endswith(".drv") | not)' \
          "$tmp/info.json" >"$tmp/candidates"

        if ((''${#roots[@]})); then
          nix-store --query --requisites "''${roots[@]}" >"$tmp/closure-roots"
          # A hand-given secrets path from another revision would block nothing.
          # One from this checkout can be absent, e.g. the installer has no sops.
          if [[ -n "$secrets_given" ]] && ! grep -qxF "$secrets" "$tmp/closure-roots"; then
            echo "Refusing to push: $secrets is not in the closure of the given roots" >&2
            exit 1
          fi
          cat "$tmp/closure-roots" >>"$tmp/candidates"
        fi
        sort -u "$tmp/candidates" >"$tmp/built"

        nix-store --query --referrers-closure "$secrets" | sort -u >"$tmp/blocked"
        comm -23 "$tmp/built" "$tmp/blocked" >"$tmp/push"

        # niks3 uploads whole closures, so check the full closure before uploading
        xargs -r nix-store --query --requisites <"$tmp/push" >"$tmp/closure"
        if grep -qxF "$secrets" "$tmp/closure"; then
          echo "Refusing to push: secrets are in the closure" >&2
          exit 1
        fi

        echo "Pushing $(wc -l <"$tmp/push") paths"
        if [[ -z "$dry_run" && -s "$tmp/push" ]]; then
          auth=()
          if [[ -n "''${NIKS3_AUTH_TOKEN_SCRIPT:-}" ]]; then
            auth=(--auth-token-script "$NIKS3_AUTH_TOKEN_SCRIPT")
          fi
          niks3 push "''${auth[@]}" --stdin <"$tmp/push"
        fi
      '';
    };
  };
}
