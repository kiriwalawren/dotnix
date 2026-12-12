#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PACKAGES_NIX="$SCRIPT_DIR/packages.nix"

for cmd in awk curl jq nix nix-prefetch-url; do
	command -v "$cmd" &>/dev/null || {
		echo "error: $cmd not found in PATH" >&2
		exit 1
	}
done

# Prints "start end owner repo version" for each mkObsidianPlugin block.
list_plugins() {
	awk '
	/= mkObsidianPlugin \{/ { start = NR; match($0, /^ */); indent = substr($0, 1, RLENGTH); owner = repo = version = ""; next }
	start && match($0, /owner = "[^"]+"/)   { owner = substr($0, RSTART + 9, RLENGTH - 10) }
	start && match($0, /repo = "[^"]+"/)    { repo = substr($0, RSTART + 8, RLENGTH - 9) }
	start && match($0, /version = "[^"]+"/) { version = substr($0, RSTART + 11, RLENGTH - 12) }
	start && $0 == indent "};" {
		if (owner == "" || repo == "" || version == "") { print "error: block at line " start " lacks a literal owner/repo/version" > "/dev/stderr"; exit 1 }
		print start, NR, owner, repo, version; start = 0
	}
	' "$PACKAGES_NIX"
}

update_plugin() {
	local start=$1 end=$2 owner=$3 repo=$4 current=$5 tag file hash
	local range="${start},${end}"

	echo "Fetching latest release for $owner/$repo..."
	tag=$(curl -fsSL "https://api.github.com/repos/$owner/$repo/releases/latest" | jq -r '.tag_name')

	if [ "$tag" = "$current" ]; then
		echo "$repo already up to date ($tag)"
		return
	fi

	local args=(-e "${range}s|version = \"[^\"]*\"|version = \"$tag\"|")
	while read -r file; do
		hash=$(nix-prefetch-url "https://github.com/$owner/$repo/releases/download/$tag/$file" 2>/dev/null |
			xargs nix hash convert --hash-algo sha256 --to sri)
		args+=(-e "${range}s|\"$file\" = \"[^\"]*\"|\"$file\" = \"$hash\"|")
	done < <(sed -n "${range}p" "$PACKAGES_NIX" | grep -oP '"\K[^"]+(?=" = "sha256-)')

	sed -i "${args[@]}" "$PACKAGES_NIX"
	echo "Updated $repo: $current -> $tag"
}

plugins=$(list_plugins)
[ -n "$plugins" ] || {
	echo "error: no mkObsidianPlugin blocks found in $PACKAGES_NIX" >&2
	exit 1
}

while read -r start end owner repo version; do
	update_plugin "$start" "$end" "$owner" "$repo" "$version"
done <<<"$plugins"
