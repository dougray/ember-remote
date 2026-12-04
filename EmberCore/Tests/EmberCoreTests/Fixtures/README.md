`dumpsys-*.txt` are the `mResumedActivity` / `mCurrentFocus` lines from
`adb shell dumpsys activity activities` and `dumpsys window`, in Fire OS 7
(Android 9) format.

`dumpsys-pin.txt` was captured on 2026-10-25 from a Fire TV Edition TV
while its parental-controls PIN screen was up: the PIN screen is its own
activity (`com.amazon.tv.parentalcontrols/.PINManagementActivity`) and
holds window focus. `dumpsys-plex.txt` is hand-written in the same format.

`apk-*-manifest.axml` and `apk-*-resources.arsc` are the compiled
`AndroidManifest.xml` and `resources.arsc` from this repo's own debug APKs
(Ember Receiver, Ember Home, Ember Link), for the aapt-free badging reader.
