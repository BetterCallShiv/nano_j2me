#!/usr/bin/env bash
set -euo pipefail

ABIS="arm64-v8a armeabi-v7a x86 x86_64"
UPSTREAM=lucinhu/nano_j2me
LATEST=android-latest
PREVIOUS=android-previous
BRANCH=alpha-lemuroid
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

fail() {
	echo "::error title=$1::$2"
	exit 1
}

has() {
	grep -qxF "$1" "$WORK/tags"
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
	echo "https://github.com/$GH_REPO/commit/$(git rev-parse HEAD)"
}

put() {
	local tag="$1" title="$2" source="$3" kind="$4" abi files=()
	for abi in $ABIS; do
		unzip -tq "$source/$(asset "$abi")" > /dev/null || fail "Release stopped" "$(asset "$abi") is damaged."
		[ "$(unzip -Z1 "$source/$(asset "$abi")" | grep -c '\.so$')" -eq 1 ] || fail "Release stopped" "There is no core in $(asset "$abi")."
		files+=("$source/$(asset "$abi")")
	done
	if has "$tag"; then
		gh release upload "$tag" "${files[@]}" --clobber
		gh release edit "$tag" --title "$title" --notes-file "$source/notes.md"
	else
		gh release create "$tag" "${files[@]}" --target "$BRANCH" --title "$title" --notes-file "$source/notes.md" "$kind"
	fi
	echo "::notice title=$title::$(cd "$source" && sha256sum *.zip | tr '\n' ' ')"
}

gh release list --limit 100 --json tagName --jq '.[].tagName' > "$WORK/tags"

case "${1:-}" in
publish)
	notes > "$2/notes.md"
	cat "$2/notes.md" >> "$GITHUB_STEP_SUMMARY"
	if has "$LATEST"; then
		fetch "$LATEST"
		if [ "$(sources "$2")" != "$(sources "$WORK/$LATEST")" ]; then
			put "$PREVIOUS" "Previous core" "$WORK/$LATEST" --prerelease
		fi
	fi
	put "$LATEST" "J2ME core for AlphaLemuroid" "$2" --latest
	;;
restore)
	has "$PREVIOUS" || fail "Nothing to restore" "There is no previous core."
	fetch "$PREVIOUS"
	put "$LATEST" "J2ME core for AlphaLemuroid" "$WORK/$PREVIOUS" --latest
	;;
*)
	echo "Syntax: $0 publish <directory> | restore"
	exit 1
	;;
esac
