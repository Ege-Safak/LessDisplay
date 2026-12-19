<p align="center">
  <img src="Screenshots/LessDisplay.png" width="128" height="128" alt="LessDisplay app icon">
</p>

<p align="center">
  <a href="https://buymeacoffee.com/egesafak"><img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" width="132" alt="Buy me a coffee"></a>
</p>

# LessDisplay

LessDisplay keeps your MacBook’s screen and keyboard dark with the lid open.

I use my MacBook with an external monitor. Closing the lid cuts off the built-in microphone. Opening it lights up the screen and keyboard. I just wanted the mic back.

I didn’t want to install BetterDisplay for one feature, so I built LessDisplay.

With your external monitor connected and awake, **open LessDisplay** to disconnect the built-in display and turn off the keyboard backlight.

**Close and reopen the lid** to restore both. LessDisplay then quits.

## Installation

LessDisplay requires an Apple silicon MacBook running macOS 14 or later. The prebuilt app is signed and notarized.

Unzip the download and move `LessDisplay.app` to **Applications**.

On **base M3 MacBooks**, [BetterDisplay warns](https://betterdisplay.pro/guide/interface-reference/settings/displays/overview/connections/) that reconnecting the built-in display can require a restart.

## Development

LessDisplay uses Apple’s private SkyLight and CoreBrightness frameworks. Run `make check` to build and test the app, or `make status` to inspect your setup without changing it.

## Support

If you enjoy using LessDisplay, you can [buy me a coffee](https://buymeacoffee.com/egesafak).

## License

LessDisplay is licensed under the [GNU General Public License v3.0](LICENSE) (`GPL-3.0-only`).
