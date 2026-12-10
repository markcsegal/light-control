# Key Light Control

**Control Elgato Key Lights from a Stream Deck without Elgato Control Center.**
The plugin talks to the light directly over your local network, so there's no
extra app to install or keep running on your Mac.

<img src="docs/images/keys.png" width="313" alt="Stream Deck Mini page: Back, Brightness up and down at 40%, Warmer and Cooler at 3100K, and a Power key tinted warm showing On 40%">
<img src="docs/images/actions.png" width="279" alt="Key Light Control actions in the Stream Deck app: Power, Brightness Up, Brightness Down, Warmer, Cooler">

- **Stream Deck plugin** with five keys: **Power**, **Brightness +/−** and
  **Warmer/Cooler**. Each key shows the light's live state, and the Power key
  takes on the light's colour while it's on. Hold a +/− key to keep stepping.
- **`keylightctl`**: a command-line tool for scripts and automation.

> **Not affiliated with, endorsed by, or supported by Elgato or Corsair.**
> "Elgato" and "Key Light" are their trademarks, used here only to say which
> lights this works with.

## Why

Elgato's own Stream Deck plugin only works with the Control Center app
installed and running. But the Key Light already has a small HTTP API built in,
so a Stream Deck plugin can just talk to it directly.

## Install

Get the latest version from the **[Releases page](https://github.com/markcsegal/keylight-control/releases/latest)**.
Everything is signed and notarized by Apple.

- **Stream Deck plugin**: download the `.streamDeckPlugin` file and double-click it.
  The Stream Deck app installs it.
- **Command-line tool** (optional): `keylightctl-x.y.z-macos.zip`.

Then drag the Key Light Control actions onto your keys.

A tidy layout for a small deck like the Stream Deck Mini puts **Power** on the
main page and a folder holding **Brightness +/−** and **Warmer/Cooler**.

Requires macOS 14 or later and Stream Deck 6.4 or later.

## Finding the light

Lights are found automatically with Bonjour, just as Elgato's app finds them.
With several lights, every key controls all of them together. To control one
specific light, or if discovery doesn't work on your network, click any Key
Light Control key in the Stream Deck app and enter the light's IP address under
**Light address**.

If you use a firewall such as Little Snitch, allow `keylight-control-streamdeck`
to connect to your local network (the light listens on port 9123).

## Command line

```sh
keylightctl list                 # find lights
keylightctl status
keylightctl toggle               # on | off | toggle
keylightctl brightness 40        # or +10 / -10
keylightctl kelvin 4000          # 2900–7000, or +200 / -200
keylightctl --host 192.168.1.50 status
```

## Supported lights

Tested on the **Key Light MK.2**. Other Elgato lights that use the same API
(Key Light, Key Light Air, Key Light Mini, Ring Light) should work, but haven't
been tested.

## How it works

The light runs an HTTP server on port 9123:

```
GET/PUT http://<light>:9123/elgato/lights
{"numberOfLights":1,"lights":[{"on":1,"brightness":40,"temperature":250}]}
```

Brightness goes from 3 to 100. `temperature` is in mireds (1,000,000 ÷ Kelvin):
143 is 7000 K and 344 is 2900 K. The Warmer and Cooler keys step 10 mireds at a
time, which looks evenly spaced across the whole range.

The plugin is a native Swift binary that speaks Stream Deck's WebSocket protocol
directly. It uses Apple frameworks only, with no Elgato SDK, Node runtime or
third-party code, and its icons are drawn in code.

## Build

Release builds: `git tag -a vX.Y.Z -m ... && scripts/release.sh` (Developer ID signing and notarization).

```sh
swift build -c release
scripts/build-plugin.sh            # build, install into Stream Deck, restart it
scripts/build-plugin.sh --package  # build a .streamDeckPlugin
```

## License

MIT
