#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 2 ]; then
	echo "Syntax: $0 <version | newest> <info-directory>"
	exit 1
fi

VERSION="$1"
INFO="$2"
URL="${UPSTREAM_URL:-https://github.com/lucinhu/nano_j2me.git}"
MAIN=refs/remotes/upstream/main
KEEP_WORKFLOWS=(
	".github/workflows/libretro_android.yml"
	".github/workflows/sync-upstream.yml"
)

fail() {
	echo "::error title=$1::$2"
	exit 1
}

changes() {
	git log --no-merges --abbrev=7 --format='- %h %s' "$@" || true
}

mkdir -p "$INFO"
git fetch --quiet "$URL" "+refs/heads/main:$MAIN" "+refs/tags/*:refs/tags/*"
BASE=$(git merge-base HEAD "$MAIN")

case "$VERSION" in
newest | "")
	WANTED=$MAIN
	;;
*)
	WANTED=$VERSION
	;;
esac

COMMIT=$(git rev-parse --verify --quiet "$WANTED^{commit}") || fail "Unknown version" "nano_j2me has no version '$VERSION'."
git merge-base --is-ancestor "$COMMIT" "$MAIN" || fail "Unknown version" "'$VERSION' is not on the main branch of nano_j2me."
SHORT=$(git rev-parse --short=10 "$COMMIT")
DATE=$(git show -s --format=%cI "$COMMIT")

if [ "$COMMIT" = "$BASE" ] || git merge-base --is-ancestor "$COMMIT" HEAD; then
	echo "::notice title=nano_j2me::$SHORT is already in alpha-lemuroid."
	{
		echo "SYNC_STATUS=up_to_date"
		echo "UPSTREAM_SHA=$COMMIT"
		echo "UPSTREAM_SHORT=$SHORT"
		echo "UPSTREAM_DATE=${DATE%%T*}"
	} > "$INFO/status.env"
	exit 0
fi

export GIT_AUTHOR_NAME="github-actions[bot]"
export GIT_AUTHOR_EMAIL="41898282+github-actions[bot]@users.noreply.github.com"
export GIT_AUTHOR_DATE="$DATE"
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME"
export GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
export GIT_COMMITTER_DATE="$DATE"

git merge --no-ff --no-commit "$COMMIT" || true
git rev-parse --verify --quiet MERGE_HEAD > /dev/null || fail "Sync stopped" "nano_j2me $SHORT could not be merged."

while IFS= read -r wf; do
	[ -n "$wf" ] || continue
	keep=false
	for allowed in "${KEEP_WORKFLOWS[@]}"; do
		if [ "$wf" = "$allowed" ]; then
			keep=true
			break
		fi
	done
	if [ "$keep" = false ]; then
		git rm -q -f -- "$wf"
	fi
done < <(git ls-files -- '.github/workflows/*.yml' '.github/workflows/*.yaml' | sort -u)

FILES=$(git diff --name-only --diff-filter=U | paste -sd ' ' -)
[ -z "$FILES" ] || fail "Sync stopped" "nano_j2me $SHORT conflicts with our fork in: $FILES."

git commit -q -m "Merge nano_j2me $SHORT"

changes "$COMMIT" --not "$BASE" > "$INFO/changes.txt"
{
	echo "Syncs upstream lucinhu/nano_j2me commit https://github.com/lucinhu/nano_j2me/commit/$COMMIT (${DATE%%T*}) into \`alpha-lemuroid\`."
	echo
	echo "## Upstream changes"
	echo
	head -n 40 "$INFO/changes.txt"
	COUNT=$(wc -l < "$INFO/changes.txt")
	[ "$COUNT" -gt 0 ] || echo "No new commits."
	[ "$COUNT" -le 40 ] || echo "- and $((COUNT - 40)) more"
	echo
	echo "---"
	echo "Core tests passed. Merging this PR will trigger a 4-ABI test artifact build on \`alpha-lemuroid\` (it will **not** overwrite \`android-latest\` until you run a manual release dispatch)."
} > "$INFO/pr-body.md"
rm "$INFO/changes.txt"

{
	echo "SYNC_STATUS=merged"
	echo "UPSTREAM_SHA=$COMMIT"
	echo "UPSTREAM_SHORT=$SHORT"
	echo "UPSTREAM_DATE=${DATE%%T*}"
} > "$INFO/status.env"
cat "$INFO/pr-body.md"
