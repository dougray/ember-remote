#!/bin/sh
# Read-only check that a TV answers the way Ember expects. Sends no key
# presses, so it's safe on a TV with a parental-controls PIN.
#   EMBER_TV=192.0.2.10:5555 scripts/smoke-tv.sh
set -eu
: "${EMBER_TV:?set EMBER_TV to the TV address, e.g. EMBER_TV=192.0.2.10:5555}"
case "$EMBER_TV" in *:*) ;; *) EMBER_TV="$EMBER_TV:5555" ;; esac
out=${TMPDIR:-/tmp}/ember-smoke.png

adb connect "$EMBER_TV"
echo "model:      $(adb -s "$EMBER_TV" shell getprop ro.product.model | tr -d '\r')"
echo "fire os:    $(adb -s "$EMBER_TV" shell getprop ro.build.version.name | tr -d '\r')"
echo "foreground: $(adb -s "$EMBER_TV" shell "dumpsys activity activities | grep -m1 mResumedActivity" 2>/dev/null | tr -d '\r' | sed 's/^ *//')"
# Fire OS prints a debug line before the PNG; keep from the PNG signature on.
adb -s "$EMBER_TV" exec-out screencap -p | perl -0777 -pe 's/^.*?(?=\x89PNG)//s' > "$out"
echo "screenshot: $out ($(wc -c < "$out" | tr -d ' ') bytes)"
