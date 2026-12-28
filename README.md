# LastFill

Fill a login on your phone with LastPass, tap **Send**, and a small USB dongle types it on the computer.
Nothing to install on the computer: the dongle is a normal USB keyboard.

| Login | Text and voice | Settings |
| :---: | :---: | :---: |
| <img src="images/login.png" width="250" alt="Login screen"> | <img src="images/text.png" width="250" alt="Text screen with voice and saved snippets"> | <img src="images/settings.png" width="250" alt="Settings screen"> |

<img src="images/dongle.png" width="770" alt="Dongle screen: ready, PIN, linked, typing, done and error">

*Images from the interface preview, with made-up data.*

- Phone: Android 13 or newer. Dongle: LilyGO T-Dongle-S3.
- Computers: Windows, Linux and Mac. Layouts: Spanish, US, Dvorak, UK.
- Tried so far on Windows with a Spanish keyboard. Linux and Mac still need a real test.
- App and dongle screen in Spanish, English and Russian.

## Install
1. **Phone:** copy `release/LastFill.apk` to the phone and open it.
2. **Dongle:** hold its button while plugging it in, then:
   `esptool --chip esp32s3 write_flash 0x0 release/LastFill-dongle.bin`
   Unplug it and plug it in again without the button.

## First use
1. Hold the dongle button for 5 seconds. It shows a 6-digit PIN.
2. In the app: tap the *Not paired* label at the top and type the PIN. Only this once.
3. Settings, *Which keyboard does this PC use?* on each kind of computer.

## Use
| Mode | Types |
| :--- | :--- |
| Classic | login, Tab, password, Enter |
| Two-Step | login, Enter, wait, password, Enter |
| Custom | only the steps you choose |
| Text | any text, typed, dictated or saved |

**Voice** (Text mode): tap *Voice* to start and *Stop* to finish. Each phrase is added to the box, typed on the
computer, or both, while the phone keeps listening. Speech is recognised on the phone, never online.
Short pauses become commas and long ones full stops, unless Enter is on.

Dongle button: press to stop typing, hold 5 s to forget the phone, press while idle to see USB details.

| Light | Meaning |
| :--- | :--- |
| White, fading | waiting for the phone |
| Amber | showing the PIN, or stopped |
| Blue | connected |
| Green | typing or done |
| Red | error |

## Security
- Bluetooth is encrypted and needs the PIN. One phone per dongle; others are refused.
- Login and password are never stored or logged, on either side. The dongle wipes them after typing.
- They clear from the app after sending, or after 60 s unused.
- Saved texts are **not** encrypted: don't save passwords there.
- The dongle types wherever the cursor is: check the window first.

## Build
- App: `cd mobile`, then `flutter test` and `flutter build apk --release --target-platform android-arm64`.
- Firmware: `pio run -d firmware`.
- Key tables: `python firmware/tools/gen_keymaps.py`, from Unicode CLDR and xkeyboard-config data.