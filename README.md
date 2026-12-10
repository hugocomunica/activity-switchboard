<img src="docs/icon.png" width="128" alt="">

# Activity Switchboard

**English** · [Español](README.es.md)

A very light system monitor for the macOS menu bar, for Macs with Apple silicon. It shows CPU, memory and temperature at a glance, helps you close what you are not using, and lets you set the fan speed.

![The Monitor, Apps and Fan tabs](docs/screenshot-en.png)

<p align="center"><img src="docs/several-fans-en.png" width="440" alt="Two fans with a different speed for each"></p>

*On Macs with several fans you can set one speed for all or one for each (experimental: only tested in simulation). App names and fan readings in the screenshots are sample data.*

<p align="center">
  <a href="https://github.com/hugocomunica/activity-switchboard/raw/main/docs/promo.mp4"><img src="docs/demo.gif" width="320" alt="Short demo: the menu bar label, the Monitor and Apps tabs and the fan slider"></a><br>
  <a href="https://github.com/hugocomunica/activity-switchboard/raw/main/docs/promo.mp4">Download the video with sound (25 s)</a>
</p>

## Features

- **Menu bar:** per-core CPU bars, RAM and chip temperature.
- **Monitor:** CPU split into user and system, memory (used, compressed, swap), disk, load per core, temperatures, network traffic and the six busiest processes.
- **Apps:** open apps, background programs, apps unused for over 30 minutes and startup items, with CPU and RAM totals. Nothing is closed without asking first.
- **Fan:** Automatic (default) or Manual with a slider, always within the limits reported by the Mac. On Macs with several fans, one speed for all or one for each.
- **Updates:** the version is at the bottom of the panel, and it turns into an Update link when there is a new one. Nothing is downloaded by itself.
- **Light:** about 13 MB of memory and 0.2 % of one core with the panel closed, measured on an M2. While the panel is open it uses about 25 MB; a minute after you close it, the app restarts itself in the background to give that memory back.
- **Languages:** English, Spanish, French, German, Italian, Portuguese and Chinese (Simplified and Traditional). It follows the language of your Mac.

## What changed in 1.2

- It detects the Mac model, how many fans it has and the temperature sensors of each chip generation.
- Macs with several fans: one speed for all or one for each, with its name (left and right on a MacBook Pro).
- The Fan tab is hidden on Macs without a fan.
- Version number and update notice at the bottom of the panel.
- The fan component is new, so the app asks to install it again the next time you choose Manual.

Fan control has only been tested on a MacBook Pro 13" M2. Everything else was tested with simulated Macs.

## What changed in 1.1

Much lighter with the panel closed, measured side by side on an M2:

| | 1.0 | 1.1 |
|---|---|---|
| Memory after using the panel | 24 MB | 13 MB |
| CPU (one core) | 0.5 % | 0.2 % |

## Compatibility

Requires Apple silicon and macOS 13 or later. Intel Macs are not supported.

| Mac | Monitor and Apps | Fan control |
|---|---|---|
| MacBook Pro 13" M2 | Tested | Tested |
| Other M1 and M2 Macs with a fan | Should work | Likely, untested |
| M3 and later | Should work | Experimental, only tested in simulation |
| MacBook Air | Should work | No fan |

If you try it on another model, please [open an issue](https://github.com/hugocomunica/activity-switchboard/issues/new/choose) and say how it went.

## Install

With [Homebrew](https://brew.sh):

```bash
brew install --cask hugocomunica/tap/activity-switchboard
```

Then follow steps 3 and 4. Or do it by hand:

1. Download the `.dmg` from the [latest release](https://github.com/hugocomunica/activity-switchboard/releases/latest).
2. Open it and drag **Activity Switchboard** to Applications.
3. Open the app. macOS will block it the first time, because it is not notarized by Apple (that requires a paid developer account).
4. Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. You only need to do this once.

The app lives in the menu bar, not in the Dock. If you prefer not to trust a download, build it yourself:

## Build from source

You need the Xcode Command Line Tools (`xcode-select --install`). Xcode is not required.

```bash
git clone https://github.com/hugocomunica/activity-switchboard.git
cd activity-switchboard
./build.sh
open "Activity Switchboard.app"
```

To start it with your Mac, move it to Applications and turn on "Open at login" in the gear menu.

## About the fan control

> **Use it at your own risk.** A fan set too slow lets the chip run hotter.

Reading the speed needs no permission. Changing it does, so the first time you choose Manual the app offers to install a small component that runs as root ([`main.c`](Sources/FanHelper/main.c), installed by [`fan-helper.sh`](Resources/fan-helper.sh)). macOS asks for your password; the app never sees it. You can remove the component from the gear menu.

The component only accepts fan commands, and only from the user who installed it. It goes back to automatic when:

- you quit the app, or the app stops responding for 20 seconds;
- the average CPU or GPU temperature stays above 100 °C for a few seconds, or reaches 105 °C (unless the fan is already near full speed);
- the temperature cannot be read, or macOS keeps taking control back.

## Network use

When you open the panel, at most once a day, the app asks GitHub for the number of the latest version. It sends no data about you or your Mac. That is its only connection.

## Translations

Texts are in `Resources/<language>.lproj/Localizable.strings`. The English text is the key. To add a language, copy `en.lproj`, translate the right-hand side and run `./build.sh`. The translations were made with AI, so corrections are welcome.

## Credits

Created by [Hugo Alfaro](https://github.com/hugocomunica), developed with [Claude](https://claude.com/claude-code).

## License

[MIT](LICENSE)
