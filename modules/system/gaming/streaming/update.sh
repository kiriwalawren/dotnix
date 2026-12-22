#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGES_NIX="$SCRIPT_DIR/wolf-images.nix"
STREAMING_NIX="$SCRIPT_DIR/game-streaming.nix"
UDEV_RULES="$SCRIPT_DIR/wolf-udev.rules"

for cmd in curl jq nix nix-prefetch-url; do
	command -v "$cmd" &>/dev/null || {
		echo "error: $cmd not found in PATH" >&2
		exit 1
	}
done

update_esde() {
	local image="ghcr.io/games-on-whales/es-de" tag="edge"
	local current_digest current_hash prefetch digest hash

	current_digest=$(grep -oP '(?<=imageDigest = ")[^"]+' "$IMAGES_NIX")
	current_hash=$(grep -A1 'imageDigest = ' "$IMAGES_NIX" | grep -oP '(?<=hash = ")[^"]+')

	echo "Fetching latest digest and hash for $image:$tag..."
	prefetch=$(nix run nixpkgs#nix-prefetch-docker -- \
		--image-name "$image" --image-tag "$tag" \
		--final-image-name "$image" --final-image-tag "$tag" \
		--json --quiet)

	digest=$(jq -r '.imageDigest' <<<"$prefetch")
	hash=$(jq -r '.hash' <<<"$prefetch")

	if [ "$digest" = "$current_digest" ]; then
		echo "es-de already up to date ($digest)"
		return
	fi

	sed -i \
		-e "s|$current_digest|$digest|" \
		-e "s|$current_hash|$hash|" \
		"$IMAGES_NIX"

	echo "Updated es-de: $current_digest -> $digest"
}

update_wolf() {
	local api="https://api.github.com/repos/games-on-whales/wolf"
	local config_path="src/moonlight-server/state/default/config.v7.toml"
	local current_commit current_tag current_hash tag ref commit short latest_config token status url hash

	current_commit=$(grep -oP '(?<=wolfCommit = ")[^"]+' "$STREAMING_NIX")
	current_tag=$(grep -oP '(?<=# )v[^;]+(?=; the image registry)' "$STREAMING_NIX")
	current_hash=$(grep -A2 'wolfDefaultConfig = ' "$STREAMING_NIX" | grep -oP '(?<=hash = ")[^"]+')

	echo "Fetching latest wolf release..."
	tag=$(curl -fsSL "$api/releases/latest" | jq -r '.tag_name')
	ref=$(curl -fsSL "$api/git/ref/tags/$tag")
	commit=$(jq -r '.object.sha' <<<"$ref")
	# annotated tags point at a tag object, not the commit
	if [ "$(jq -r '.object.type' <<<"$ref")" = "tag" ]; then
		commit=$(curl -fsSL "$api/git/tags/$commit" | jq -r '.object.sha')
	fi
	short=${commit:0:7}

	if [ "$commit" = "$current_commit" ]; then
		echo "wolf already up to date ($tag, $short)"
		return
	fi

	latest_config=$(curl -fsSL "$api/git/trees/$commit?recursive=1" |
		jq -r '.tree[].path | select(test("^src/moonlight-server/state/default/config\\.v[0-9]+\\.toml$"))' |
		sort -V | tail -1)
	if [ "$latest_config" != "$config_path" ]; then
		echo "error: wolf $tag ships $latest_config, not $config_path; update manually" >&2
		exit 1
	fi

	token=$(curl -fsSL "https://ghcr.io/token?scope=repository:games-on-whales/wolf:pull" | jq -r '.token')
	status=$(curl -s -o /dev/null -w '%{http_code}' -I \
		-H "Authorization: Bearer $token" \
		-H "Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json" \
		"https://ghcr.io/v2/games-on-whales/wolf/manifests/sha-$short")
	if [ "$status" != "200" ]; then
		echo "error: ghcr.io/games-on-whales/wolf:sha-$short not found (HTTP $status)" >&2
		exit 1
	fi

	url="https://raw.githubusercontent.com/games-on-whales/wolf/$commit/$config_path"
	hash=$(nix-prefetch-url "$url" 2>/dev/null | xargs nix hash convert --hash-algo sha256 --to sri)

	sed -i \
		-e "s|$current_commit|$commit|" \
		-e "s|# $current_tag; the image registry|# $tag; the image registry|" \
		-e "s|$current_hash|$hash|" \
		"$STREAMING_NIX"

	{
		echo "# vendored from games-on-whales/wolf 85-wolf.rules @ $short ($tag)"
		curl -fsSL "https://raw.githubusercontent.com/games-on-whales/wolf/$commit/85-wolf.rules"
	} >"$UDEV_RULES.tmp"
	mv "$UDEV_RULES.tmp" "$UDEV_RULES"

	echo "Updated wolf: $current_tag ($current_commit) -> $tag ($commit)"
}

update_esde
update_wolf
