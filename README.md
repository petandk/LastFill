<p align="center"><img src="images/banner.png" alt="LastFill: your phone fills the login, a tiny USB dongle types it"></p>

<p align="center">
<img src="https://img.shields.io/badge/phone-Android_13+-34D399?style=for-the-badge&logo=android&logoColor=white" alt="Phone: Android 13 or newer">
<img src="https://img.shields.io/badge/dongle-LilyGO_T--Dongle--S3-0EA5E9?style=for-the-badge" alt="Dongle: LilyGO T-Dongle-S3">
<img src="https://img.shields.io/badge/languages-ES_·_EN_·_RU-6366F1?style=for-the-badge" alt="Languages: Spanish, English, Russian">
</p>

Do you keep your passwords in a password manager on your phone, but need to log in on a computer where you can't install it?
**LastFill types the login for you.** Nothing is installed on the computer.

<p align="center"><img src="images/how.png" alt="1. Phone: fill and tap Send. 2. Dongle: receives it over encrypted Bluetooth. 3. Computer: gets typed text."></p>

## 📱 What it looks like

| Login | Text and voice | Settings |
| :---: | :---: | :---: |
| <img src="images/login.png" width="250" alt="Login screen"> | <img src="images/text.png" width="250" alt="Text screen with voice and saved texts"> | <img src="images/settings.png" width="250" alt="Settings screen"> |

<sub>Pictures from the design preview, with made-up data.</sub>

## 🧰 What you need

- An **Android phone** (Android 13 or newer) with your **password manager**.
  It should work with any that supports Android autofill, such as Bitwarden, 1Password or Google Password Manager. So far only **LastPass** has been tested.
- A **LilyGO T-Dongle-S3**: a USB stick with a small screen, a light and one button.
- A computer with **Chrome** or **Edge**, only to prepare the dongle the first time.

### Can I use another board?

It has to be an **ESP32-S3**. Of the common ESP32 chips, it's the only one that can be a USB keyboard and also has Bluetooth.

| Board | Works? | Why |
| :--- | :--- | :--- |
| LilyGO T-Dongle-S3 | ✅ Yes | The one LastFill is made for and tested on |
| Another ESP32-S3 with a screen | 🟠 With changes | Adapt the pins (`firmware/include/config.h`), the screen (`firmware/src/screen.cpp`) and the memory size (`firmware/platformio.ini`), then build it |
| ESP32-S3 without a screen | 🟠 Not yet | The PIN is only shown on the screen, so you couldn't pair it |
| Original ESP32, C3, C6 | ❌ No | They can't be a USB keyboard |
| ESP32-S2 | ❌ No | It has no Bluetooth |

The ready-made `LastFill-dongle.bin` is only for the T-Dongle-S3.

## 🚀 Set it up (only once)

### Step 1: Install the app on your phone

1. Copy [`release/LastFill.apk`](release/LastFill.apk) to your phone.
2. Open it on the phone and accept the installation. Android may ask you to allow apps from outside the Play Store.

### Step 2: Put LastFill on the dongle

1. Download [`release/LastFill-dongle.bin`](release/LastFill-dongle.bin) to your computer.
2. **Press and hold the dongle's button. While still holding it, plug the dongle into the computer. Then let go.**
   The screen stays black. That is normal: the dongle is waiting to be installed.
