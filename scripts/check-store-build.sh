#!/bin/sh
# Checks a built EmberPhone.app is ready for the App Store:
#   scripts/check-store-build.sh path/to/EmberPhone.app
# Exits non-zero, naming each problem, unless all of these hold.
set -u
app="${1:?usage: check-store-build.sh EmberPhone.app}"
watch="$app/Watch/EmberWatch.app"
fail=0
bad() { echo "FAIL: $*"; fail=1; }
key() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Info.plist" 2>/dev/null; }

[ -d "$watch" ] || bad "watch app not embedded (expected $watch)"
for a in "$app" "$watch"; do
  [ -d "$a" ] || continue
  name=$(basename "$a")
  [ -f "$a/PrivacyInfo.xcprivacy" ] || bad "$name: no PrivacyInfo.xcprivacy"
  [ "$(key "$a" ITSAppUsesNonExemptEncryption)" = "false" ] || bad "$name: ITSAppUsesNonExemptEncryption is not false"
  [ "$(key "$a" CFBundleDisplayName)" = "Ember Remote" ] || bad "$name: display name is not Ember Remote"
done
if find "$app" -name 'EmberLink.apk' | grep -q .; then bad "EmberLink.apk is still bundled"; fi
[ "$(key "$app" CFBundleIdentifier)" = "org.ember-tv.EmberPhone" ] || bad "iPhone bundle ID"
[ -d "$watch" ] && { [ "$(key "$watch" CFBundleIdentifier)" = "org.ember-tv.EmberPhone.watchkitapp" ] || bad "watch bundle ID"; }

[ $fail -eq 0 ] && echo "OK: store build checks passed"
exit $fail
