# Ember Remote

*A free, open-source remote for your Fire TV: iPhone, Apple Watch and Mac.*

No ads, no accounts, no tracking. Ember Remote talks straight to your TV
over your own Wi-Fi; nothing goes through anyone's servers.

- **iPhone** ([App Store](#app-store)): remote with d-pad, playback and
  volume; your apps with their real names and artwork (opening an app never
  presses keys, so a parental-controls PIN stays in charge); type to the
  TV; a live view of the TV's screen with screenshots and recordings; and
  **Ember Home**, an ad-free home screen for the TV that you set up from
  the phone ([setup and watch guide](home/README.md)).
- **Apple Watch** (comes with the iPhone app): play/pause, volume on the
  Digital Crown, arrows, Back, Home, power and your pinned apps. It works
  through your iPhone; no setup.
- **Mac** (build from source): everything above plus keyboard control,
  APK installs and **second screen**, which uses the TV as another display
  for the Mac.
- **Ember Relay** (optional, for tinkerers): a small Docker service that
  lets a watch control the TV with the phone away. See
  [relay/README.md](relay/README.md).

Ember Remote is not affiliated with Amazon or Apple. "Fire TV" is a
trademark of Amazon.com, Inc.

## App Store

Get [**Ember Remote** on the App Store](https://apps.apple.com/app/id6843251803)
for iPhone and Apple Watch. It's free.

## Set up your TV

1. On the TV, open Settings › My Fire TV › About. Select your device's
   name 7 times until it says you're a developer.
2. Go back to My Fire TV, open **Developer options**, and turn on
   **ADB debugging**.
3. Open Ember Remote. It looks for your TV on your Wi-Fi; if it isn't
   found, type the TV's IP address (Settings › My Fire TV › About › Network).
4. The TV asks "Allow USB debugging?". Tick *Always allow from this
   computer* and choose **Allow**.

Privacy policy and help: see the [project pages](docs/index.html).

## Mac app

### Keyboard

| Key | TV button |
|-----|-----------|
| ↑ ↓ ← → | D-pad |
| Return | Select |
| Esc or Delete | Back |
| H | Home |
| M | Menu |
| Space | Play/pause |
| , and . | Rewind and fast forward |
| = or +, − | Volume up, down |
| 0 | Mute |

Shortcuts with ⌘ are left to the Mac.

### Good to know

- **Protected apps show black** in the live view and in screenshots.
  Netflix, Prime Video and similar apps block screen capture; that's
  their copy protection, not Ember.
- **Volume keys stay with the Mac.** Catching them would need
  Accessibility permission. Use the remote's volume buttons or `=`/`−`.
- **App names and artwork** need Android's `aapt`, which comes with the
  Android build tools (`sdkmanager "build-tools;36.0.0"`). Without it
  apps show their package names.

### Second screen

Ember installs a small app, **Ember Receiver**, on the TV and opens it for
you. On the Mac, choose **Second screen**, pick what to show, and press
**Start**.

- **Extend** adds a new display to the Mac. The first time, macOS asks
  "What do you want to show on …?" Choose **Extended Display** and tick
  **Set as Default** so it won't ask again. Arrange it in System Settings →
  Displays like any monitor.
- **Mirror** shows the Mac's main screen; **One window** shows just the
  window you pick.
- **Sound**: *TV speakers* sends the Mac's sound to the TV and mutes the
  Mac; *Mac speakers* leaves it on the Mac.
- It works on your **home network only**. Over a VPN it would be too slow
  to be useful, so Ember won't try.
- If the Wi-Fi drops, the TV display goes away and windows come back to the
  Mac within a few seconds.
- macOS asks for **Screen Recording** permission (to capture the screen)
  and, with TV speakers, **Audio Recording** permission (to capture sound).
- Copy-protected video (some streaming sites) shows black on the TV; that's
  the site's protection, not Ember.

## Build

    brew install xcodegen android-platform-tools gitleaks
    cp Config/Local.xcconfig.example Config/Local.xcconfig   # add your signing team
    make test   # core library tests
    make run    # build and open the Mac app

Open `Ember.xcodeproj` (made by `xcodegen`) and run the **EmberPhone**
scheme for the iPhone and watch apps. Requires Xcode 26, macOS 14.2+,
iOS 17+ and watchOS 10+. To install APKs from the Mac, also turn on
**Apps from Unknown Sources** on the TV.

## Contributing

Enable the secret-scan hooks once per clone:

    git config core.hooksPath .githooks

Core tests run with `make test`; the receiver's with `make receiver-test`
(needs JDK 21 and the Android SDK). `make receiver` builds the receiver and
bundles it into the app. Read-only checks against a real TV:

    EMBER_TV=<tv-address> swift test --package-path EmberCore --filter LiveTV
    EMBER_TV=<tv-address> scripts/smoke-tv.sh

Neither sends key presses.

## License

MIT. See [LICENSE](LICENSE).