3. In Chrome or Edge, open [Espressif's web installer](https://espressif.github.io/esptool-js/), the official tool from the maker of the dongle's chip.
4. Click **Connect** and choose the dongle in the list.
5. Set the flash address to `0x0`, choose the `LastFill-dongle.bin` file and click **Program**.
6. When it finishes, **unplug the dongle and plug it back in. This time don't press the button.**

✅ The dongle should now say **READY**, with a white light that slowly fades in and out.

<details>
<summary>Prefer the command line?</summary>

With Python installed, do this instead of steps 3 to 5:

```
pip install esptool
esptool --chip esp32s3 write_flash 0x0 release/LastFill-dongle.bin
```

</details>

### Step 3: Pair the phone with the dongle

1. With the dongle plugged in and working, **hold its button for 5 seconds**. A 6-digit PIN appears on its screen.
2. In the app, tap **Not paired** at the top.
3. Type the PIN on the phone.

✅ The dongle should say **LINKED**, with a blue light. From now on they connect by themselves.

### Step 4: Check the keyboard of each computer

The dongle has to know which keyboard language the computer uses, or symbols like `@` come out wrong.

1. On the computer, open an empty note (Notepad, for example) and click inside it.
2. In the app, open **Settings** (the gear) and tap **Which keyboard does this PC use?**
3. The dongle types a short line. In the app, tap the option that looks the same.

## ⌨️ Use it every day

1. Plug the dongle into the computer.
2. On the computer, **click the box where the login goes**.
3. In the app, fill the login with your password manager and tap **Send**. You can also type it yourself.

> [!WARNING]
> The dongle types wherever the cursor is. Look at the computer before you tap **Send**, so your password doesn't end up in a chat.

### Which mode do I choose?

| Mode | Choose it when | What it types |
| :--- | :--- | :--- |
| 🟢 **Classic** | username and password are on the same page | username, Tab, password, Enter |
| 🔵 **Two-Step** | the password is on a second page, like Google | username, Enter, a short wait, password, Enter |
| 🟣 **Custom** | you only need one part | only the parts you turn on |
| 🟠 **Text** | you want to send anything else | what you write, say or have saved |

### 🎤 Typing with your voice

In **Text** mode, tap **Voice** and talk. Tap **Stop** when you finish.

- **Voice → Text** writes what you say in the app.
- **Voice → Send** types it on the computer, phrase by phrase, while it keeps listening.
- A short pause becomes a comma and a long one a full stop. If **Enter** is on, no punctuation is added for pauses.

Your voice is recognised on the phone itself, not on the internet.

## 💡 What the dongle is telling you

<p align="center"><img src="images/dongle.png" width="770" alt="Dongle screens: ready, PIN, linked, typing, done and error"></p>

| Light | Meaning |
| :--- | :--- |
| ⚪ White, fading | Waiting for your phone |
| 🟠 Amber | Showing the PIN, or you stopped it |
| 🔵 Blue | Connected to your phone |
| 🟢 Green | Typing, or finished |
| 🔴 Red | Something went wrong. The screen and the app say what |
| ⚫ Off | Resting after 30 seconds. It still works |

### The button

| Do this | What happens |
| :--- | :--- |
| Press it while it types | It stops typing |
| Hold it for 5 seconds | It forgets the paired phone and shows a new PIN |
| Hold it while plugging the dongle in | Install mode (black screen), only for Step 2 |

## 🔧 If something doesn't work

| Problem | Try this |
| :--- | :--- |
| The dongle's screen is black | Unplug it and plug it back in, without pressing the button |
| Symbols like `@` or `ñ` come out wrong | Repeat Step 4 on that computer |
| The app asks you to hold the button | Hold the dongle's button for 5 seconds, then tap **Not paired** again |
| The password is typed before its page has loaded | In **Two-Step**, tap the time (`1.8 s`) and make it longer |
| The dongle doesn't connect to a new phone | It works with one phone at a time. Repeat Step 3 with the new one |

## 🔒 Is it safe?

- **Encrypted:** Bluetooth is encrypted, and pairing needs the PIN on the dongle's screen.
- **Only your phone:** the dongle refuses any other.
- **Nothing kept:** your username and password are never saved, on the phone or on the dongle. The app clears them after sending, or after 60 seconds without use.

> [!CAUTION]
> Texts you save in **Text** mode are **not** encrypted. Never save passwords there.

## 💻 Which computers

Windows, Linux and Mac, with Spanish, US, UK and Dvorak keyboards.

> [!NOTE]
> So far it has only been tested on Windows with a Spanish keyboard. Linux and Mac are ready but not tested yet.

<details>
<summary><b>🛠️ For developers: build it yourself</b></summary>

| Folder | What's inside |
| :--- | :--- |
| `mobile/` | Android app (Flutter and Kotlin) |
| `firmware/` | Dongle program (PlatformIO) |
| `release/` | The files ready to install |

```
cd mobile
flutter test
flutter build apk --release --target-platform android-arm64
```

```
pio run -d firmware
```

The keyboard tables come from Unicode CLDR and xkeyboard-config data: `python firmware/tools/gen_keymaps.py`.

</details>

## 📄 License

[MIT](LICENSE): you can use, change and share it if you keep the credit. Parts made by others are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

LastFill is an independent project. It is not made or endorsed by LastPass, any other password manager, LilyGO or Espressif.
