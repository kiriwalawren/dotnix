#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_NIX="$SCRIPT_DIR/default.nix"

owner="vrtmrz"
repo="obsidian-livesync"

for cmd in curl jq nix; do
	command -v "$cmd" &>/dev/null || {
		echo "error: $cmd not found in PATH" >&2
		exit 1
	}
done

current=$(grep -oP '(?<=version \? ")[^"]+' "$DEFAULT_NIX")

echo "Fetching latest release for $owner/$repo..."
tag=$(curl -fsSL "https://api.github.com/repos/$owner/$repo/releases/latest" | jq -r '.tag_name')

if [ "$tag" = "$current" ]; then
	echo "livesync-cli already up to date ($tag)"
	exit 0
fi

hash=$(nix run nixpkgs#nix-prefetch-github -- "$owner" "$repo" --rev "$tag" | jq -r '.hash')

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL "https://raw.githubusercontent.com/$owner/$repo/$tag/package-lock.json" -o "$tmp/package-lock.json"
npm_deps_hash=$(nix run nixpkgs#prefetch-npm-deps -- "$tmp/package-lock.json" 2>/dev/null | tail -1)

sed -i \
	-e "s|version ? \"[^\"]*\"|version ? \"$tag\"|" \
	-e "s|hash ? \"[^\"]*\"|hash ? \"$hash\"|" \
	-e "s|npmDepsHash ? \"[^\"]*\"|npmDepsHash ? \"$npm_deps_hash\"|" \
	"$DEFAULT_NIX"

echo "Updated livesync-cli: $current -> $tag"
