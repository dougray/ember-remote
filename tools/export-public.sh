#!/bin/sh
# Makes or updates the public copy of Ember Remote: the tracked files at HEAD,
# committed in a separate repository, so this repository's history (which has
# device names, home addresses and private notes) is never published.
#
#   tools/export-public.sh [dest] ["commit message"]   default dest: ../ember-remote-public
#
# Refuses to run unless the working tree is clean, private/denylist.txt is
# present, and the personal-string denylist, gitleaks and a home-network
# address scan all pass. It never pushes; publishing is a separate step.
set -e
cd "$(dirname "$0")/.."
SRC=$(pwd)
DEST=${1:-"$SRC/../ember-remote-public"}
VERSION=$(sed -n 's/^MARKETING_VERSION = //p' Config/Phone.xcconfig)
MESSAGE=${2:-"Ember Remote $VERSION"}

die() { echo "export-public: $*" >&2; exit 1; }

# The export replaces everything in DEST but .git, so DEST must never be
# this repo or a folder inside it.
abspath() {
  if [ -d "$1" ]; then (cd "$1" && pwd -P)
  else p=$(dirname "$1"); [ -d "$p" ] || p=$(mkdir -p "$p" && echo "$p"); echo "$(cd "$p" && pwd -P)/$(basename "$1")"; fi
}
SRC_REAL=$(pwd -P)
DEST_REAL=$(abspath "$DEST")
case "$DEST_REAL/" in
  "$SRC_REAL/"*) die "destination $DEST is inside this repository; choose a folder outside it" ;;
esac

[ -z "$(git status --porcelain)" ] || die "commit or stash your changes first"
[ -f private/denylist.txt ] || die "private/denylist.txt is missing; refusing to export without the personal-string check"
command -v gitleaks >/dev/null || die "gitleaks not installed (brew install gitleaks)"

echo "Scanning tracked files..."
DENYLIST_OUT=$(.githooks/check-denylist.sh tree 2>&1) || { echo "$DENYLIST_OUT" >&2; die "denylist matched; fix before exporting"; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
git archive HEAD | tar -x -C "$TMP"
rm -rf "$TMP/private" "$TMP/.superpowers" "$TMP/relay/data"

gitleaks dir --no-banner --redact --config .gitleaks.toml "$TMP" >/dev/null 2>&1 || die "gitleaks found something"

# Home-network addresses and tailnet names. 100.64.0.x is the tests' generic
# example address, so it's allowed. (The Apple team ID, names and devices are
# in private/denylist.txt, checked above, so they never appear in this file.)
HITS=$(grep -rlE '192\.168\.|100\.(6[5-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.|\.ts\.net' "$TMP" \
       | sed "s|^$TMP/||" | grep -v '^\.gitleaks\.toml$' || true)
[ -z "$HITS" ] || { echo "$HITS" >&2; die "home-network identifiers found in the files above"; }

mkdir -p "$DEST"
cd "$DEST"
[ -d .git ] || git init -q -b main
# Replace the working tree with the export (keeping .git).
find . -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
(cd "$TMP" && tar -cf - .) | tar -xf -
git add --all .
if git diff --cached --quiet; then
  echo "Public copy already matches HEAD; nothing to commit."
else
  # A project identity, not a person's, so no name or email is published.
  git -c core.hooksPath=/dev/null -c user.name="Ember Remote" -c user.email="ember-remote@users.noreply.github.com" \
      commit -q -m "$MESSAGE"
  echo "Committed in $DEST: $(git log --oneline -1)"
fi
echo "Not pushed. Review it, then publish deliberately."
