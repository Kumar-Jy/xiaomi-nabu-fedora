<h1 align="center">Fedora Linux Installer for Xiaomi Pad 5 (nabu)</h1>

<p align="center">Fedora 45 · GNOME · KDE Plasma · Plasma Mobile · ARM64</p>

## Requirements

- Xiaomi Pad 5 (nabu), unlocked bootloader
- `fastboot` for single boot, or [Hybrid TWRP](https://github.com/Kumar-Jy/twrp_device_xiaomi_nabu/releases/tag/mod-hybrid) for dual/triple boot
- Installer artifact from **Actions → Build Fedora Installer** or the latest `fedora-nabu` release:
  - `fedora-nabu-installer-gnome`
  - `fedora-nabu-installer-kde`
  - `fedora-nabu-installer-plasma-mobile`

  All three desktops are built in one run. Set `trigger_release` to publish the release automatically.

## Hardware Status

| Feature | Status | Notes |
| :--- | :---: | :--- |
| Display | ✅ | 2.5K 120Hz |
| Touch | ✅ | 10-point |
| GPU | ✅ | Adreno / MSM DRM |
| Video decode | ✅ | Iris (`iris-vaapi`) |
| Audio | ✅ | Quad speakers |
| Mics | ✅ | Built-in |
| Rear camera | ✅ | OV13B10 |
| Front camera | ✅ | OV8856 |
| Torch | ✅ | Dual LED |
| Wi-Fi | ✅ | WCN3990 |
| Bluetooth | ✅ | WCN3990 |
| Sensors | ✅ | Accel/gyro |
| Rotation | ✅ | Auto |
| Auto-brightness | ✅ | ALS |
| Stylus | ✅ | Pressure/tilt |
| Pen charging | ✅ | Magnetic |
| Keyboard | ✅ | Pogo cover |
| Battery | ✅ | Fast charge |
| USB OTG | ✅ | Drives/hubs |
| DP Alt-Mode | ❌ | No DP routing |
| Widevine L1 | ❌ | L3 only |

## Installation

### Single boot (Fastboot)

Replaces both boot slots and overwrites `userdata` and `cust`. Back up your data.

1. Extract the installer artifact.
2. Boot fastboot: Power + Volume Down.
3. Run `bash flash-linux.sh` on Linux or `flash-linux.bat` on Windows.

Or manually:

```bash
fastboot flash boot_ab DBKP/uefi.img
fastboot flash cust images/esp-single.img
fastboot flash userdata images/rootfs.img
fastboot reboot
```

### Dual / triple boot (TWRP)

1. Boot Hybrid TWRP:

   ```bash
   fastboot boot hybrid-twrp.img
   ```

2. In TWRP terminal, run `partition` to create `linux` and `esp`, then reboot recovery (skip if Windows is already installed).
3. Triple boot only: install Windows first, then return to TWRP.
4. Flash the installer zip in TWRP, then reboot.
5. rEFInd shows Linux, Android, and Windows if installed.

## Login

- User: `user`
- Password / sudo: `123456`

## Kernel Tracks

- `stable` (default, workflow input `7.4`): kernel `7.4.0-krjy`.
- `lts` (fallback, workflow input `7.3`): kernel `7.3.11-krjy`.

Each image includes `/etc/yum.repos.d/nabu.repo` for its channel. Enable only one
channel because track packages share names.

## Kernel Updates

The included `/etc/yum.repos.d/nabu.repo` points to the matching DNF channel:

- `stable`: `https://kumar-jy.github.io/nabu-pkgs/stable/`
- `lts`: `https://kumar-jy.github.io/nabu-pkgs/lts/`

For example, the `stable` repository file is:

```ini
[nabu]
name=Xiaomi Pad 5 (nabu) Fedora stable Repository
baseurl=https://kumar-jy.github.io/nabu-pkgs/stable/
enabled=1
gpgcheck=0
```

To switch channels, change `name` and `baseurl` to the other channel, then update:

```bash
sudo dnf makecache
sudo dnf upgrade
sudo reboot
```

Kernel updates regenerate the UKI automatically.

## Credits

[Kumar-Jy](https://github.com/Kumar-Jy), [rodriguezst](https://github.com/rodriguezst),
[remtrik](https://github.com/remtrik), [map220v](https://github.com/map220v),
[Project Aloha](https://github.com/Project-Aloha),
[TwinbornPlate75](https://github.com/TwinbornPlate75), [timoxa0](https://github.com/timoxa0).
