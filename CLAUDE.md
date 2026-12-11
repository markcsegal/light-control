# CLAUDE.md: Light Control

Formerly "Key Light Control" (repo `keylight-control`). Renamed for v0.2.0 before
the Elgato Marketplace submission so the name doesn't lead with Elgato's product name.

## Why this exists

Elgato's Stream Deck plugin for Key Lights requires the Control Center Mac app
to be installed and running. The owner didn't want extra vendor software on the
Mac, so this sibling project of `../webcam-control` talks to the light's local
HTTP API from our own code.

## What's here

| Path | What |
|---|---|
| `Sources/KeyLightKit` | `LightState` and `KeyLightClient` (HTTP API), plus `KeyLightBrowser` (Bonjour `_elg._tcp` browsing via NWBrowser, resolved to the `.local` hostname via DNS-SD `DNSServiceResolve`) |
| `Sources/lightctl` | CLI |
| `Sources/LightControlStreamDeck` | Native Swift plugin speaking the Stream Deck WebSocket protocol (same pattern as webcam-control). Icons are drawn in code |
| `streamdeck/manifest.json`, `streamdeck/pi/` | Manifest and a plain-HTML property inspector (manual address, discovery status) |
| `scripts/make-store-assets.swift` | Marketplace app icon and gallery images into `store/` (see header for how to run) |
| `scripts/build-plugin.sh` | Build plus dev install (restarts Stream Deck); `--package` makes a `.streamDeckPlugin` |

Plugin UUID: `io.github.markcsegal.light-control.streamdeck`.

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
- **Marketplace requires** `SDKVersion: 3` and Stream Deck `MinimumVersion` 7.1+ (the Maker
  Console upload check rejects anything less). SDK 3 enables Marketplace DRM, which makes the
  plugin's files immutable: never read our own manifest.json or write into the plugin folder.
  Verified 2026-12-10 that raw-WebSocket getGlobalSettings still gets a didReceiveGlobalSettings reply under SDK 3.

## Status (2026-12-09)

- **v0.1.0 released**: public at https://github.com/markcsegal/light-control,
  with the plugin and CLI signed (Developer ID) and notarized. Release with
  `git tag -a vX.Y.Z && scripts/release.sh`, then `gh release create`.
- Verified by the owner on hardware: all five keys work on a Stream Deck Mini
  with a Key Light MK.2, running the signed release (Little Snitch rule approved once).

- **v0.2.0**: renamed to Light Control (new plugin UUID `io.github.markcsegal.light-control.streamdeck`,
  CLI `lightctl`), white-only action-list icons as the Marketplace requires, softer description.
- Store assets ready in `store/` (`scripts/make-store-assets.swift`; reuses the plugin's Icons.swift).
- **Submitted to the Elgato Marketplace for review 2026-12-10.** The Maker Console has no AI
  toggle, so AI use is declared by an "AI disclosure:" paragraph appended to the listing
  description. Review takes 4–10 working days; feedback arrives by email from maker@elgato.com.
  Next: respond to review feedback, then link the listing from the README.

Ideas: Stream Deck+ dial support (turn for brightness/warmth, press to toggle);
picking a specific light per key when there are several; presets.
