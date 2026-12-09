<img src="docs/icon.png" width="128" alt="">

# Centralita de Actividad

**English** · [Español](README.es.md)

A very light system monitor for the macOS menu bar, for Macs with Apple silicon. It shows CPU, memory and temperature at a glance, helps you close what you are not using, and lets you set the fan speed.

![The Monitor and Fan tabs](docs/screenshot-en.png)

*Process names in the screenshot are sample data.*

## Features

- **Menu bar:** per-core CPU bars, RAM and chip temperature.
- **Monitor:** CPU split into user and system, memory (used, compressed, swap), disk, load per core, temperatures, network traffic and the six busiest processes.
- **Apps:** open apps, background programs, apps unused for over 30 minutes and startup items, with CPU and RAM totals. Nothing is closed without asking first.
- **Fan:** Automatic (default) or Manual with a slider, always within the limits reported by the Mac.
- **Light:** about 13 MB of memory and around 0.5 % of one core with the panel closed, measured on an M2.
- **Languages:** English, Spanish, French, German, Italian, Portuguese and Chinese (Simplified and Traditional). It follows the language of your Mac.

## Compatibility

Requires Apple silicon and macOS 13 or later. Intel Macs are not supported.

| Mac | Monitor and Apps | Fan control |
|---|---|---|
| MacBook Pro 13" M2 | Tested | Tested |
| Other M1 and M2 Macs with a fan | Should work | Likely, untested |
| M3 and later | Should work, some temperatures may be missing | Experimental, untested |
| MacBook Air | Should work | No fan |

On Macs with two fans, one slider moves both. If you try it on another model, please open an issue and say how it went.

## Build and run

You need the Xcode Command Line Tools (`xcode-select --install`). Xcode is not required.

```bash
git clone https://github.com/hugocomunica/centralita-de-actividad.git
cd centralita-de-actividad
./build.sh
open "Centralita de Actividad.app"
```

To keep it, move the app to your Applications folder and turn on "Open at login" in the gear menu.

## About the fan control

> **Use it at your own risk.** A fan set too slow lets the chip run hotter.

Reading the speed needs no permission. Changing it does, so the first time you choose Manual the app offers to install a small component that runs as root ([`main.c`](Sources/CentralitaVentilador/main.c), installed by [`ventilador.sh`](Recursos/ventilador.sh)). macOS asks for your password; the app never sees it. You can remove the component from the gear menu.

The component only accepts fan commands, and only from the user who installed it. It goes back to automatic when:

- you quit the app, or the app stops responding for 20 seconds;
- the average CPU or GPU temperature stays above 100 °C for a few seconds, or reaches 105 °C (unless the fan is already near full speed);
- the temperature cannot be read, or macOS keeps taking control back.

## Translations

Texts are in `Recursos/<language>.lproj/Localizable.strings`. The Spanish text is the key. To add a language, copy `en.lproj`, translate the right-hand side and run `./build.sh`. The translations were made with AI, so corrections are welcome.

## Credits

Created by [Hugo Alfaro](https://github.com/hugocomunica), developed with [Claude](https://claude.com/claude-code).

## License

[MIT](LICENSE)
