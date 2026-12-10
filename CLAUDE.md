# CLAUDE.md: Key Light Control

## Why this exists

Elgato's Stream Deck plugin for Key Lights requires the Control Center Mac app
to be installed and running. The owner didn't want extra vendor software on the
Mac, so this sibling project of `../webcam-control` talks to the light's local
HTTP API from our own code.

## What's here

| Path | What |
|---|---|
| `Sources/KeyLightKit` | `LightState` and `KeyLightClient` (HTTP API), plus `KeyLightBrowser` (Bonjour `_elg._tcp` browsing via NWBrowser, resolved to the `.local` hostname via DNS-SD `DNSServiceResolve`) |
| `Sources/keylightctl` | CLI |
| `Sources/KeyLightStreamDeck` | Native Swift plugin speaking the Stream Deck WebSocket protocol (same pattern as webcam-control). Icons are drawn in code |
| `streamdeck/manifest.json`, `streamdeck/pi/` | Manifest and a plain-HTML property inspector (manual address, discovery status) |
| `scripts/build-plugin.sh` | Build plus dev install (restarts Stream Deck); `--package` makes a `.streamDeckPlugin` |

Plugin UUID: `io.github.markcsegal.keylight-control.streamdeck`.

## API facts (verified on a Key Light MK.2, firmware 1.0.4)

- `GET/PUT :9123/elgato/lights`. Brightness 3–100; temperature in mireds 143–344
  (7000–2900 K). Other endpoints: `accessory-info`, `lights/settings`.
- Higher mired = **warmer**, the opposite of camera white balance, where higher K looks warmer.

## Decisions and quirks

- **Resolve to the hostname, not an IP.** Connecting to the Bonjour service
  endpoint with NWConnection hung in `preparing`. DNS-SD resolve is instant, and
  a hostname survives DHCP changes.
- Keys show the state of the first light, and every change goes to **all**
  targets. A manual address in global settings overrides discovery.
- PUTs never overlap: held keys coalesce into one follow-up with the latest
  state. Polling (every 2 s) is paused for 1.5 s after a local change, so the keys don't jump back.
- The owner runs **Little Snitch**: new binaries must be allowed before they can
  reach the LAN. A request that times out while curl works means it's blocked.
- No dependencies (Apple frameworks only). Keep the not-affiliated notice.

## Status (2026-12-09)

- **v0.1.0 released**: public at https://github.com/markcsegal/keylight-control,
  with the plugin and CLI signed (Developer ID) and notarized. Release with
  `git tag -a vX.Y.Z && scripts/release.sh`, then `gh release create`.
- Verified by the owner on hardware: all five keys work on a Stream Deck Mini
  with a Key Light MK.2, running the signed release (Little Snitch rule approved once).

Ideas: Stream Deck+ dial support (turn for brightness/warmth, press to toggle);
picking a specific light per key when there are several; presets.
