#!/bin/sh
# Fails if a file under DIR holds a home-network address or tailnet name.
# Used by tools/export-public.sh and by the GitHub checks.
#   tools/check-identifiers.sh DIR
# 100.64.0.x is the tests' generic example address, so it's allowed.
[ -d "$1" ] || { echo "usage: $0 DIR" >&2; exit 2; }
HITS=$(grep -rlE --exclude-dir=.git '192\.168\.|100\.(6[5-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.|\.ts\.net' "$1" \
       | sed "s|^$1/||" | grep -v '^\.gitleaks\.toml$' || true)
[ -z "$HITS" ] || { echo "$HITS" >&2; echo "home-network identifiers found in the files above" >&2; exit 1; }
