#!/bin/sh
# Fails if a library pinned in a Gradle lockfile has an advisory in GitHub's
# Advisory Database. Needs the gh command and GH_TOKEN (both built into
# GitHub's runners).
#   tools/check-advisories.sh LOCKFILE...
[ $# -gt 0 ] || { echo "usage: $0 LOCKFILE..." >&2; exit 2; }
for f in "$@"; do [ -s "$f" ] || { echo "$0: no such lockfile: $f" >&2; exit 2; }; done
# group:artifact:version=configurations  ->  group:artifact@version
deps=$(sed -n 's/^\([^#:=]*:[^:=]*\):\([^=]*\)=.*/\1@\2/p' "$@" | sort -u)
[ -n "$deps" ] || { echo "$0: the lockfiles list no libraries" >&2; exit 2; }
found=0
for d in $deps; do
  # A failed lookup must fail the check, never pass it.
  ids=$(gh api "/advisories?ecosystem=maven&affects=$d" --jq '.[] | select(.withdrawn_at == null) | .ghsa_id') \
    || { echo "$0: could not ask GitHub about $d" >&2; exit 2; }
  if [ -n "$ids" ]; then echo "VULNERABLE $d: $(echo $ids)"; found=1; else echo "ok $d"; fi
done
exit $found
