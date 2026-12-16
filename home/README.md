# Ember Home

*A clean, ad-free home screen for your Fire TV, set up from your phone.*

Ember Home is a small app that runs on the TV. It shows your apps, your games
and the TV's inputs, with no ads and no recommendations, and it never goes
online (it doesn't ask for network permission).

Ember Remote for iPhone and Apple Watch is how you set it up and drive it.

## 1. Pair your iPhone with the TV

1. On the TV, open Settings › My Fire TV › About and select your device's name
   7 times, until it says you're a developer.
2. Go back to My Fire TV, open **Developer options** and turn on
   **ADB debugging**.
3. Put the iPhone on the same Wi-Fi and open **Ember Remote**. Tap
   **Scan network**, or type the TV's IP address
   (Settings › My Fire TV › About › Network).
4. The TV asks "Allow USB debugging?". Tick *Always allow from this computer*
   and choose **Allow**.

## 2. Put Ember Home on the TV

In Ember Remote, open the **Home screen** tab:

1. Tap **Install Ember Home**.
2. Choose what goes on the screen: **Add…** under TV apps and Games, the
   arrows to reorder, and red or blue for the colour.
3. Tap **Send to TV**.
4. If it says **Home takeover is off**, tap **Turn it back on**.

With the takeover on, pressing Home on any remote brings up Ember Home. Tap
**Turn it off** at any time to get Amazon's home screen back.

A TV with more than one profile has its own rows for each. A second profile
can be a kids profile, which shows only the apps you picked, with a PIN you
set from the phone before it will switch profiles.

## 3. Add your Apple Watch

There's no second pairing. The watch app comes with the iPhone app and works
through it.

1. On the iPhone, open Apple's **Watch** app and check that **Ember Remote** is
   installed on your watch.
2. In Ember Remote on the iPhone, open the **Apps** tab and touch and hold the
   apps you want on your wrist, then choose **Pin**. With nothing pinned, the
   watch shows the first 12.
3. Open **Ember Remote** on the watch, with the iPhone nearby.

## Simple controls

| You want to | On the watch |
|-------------|--------------|
| Get back to Ember Home | the house button (top right) |
| Move around | the arrows on the red ring |
| Choose something | **OK** |
| Go back | the back arrow |
| Play or pause | ⏯ |
| Volume | the Digital Crown, or the − and + buttons |
| Power | the power button (top left) |
| Open an app | swipe to the Apps page and tap its tile |

The iPhone's **Remote** tab has the same buttons, plus typing on the TV.

## If something doesn't work

- **The watch says it can't reach the TV:** check the TV is on and Ember Remote
  opens on the iPhone and shows *Connected* under **More**.
- **Home shows Amazon's screen again:** open the **Home screen** tab and tap
  **Turn it back on**.
- **You want the watch to work with the iPhone away:** that's what the optional
  [Ember Relay](../relay/README.md) is for.

## Build it yourself

    make home        # build the TV app and bundle it into Ember Remote
    make home-test   # its tests (JDK 21 and the Android SDK)

Ember Remote is not affiliated with Amazon or Apple. "Fire TV" is a trademark
of Amazon.com, Inc.
