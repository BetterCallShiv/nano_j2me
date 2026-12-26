#!/usr/bin/env bash
set -euo pipefail

ABIS="arm64-v8a armeabi-v7a x86 x86_64"
UPSTREAM=lucinhu/nano_j2me
LATEST=android-latest
PREVIOUS=android-previous
BRANCH=alpha-lemuroid
REPO="${GH_REPO:-}"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

fail() {
	echo "::error title=$1::$2"
	exit 1
}

has() {
	grep -qxF "$1" "$WORK/tags"
}

tag_sha() {
	local info type sha
	info=$(gh api "repos/$REPO/git/ref/tags/$1" --jq '[.object.type, .object.sha] | @tsv' 2> /dev/null || true)
	[ -n "$info" ] || return 0
	read -r type sha <<< "$info"
	if [ "$type" = "tag" ] && [ -n "$sha" ]; then
		sha=$(gh api "repos/$REPO/git/tags/$sha" --jq '.object.sha' 2> /dev/null || true)
	fi
	printf '%s' "$sha"
}

target_commit() {
	local notes="$1" fallback="$2" sha=""
	sha=$(grep -oiE "https://github\.com/$REPO/commit/[0-9a-f]{40}" "$notes" 2> /dev/null | head -n 1 | grep -oE '[0-9a-f]{40}$' || true)
	if [ -n "$sha" ]; then
		printf '%s' "$sha"
	else
		printf '%s' "$fallback"
	fi
}

update_tag() {
	local tag="$1" target="$2"
	[[ "$target" =~ ^[0-9a-fA-F]{40}$ ]] || return 0
	gh api -X PATCH "repos/$REPO/git/refs/tags/$tag" -f sha="$target" -F force=true > /dev/null
}

asset() {
	echo "nano_j2me_libretro_android-$1.zip"
}

fetch() {
	mkdir -p "$WORK/$1"
	gh release download "$1" --pattern '*.zip' --dir "$WORK/$1"
	gh release view "$1" --json body --jq .body | tr -d '\r' > "$WORK/$1/notes.md"
}

sources() {
	grep -oE 'https://github.com/[^ ]+/commit/[0-9a-f]{40}' "$1/notes.md" || true
}

notes() {
	local version base
	version=$(sed -nE 's/^project\(nano_j2me VERSION ([0-9.]+).*/\1/p' CMakeLists.txt)
	base=$(git log --format=%H --grep='^release: ' -1)
	echo "nano_j2me $version with the changes for AlphaLemuroid"
	echo
	git log --no-merges --format='- %h %s' "$base..HEAD"
	echo
	echo "https://github.com/$UPSTREAM/commit/$base"
	echo "https://github.com/$REPO/commit/$(git rev-parse HEAD)"
}

put() {
	local tag="$1" title="$2" source="$3" kind="$4" target="$5" abi files=()
	for abi in $ABIS; do
		unzip -tq "$source/$(asset "$abi")" > /dev/null || fail "Release stopped" "$(asset "$abi") is damaged."
		[ "$(unzip -Z1 "$source/$(asset "$abi")" | grep -c '\.so$')" -eq 1 ] || fail "Release stopped" "There is no core in $(asset "$abi")."
		files+=("$source/$(asset "$abi")")
	done
	if has "$tag"; then
		gh release upload "$tag" "${files[@]}" --clobber
		gh release edit "$tag" --title "$title" --notes-file "$source/notes.md"
		update_tag "$tag" "$target"
	else
		gh release create "$tag" "${files[@]}" --target "$target" --title "$title" --notes-file "$source/notes.md" "$kind"
	fi
	echo "::notice title=$title::$(cd "$source" && sha256sum *.zip | tr '\n' ' ')"
}

if [ -z "$REPO" ]; then
	REPO=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
fi

gh release list --limit 100 --json tagName --jq '.[].tagName' > "$WORK/tags"

case "${1:-}" in
publish)
	notes > "$2/notes.md"
	cat "$2/notes.md" >> "$GITHUB_STEP_SUMMARY"
	latest_target=$(target_commit "$2/notes.md" "${GITHUB_SHA:-$BRANCH}")
	if has "$LATEST"; then
		fetch "$LATEST"
		if [ "$(sources "$2")" != "$(sources "$WORK/$LATEST")" ]; then
			prev_target=$(target_commit "$WORK/$LATEST/notes.md" "$(tag_sha "$LATEST")")
			put "$PREVIOUS" "Previous core" "$WORK/$LATEST" --prerelease "${prev_target:-$BRANCH}"
		fi
	fi
	put "$LATEST" "J2ME core for AlphaLemuroid" "$2" --latest "$latest_target"
	;;
restore)
	has "$PREVIOUS" || fail "Nothing to restore" "There is no previous core."
	fetch "$PREVIOUS"
	restore_target=$(target_commit "$WORK/$PREVIOUS/notes.md" "$(tag_sha "$PREVIOUS")")
	put "$LATEST" "J2ME core for AlphaLemuroid" "$WORK/$PREVIOUS" --latest "${restore_target:-$BRANCH}"
	;;
*)
	echo "Syntax: $0 publish <directory> | restore"
	exit 1
	;;
esac
