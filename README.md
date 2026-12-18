<img src="docs/icon.png" width="128" alt="">

# Activity Switchboard

**English** · [Español](README.es.md)

[![Downloads](https://img.shields.io/github/downloads/hugocomunica/activity-switchboard/total?label=downloads&color=30D158)](https://github.com/hugocomunica/activity-switchboard/releases) [![Buy us a coffee](https://img.shields.io/badge/buy%20us%20a%20coffee-PayPal-FFD60A?logo=paypal&logoColor=black)](https://paypal.me/activityswitchboard) [![Ko-fi](https://img.shields.io/badge/Ko--fi-support-FF5E5B?logo=kofi&logoColor=white)](https://ko-fi.com/hugocomunica)

A very light system monitor for the macOS menu bar, for Macs with Apple silicon or Intel. It shows CPU, memory and temperature at a glance, helps you close what you are not using, and lets you set the fan speed.

**Apple silicon** (MacBook Pro)

![The Monitor, Apps, Fan and Battery tabs on an Apple silicon MacBook Pro](docs/apple-silicon-en.png)

**Intel** (Mac Pro)

![The Monitor, Apps and Fan tabs on an Intel Mac with 24 threads, an AMD card and six fans](docs/intel-en.png)

*All figures and app names in the pictures are sample data.*

<p align="center">
  <a href="https://github.com/hugocomunica/activity-switchboard/raw/main/docs/promo-1.5.mp4"><img src="docs/demo-1.5.gif" width="270" alt="Version 1.5: the last hour of your Mac and a menu bar you can customize"></a>
  &nbsp;&nbsp;
  <a href="https://github.com/hugocomunica/activity-switchboard/raw/main/docs/promo.mp4"><img src="docs/demo.gif" width="320" alt="Short demo: the menu bar label, the Monitor and Apps tabs and the fan slider"></a><br>
  <a href="https://github.com/hugocomunica/activity-switchboard/raw/main/docs/promo.mp4">Download the video with sound (26 s)</a> · <a href="https://github.com/hugocomunica/activity-switchboard/raw/main/docs/promo-1.5.mp4">What is new in 1.5, with sound (13 s)</a>
</p>

## Privacy

**Your privacy comes first. This app does not collect a single kilobyte about you.** We have no interest in knowing who you are or what you do with your Mac.

- No analytics, no usage counters, no ads, no account.
- Everything it reads (apps, processes, temperatures, network speed) stays on your Mac and is only used to show it to you.
- Its only connection is a question to GitHub: which is the latest version? It asks when you open the panel, at most once a day, so it can show you the "Update" link. It downloads and installs nothing by itself. You can turn it off from the gear menu, in **Settings**, with **Check for new versions**.
- As with any web page, GitHub sees your IP address. The request only carries the name of the app. Until version 1.3.0, macOS also added the version of the app, the version of the system and your language. It has never included anything about your apps or how you use your Mac, and nothing of this reaches us.

The app explains this too: open the gear menu and choose **Privacy**.

The **Buy us a coffee** button in Settings only opens PayPal in your browser. You can also support the project on [Ko-fi](https://ko-fi.com/hugocomunica).

You do not have to take our word for it: the code is open, and the only connection is in [`Updates.swift`](Sources/ActivitySwitchboard/Updates.swift).

## Features

- **Menu bar:** per-core CPU bars, RAM and chip temperature. Each figure turns yellow when it is high and red when it is very high, and you can turn the colour off for each one.
- **Monitor:** CPU split into user and system, memory (used, compressed, swap), disk, load per core, graphics card (load, memory, temperature and, if the driver reports it, clock), temperatures, network traffic and the six busiest processes.
- **Apps:** open apps, background programs, apps unused for over 30 minutes and startup items, with CPU and RAM totals. Nothing is closed without asking first.
- **Fan:** Automatic (default) or Manual with a slider, always within the limits reported by the Mac. On Macs with several fans, one speed for all or one for each.
- **Battery:** on laptops, charge, health compared with its original capacity, charge cycles, temperature and power.
- **Updates:** the version is at the bottom of the panel, and it turns into an Update link when there is a new one. Nothing is downloaded by itself.
- **Light:** about 15 MB of memory and 0.4 % of one core with the panel closed, measured on an M2, and 5 MB and 0.1 % on the two Intel Macs tested. While the panel is open it uses about 30 MB (11 to 14 MB on Intel); a minute after you close it, the app restarts itself in the background to give that memory back.
- **Languages:** English, Spanish, French, German, Italian, Portuguese, Chinese (Simplified and Traditional) and Russian. It follows the language of your Mac.

## What changed in 1.5

- Click the CPU or Memory ring to see the last hour, with its peak. It is kept in memory only, never on disk.
- Settings: what the menu bar shows and in which order, the yellow and red limits with markers you drag, the rows of Top processes, how often it updates (1, 2 or 5 s) and °C or °F.
- The app is also in Russian.
- A **Buy us a coffee** button. The app is free and will stay free.

## What changed in 1.4

- Colours in the menu bar: white when normal, yellow when high and red when very high. CPU, memory and temperature can be turned off one by one.
- New Battery tab on laptops, with the same health figure as System Settings on the Mac tested.
- New Settings page in the gear menu, with the options that were in the menu.

## What changed in 1.3.1

- New Privacy page in the gear menu.
- The check for new versions can be turned off from the gear menu, and it no longer sends the version of the app, the version of the system or your language.

## What changed in 1.3

- It runs on Intel Macs too, and from macOS 12 Monterey. It is the same download for every Mac.
- Fan control on Intel, with the name each Mac gives to its fans. If they are very different, as in a Mac Pro, the shared slider is a percentage.
- New graphics section: card, load, memory and temperature.
- Opening the app again shows the panel, for when the menu bar is full and macOS hides the icon.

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

Requires macOS 12 Monterey or later, on Apple silicon or Intel.

| Mac | Monitor and Apps | Fan control |
|---|---|---|
| MacBook Pro 13" M2 | Tested | Tested |
| Other M1 and M2 Macs with a fan | Should work | Likely, untested |
| M3 and later | Should work | Experimental, only tested in simulation |
| MacBook Air with Apple silicon | Should work | No fan |
| Mac Pro (5,1) from 2010-2012, macOS 12 | Tested | Tested |
| MacBook Air (7,2) from 2015-2017, macOS 12 | Tested | Tested |
| Other Intel Macs | Should work | Experimental, untested |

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
4. Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. On macOS 12 it is in **System Preferences > Security & Privacy > General**. You only need to do this once.

The app lives in the menu bar, not in the Dock. If you prefer not to trust a download, build it yourself:

## Build from source

You need the Xcode Command Line Tools (`xcode-select --install`). Xcode is not required.

```bash
git clone https://github.com/hugocomunica/activity-switchboard.git
cd activity-switchboard
./build.sh
open "Activity Switchboard.app"
```

To start it with your Mac, move it to Applications and turn on "Open at login" in the gear menu, under Settings.

## About the fan control

> **Use it at your own risk.** A fan set too slow lets the chip run hotter.

Reading the speed needs no permission. Changing it does, so the first time you choose Manual the app offers to install a small component that runs as root ([`main.c`](Sources/FanHelper/main.c), installed by [`fan-helper.sh`](Resources/fan-helper.sh)). macOS asks for your password; the app never sees it. You can remove the component from the gear menu.

The component only accepts fan commands, and only from the user who installed it. It goes back to automatic when:

- you quit the app, or the app stops responding for 20 seconds;
- the average CPU or GPU temperature stays above 100 °C for a few seconds, or reaches 105 °C (unless the fan is already near full speed). On Intel it looks at the hottest sensor, and a Mac Pro has lower limits: 85 °C for the processors, 95 °C for the chipset and 90 °C for the power supply;
- the temperature cannot be read, or macOS keeps taking control back.

## Translations

Texts are in `Resources/<language>.lproj/Localizable.strings`. The English text is the key. To add a language, copy `en.lproj`, translate the right-hand side and run `./build.sh`. The translations were made with AI, so corrections are welcome.

## Credits

Created by [Hugo Alfaro](https://github.com/hugocomunica), developed with [Claude](https://claude.com/claude-code).

## License

[MIT](LICENSE)
