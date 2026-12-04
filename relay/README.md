# Ember Relay

A small always-on service that lets Apple Watches control Fire TVs over
home Wi-Fi. Fire OS won't take ADB connections from apps on the TV itself,
so the relay holds each TV's ADB connection and the watches talk to the
relay over HTTPS.

## Run it

```bash
docker compose up -d --build
```

The first start creates everything it keeps in `./data`:

| File | What it is |
|---|---|
| `relay.p12`, `.kspass` | the relay's self-signed TLS certificate and its password |
| `adbkey`, `adbkey.pub.der` | the relay's ADB key (each TV asks once to allow it) |
| `relay.json` | TVs, paired watches (token hashes only), the admin token's hash |
| `setup.txt` | the admin token and certificate fingerprint, for Ember's Relay screen on the Mac |

Copy the two lines of `setup.txt` into Ember on the Mac (Relay › Connect),
then add each TV there. The TV shows "Allow USB debugging?": tick
**Always allow** and tap **Allow**.

Watches find the relay by address. The default is `ember-relay.home.arpa:47810`.
If that name doesn't resolve on your Wi-Fi, type the relay's LAN address
(`address:47810`) on the watch's pairing screen instead.

Back up `./data`. Losing it means pairing every watch and allowing every
TV again.

## Security

- Only the house network: no port forwarding, nothing public.
- Each watch has its own token, limited to the TVs chosen when it was paired.
  Removing a watch on the Mac cuts it off at once.
- Logs record the method, path and status of each request, never tokens,
  codes or request bodies.
- **Pairing:** a 6-digit code that never crosses the network. The watch
  proves it knows the code first, for the certificate it saw. A device on
  the network without the code gets five tries, then the code stops
  working. The relay then binds its token and certificate to the code, and
  the watch proves the code once more to switch the token on.
- **Known limit:** someone actively intercepting the watch's Wi-Fi traffic
  during the 10-minute pairing window could capture its first message and
  guess the 6-digit code offline. That's accepted for a home network; a PAKE
  would close it.

## Develop

```bash
./gradlew test
EMBER_RELAY_DATA=/tmp/relay-dev ./gradlew :server:run
```
