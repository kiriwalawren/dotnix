#!/usr/bin/env bash
set -euo pipefail

# Updates every plugin built with buildVimPlugin (i.e. not packaged by nixvim).
# `0-unstable-*` versions track the default branch; others track the latest release.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

for cmd in awk curl jq nix; do
	command -v "$cmd" &>/dev/null || {
		echo "error: $cmd not found in PATH" >&2
		exit 1
	}
done

# Prints "file start end owner repo rev version" for each buildVimPlugin block.
list_plugins() {
	local files
	mapfile -d '' -t files < <(find "$SCRIPT_DIR" -name '*.nix' -print0 | sort -z)
	[ ${#files[@]} -gt 0 ] || return 0
	awk '
	FNR == 1 { start = 0 }
	/buildVimPlugin \{/ { start = FNR; match($0, /^ */); indent = substr($0, 1, RLENGTH); owner = repo = rev = version = ""; next }
	start && match($0, /owner = "[^"]+"/)   { owner = substr($0, RSTART + 9, RLENGTH - 10) }
	start && match($0, /repo = "[^"]+"/)    { repo = substr($0, RSTART + 8, RLENGTH - 9) }
	start && match($0, /rev = "[^"]+"/)     { rev = substr($0, RSTART + 7, RLENGTH - 8) }
	start && match($0, /version = "[^"]+"/) { version = substr($0, RSTART + 11, RLENGTH - 12) }
	start && ($0 == indent "})" || $0 == indent "}") {
		if (owner == "" || repo == "" || rev == "" || version == "") { print "error: block at " FILENAME ":" start " lacks a literal owner/repo/rev/version" > "/dev/stderr"; exit 1 }
		print FILENAME, start, FNR, owner, repo, rev, version; start = 0
	}
	' "${files[@]}"
}

update_plugin() {
	local file=$1 start=$2 end=$3 owner=$4 repo=$5 current=$6 version=$7 latest new_rev new_version hash
	local api="https://api.github.com/repos/$owner/$repo"

	if [[ $version == 0-unstable-* ]]; then
		echo "Fetching default branch HEAD for $owner/$repo..."
		latest=$(curl -fsSL "$api/commits/HEAD")
		new_rev=$(jq -r '.sha' <<<"$latest")
		new_version="0-unstable-$(jq -r '.commit.committer.date[:10]' <<<"$latest")"
	else
		echo "Fetching latest release for $owner/$repo..."
		new_rev=$(curl -fsSL "$api/releases/latest" | jq -r '.tag_name')
		new_version=${new_rev#v}
	fi

	if [ "$new_rev" = "$current" ]; then
		echo "$repo already up to date ($current)"
		return
	fi

	hash=$(nix run nixpkgs#nix-prefetch-github -- "$owner" "$repo" --rev "$new_rev" | jq -r '.hash')

	local range="${start},${end}"
	sed -i \
		-e "${range}s|rev = \"[^\"]*\"|rev = \"$new_rev\"|" \
		-e "${range}s|hash = \"[^\"]*\"|hash = \"$hash\"|" \
		-e "${range}s|version = \"[^\"]*\"|version = \"$new_version\"|" \
		"$file"
	echo "Updated $repo: $version -> $new_version"
}

plugins=$(list_plugins)
if [ -z "$plugins" ]; then
	echo "no custom-built plugins found"
	exit 0
fi

while read -r file start end owner repo rev version; do
	update_plugin "$file" "$start" "$end" "$owner" "$repo" "$rev" "$version"
done <<<"$plugins"
