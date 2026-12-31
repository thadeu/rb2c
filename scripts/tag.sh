#!/bin/sh
# Makes a version: it writes the number in the files that have it, closes `## Unreleased` of CHANGELOG.md, makes the
# commit "release: X.Y.Z" and the tag vX.Y.Z, and asks before it pushes.
#
#   scripts/tag.sh patch|minor|major|X.Y.Z [--dry-run] [--yes]
#
# `make tag minor` calls it, and tag.yml too, for a commit "tag(minor): ..." of main. --yes pushes with no question.
# The tag starts release.yml.

set -eu

cd "$(dirname "$0")/.."

VERSION=lib/rb2c/version.rb
CHANGES=CHANGELOG.md

bump="${1:-}"
dry=""
yes=""

[ $# -gt 0 ] && shift

for arg in "$@"; do
  case "$arg" in
    --dry-run) dry=1 ;;
    --yes | -y) yes=1 ;;
    *)
      echo "tag: there is no option $arg. It has --dry-run and --yes" >&2

      exit 2
      ;;
  esac
done

# A dry run says what is wrong, and goes on.
stop() {
  echo "tag: $1" >&2

  [ -n "$dry" ] || exit 1
}

bump="${bump#v}"

if ! echo "$bump" | grep -qE '^(patch|minor|major|[0-9]+\.[0-9]+\.[0-9]+)$'; then
  echo "usage: make tag patch|minor|major|X.Y.Z" >&2

  exit 2
fi

branch="$(git rev-parse --abbrev-ref HEAD)"

[ "$branch" = main ] || stop "you are on $branch, and not on main"
[ -z "$(git status --porcelain)" ] || stop "there are files without a commit"

git fetch --quiet --tags origin main
git merge-base --is-ancestor origin/main HEAD || stop "origin/main has commits that are not here. Pull first"

last="$(git tag --list 'v*' --sort=-v:refname | head -n 1)"
current="${last#v}"
current="${current:-0.0.0}"

major="$(echo "$current" | cut -d. -f1)"
minor="$(echo "$current" | cut -d. -f2)"
patch="$(echo "$current" | cut -d. -f3)"

case "$bump" in
  major) next="$((major + 1)).0.0" ;;
  minor) next="$major.$((minor + 1)).0" ;;
  patch) next="$major.$minor.$((patch + 1))" ;;
  *) next="$bump" ;;
esac

highest="$(printf '%s\n%s\n' "$current" "$next" | sort -V | tail -n 1)"

if [ "$next" = "$current" ] || [ "$highest" != "$next" ]; then
  stop "$next is not higher than $current"
fi

if [ -z "$(awk '/^## Unreleased/ { on = 1; next } /^## / { on = 0 } on && NF' "$CHANGES")" ]; then
  stop "there is nothing under \`## Unreleased\` in $CHANGES. Say what changed first"
fi

echo "tag: ${last:-no version} -> v$next"

if [ -n "$dry" ]; then
  echo "tag: a dry run, so nothing changed"

  exit 0
fi

trap 'rm -f "$VERSION.tmp" "$CHANGES.tmp"' EXIT

sed -E "s/(VERSION = ')[^']+/\1$next/" "$VERSION" > "$VERSION.tmp"
awk -v title="## $next - $(date -u +%Y-%m-%d)" '{ print } /^## Unreleased/ { print ""; print title }' "$CHANGES" > "$CHANGES.tmp"

for file in "$VERSION" "$CHANGES"; do
  mv "$file.tmp" "$file"
done

git add "$VERSION" "$CHANGES"
git commit --quiet -m "release: $next"
git tag "v$next"

echo "tag: made the commit and the tag v$next"

if [ -z "$yes" ]; then
  printf 'Push main and v%s to GitHub? [y/N] ' "$next"
  read -r yes || yes=""
fi

case "$yes" in
  1 | y | Y | s | S)
    git push --quiet --atomic origin main "v$next"

    echo "tag: v$next is on GitHub"
    ;;
  *)
    echo "tag: not pushed. To push: git push --atomic origin main v$next"
    echo "tag: to undo: git tag -d v$next && git reset --hard HEAD~1"
    ;;
esac
