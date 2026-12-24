# Licenses

**Music Manager** — Copyright (C) 2026 Riccardo Colaiori (cr.developer)
Released under the **GNU General Public License v3.0** (see `../LICENSE`).

## Third-party libraries bundled in the app
| Library | License | Source |
|---|---|---|
| libmtp | LGPL 2.1 or later | https://github.com/libmtp/libmtp |
| libusb | LGPL 2.1 or later | https://github.com/libusb/libusb |

The LGPL 2.1 text is in `LGPL-2.1.txt`. The libraries are separate `.dylib` files in `Music Manager.app/Contents/Frameworks` and can be replaced with your own build. The bundled versions are those installed by Homebrew at build time (`brew list --versions libmtp libusb`) and are listed in each release's notes and in `Music Manager.app/Contents/Resources/BUNDLED-LIBS.txt`.

## Font bundled in the app
| Font | License | Use |
|---|---|---|
| Rajdhani Tabular Medium (derived from Rajdhani Medium 1.201, Copyright (c) 2014 Indian Type Foundry; only the digit spacing changed, renamed) | SIL Open Font License 1.1 | Run Map data dial only |

The license text is in `OFL-Rajdhani.txt` (a copy sits next to the font file, `MusicManager/Fonts/OFL.txt`). The original family is on Google Fonts: https://github.com/google/fonts/tree/main/ofl/rajdhani

## Trademarks
Garmin, Apple, Apple Music and iTunes are trademarks of their respective owners. This project is not affiliated with or endorsed by Garmin or Apple.
