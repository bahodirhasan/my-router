# My Router

[O'zbekcha](README.md) | **English**

My Router is a free, open-source desktop app for managing a home **Huawei ONT router**, the kind many fiber (GPON) providers install. See who is connected, block devices and manage Wi-Fi without opening the router's web page. Available for macOS and Windows, in English and Uzbek (the Windows app also has Russian).

## Download

| System | File | Requirements |
|---|---|---|
| **macOS** | [My-Router.zip](https://github.com/bahodirhasan/my-router/releases/latest/download/My-Router.zip) | macOS 14 or later, Apple Silicon or Intel |
| **Windows** | [My-Router-Windows.exe](https://github.com/bahodirhasan/my-router/releases/download/windows-v0.7.0/My-Router-Windows.exe) | 64-bit Windows 11, or Windows 10 with WebView2 |

![My Router widget showing internet status, connected devices, optical signal and temperature](docs/screenshots/tiles-m.png)

## Supported routers

- **EG8145V5:** the main supported model on both systems.
- **HG8245 family:** intended to work with the macOS app. The Windows app has only been tested with the EG8145V5.

Routers from other brands are not supported. If you try another Huawei ONT model, please [tell us how it went](https://github.com/bahodirhasan/my-router/issues).

## Getting started

1. Connect your computer to the router's network by Wi-Fi or cable.
2. Open the app. It is not signed with a commercial certificate, so the system warns you once:
   - **macOS:** move `My Router.app` to **Applications**, then right-click it and choose **Open**. If it still does not open, go to **System Settings → Privacy & Security → Open Anyway**. If asked about local network access, choose **Allow**.
   - **Windows:** choose **More info → Run anyway**, then **Yes** to install it. The app appears in the Start menu; you can uninstall it in Windows Settings.
3. Enter the router's address (usually `192.168.100.1`) and its admin login and password. The login is often printed on the router's label.

If the router's web page is open at the same time, the two may sign each other out. The macOS app reconnects by itself.

## Features

- **Status:** internet connection, optical signal and temperature.
- **Devices:** see who is connected, rename devices, and block or unblock them.
- **Wi-Fi:** network name, password, channel, signal strength, and a QR code for joining from a phone.
- **Guest Wi-Fi:** a separate network, so guests never need your home password.
- **macOS only:** several routers in one app, favorite devices, and desktop widgets in three styles.
- **Windows only:** a tray icon with a small status window.

> **Tested on real hardware:** the Windows app has been used with a real EG8145V5 router, including signing in, viewing status, blocking and unblocking a device, and creating and removing a guest network. Changing the home Wi-Fi name, password, channel or signal strength has so far been tested only against a simulated router.

## Privacy

Your router password is stored in the macOS Keychain or Windows Credential Manager and is sent only to your router.

## Build from source

**macOS** (requires Xcode):

```bash
./build.sh
```

The result is `My Router.app`.

**Windows** (requires Rust):

```powershell
cd windows
cargo test
cargo build --release
```

| Folder | Contents |
|---|---|
| `Sources/RouterBoshqaruv` | macOS app (SwiftUI) |
| `Widget` | macOS desktop widgets (WidgetKit) |
| `windows` | Windows app (Rust) |
| `tools` | Python helpers for studying the router's web interface |

> **Warning:** `tools/dump_pages.py` saves router pages that contain your Wi-Fi password and serial number. Never publish or share the `dump/` folder.

## Contributing

Bug reports and ideas are welcome in [Issues](https://github.com/bahodirhasan/my-router/issues). Include your router model and system version, but never your password, serial number or router page dumps.

## License

[MIT](LICENSE) © 2026 Bahodir Hasanov

My Router is an independent project and is not affiliated with Huawei.
