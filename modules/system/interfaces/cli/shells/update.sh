#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FISH_NIX="$SCRIPT_DIR/fish.nix"

owner="pfgray"
repo="fish-completion-sync"

current_rev=$(grep -A2 "repo = \"$repo\"" "$FISH_NIX" | grep -oP '(?<=rev = ")[^"]+')
current_hash=$(grep -A3 "repo = \"$repo\"" "$FISH_NIX" | grep -oP '(?<=sha256 = ")[^"]+')

echo "Fetching latest rev and hash for $owner/$repo..."
prefetch=$(nix run nixpkgs#nix-prefetch-github -- "$owner" "$repo")

rev=$(jq -r '.rev' <<<"$prefetch")
hash=$(jq -r '.hash' <<<"$prefetch")

if [ "$rev" = "$current_rev" ]; then
	echo "$repo already up to date (rev $rev)"
	exit 0
fi

sed -i \
	-e "s|$current_rev|$rev|" \
	-e "s|$current_hash|$hash|" \
	"$FISH_NIX"

echo "Updated $repo: $current_rev -> $rev"
