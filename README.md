# Debian and postmarketOS on the Galaxy Tab S6 Lite 2022 (SM-P613, gta4xlve)

Fixes that go on top of [pliskin-industrie/gta4xlve-pmos](https://github.com/pliskin-industrie/gta4xlve-pmos)
(kernel 7.3.3). That port, and the work by [mikroffarad](https://github.com/mikroffarad/linux/tree/gta4xlve-dev)
it builds on, did the hard part. This repository fills some gaps
and shows how to run **Debian testing with KDE Plasma** on the same kernel.

> Only for SM-P613 / SM-P619 (Snapdragon 720G), **not** SM-P610 / SM-P615 (Exynos).
> Tested on **one** SM-P613, first from microSD, now from encrypted internal storage. Back up your partitions first. Use at your own risk.

| Automatic rotation | S Pen: open a link, select text |
|---|---|
| ![Screen follows the tablet from portrait to landscape and back](docs/rotation.gif) | ![S Pen opens a link and selects text in the browser](docs/pen.gif) |

## Two systems, one kernel

| | postmarketOS / Nura | Debian testing (forky) |
|---|---|---|
| Desktop | KDE Plasma | KDE Plasma 6.7 |
| Display, GPU, touch, S Pen, rotation | works | works |
| Wi-Fi, Bluetooth audio, speakers | works | works, needs three small fixes |
| Encrypted internal storage | works | works |
| How to | [Usage](#usage) | [docs/debian.md](docs/debian.md) |

Both live on the encrypted internal storage of my tablet. Volume up or down picks one at boot.
Debian brings glibc and the large Debian archive, so more ready-made software runs than on Alpine.
There is no ready-made Debian image here: [docs/debian.md](docs/debian.md) lists the packages and fixes you need.

> **Applied patch 0026 before 31 December 2026?** Please take the new version. The first one threw away 15 of 16 pen
> samples, so strokes lagged behind and looked angular. See "Pen samples" below.

## What works with this

| Feature | Before | Now | Where |
|---|---|---|---|
| S Pen (hover, pressure, tilt) | untested | works, about 240 samples per second | `patches/0026-*.patch`, `patches/0027-*.patch` |
| Rotation sensor | not working | works, also after a reboot | `scripts/rotation-setup.sh`, `scripts/iio-sensor-proxy-build.sh` |
| Speakers in the desktop | manual workaround after each boot | automatic, with a UCM profile | `scripts/speakers-setup.sh` |
| Bluetooth audio | controller usually gone after boot | works after every boot so far | `scripts/radio-setup.sh` |
| Encrypted internal storage | - | passphrase prompt with on-screen keyboard | `initramfs/`, [docs/encrypted-boot.md](docs/encrypted-boot.md) |
| Charging while switched off | boots the system | charges with the screen off | `initramfs/`, [docs/encrypted-boot.md](docs/encrypted-boot.md) |
| Wi-Fi at boot | sometimes missing | there on every boot so far | `patches/0028-*.patch` |

Not covered: microphone, headphone jack, cameras, USB host. 

Measured once on my device: about 4 % battery overnight in standby (9 hours), about 9 % per hour of light use.

## Findings

**S Pen.** The digitizer in my tablet is a Wacom **W9019** at I2C address **0x56** (query header at offset 14,
MPU ID 0x43). The driver tells W9019 and W9021 apart by chip ID. It also reports the pen as gone
400 ms after the last data. Otherwise the pen stays "in range" and libinput keeps finger touch blocked. The delay doubles as
palm rejection between strokes and can be changed: `/sys/module/wacom_w9000/parameters/proximity_hold_ms`.
The supply (pm6150l LDO7) must be set to **3296000 uV**: the regulator works in 8 mV steps, and with 3300000 the
whole PMIC regulator block fails to probe and the root device never appears.

**Pen samples.** The low nibble of the first byte is a packet type on the W9021, but on the W9019 it is a counter that goes
up with every message. My first version treated it as a type on both chips and only used every 16th message. Measured while
writing: 16 samples per second before, 241 after.

**I2C read errors.** An I2C read through the GPI DMA controller never frees its TX ring entries. The ring is full after
31 reads, the next one fails with `not enough space in ring, avail:1 required:3`, and the channel is reset. Patch 0027 fixes it.
Before: more than 3000 errors in two hours. After: none.

**Wi-Fi missing after boot.** The Wi-Fi firmware runs on the modem processor. If the modem says HELLO before the kernel
does, the QRTR name service fails to announce the local services (`failed to announce new service`) and never retries.
The modem then stalls. Patch 0028 retries. I reproduced the failure and the fix in QEMU with a delayed HELLO.
On the tablet, 5 of 8 boots showed the stall before, 0 of 4 after. `radio-setup.sh` also installs a small watchdog
that restarts the modem processor if Wi-Fi is still missing. It has not been needed since.

**Bluetooth.** postmarketOS starts `bootmac` from a udev rule to set a generated address. It does so just as the driver
finishes its setup, and the controller disappears from the management interface. With your own address in
`local-bd-address` (see `docs/hacks.md` in the base port) `bootmac` is not needed, so `radio-setup.sh` disables it for
Bluetooth. My setup also has `options hci_uart ibs_host_sleep=0`. I have not tested whether that is still required.

**Slow boot.** `msm-modem-uim-selection` waits about 50 seconds for a SIM slot that a Wi-Fi tablet does not have.
`radio-setup.sh` masks it. Boot time went from 62 to about 20 seconds.

**Speakers.** Playback runs through `QUIN_MI2S_RX Audio Mixer MultiMedia1` into two TAS2562. The profile sets the
channel and moderate gain. **Samsung's speaker protection does not run on mainline**, so do not raise the gain
carelessly. A service rebinds the amplifiers once after boot.

**Rotation.** The accelerometer sits behind the ADSP. No kernel change is needed. It takes `hexagonrpcd`, `libssc`,
`iio-sensor-proxy`, Samsung's sensor configuration from the vendor partition, and the registry from `persist`.
The script reads both from **your own** device. The mount matrix is `-1, 0, 0; 0, -1, 0; 0, 0, 1`.

`hexagonrpcd` checks only once whether `/dev/fastrpc-adsp` exists. If the ADSP comes up a moment later, the service is
skipped and rotation is missing until the next boot. The script now makes it wait for the device.

**iio-sensor-proxy 3.9.** The service takes its D-Bus name before the sensors are open. The libssc drivers iterate the
main loop while opening, so a desktop can claim the sensor in that window. It is then never started, and the orientation
stays `undefined`. `userspace/iio-sensor-proxy-3.9-start-early-claims.patch` starts it once it is open.

## Usage

Apply the kernel patches on top of the 25 patches of the base port and rebuild kernel, DTB and modules
(`CONFIG_TOUCHSCREEN_WACOM_W9000=m`):

```sh
git apply /path/to/gta4xlve-extras/patches/*.patch
```

The kernel is the same for both systems. The scripts below are for postmarketOS, for Debian see [docs/debian.md](docs/debian.md).
Run them on a PC that can reach the tablet over SSH. Their messages are in German.

```sh
bash scripts/speakers-setup.sh user@tablet
bash scripts/radio-setup.sh user@tablet einrichten                                    # then reboot
PERSIST=/path/to/persist.img bash scripts/rotation-setup.sh user@tablet einrichten   # then reboot
bash scripts/rotation-setup.sh user@tablet ausrichten 180                            # then reboot
bash scripts/iio-sensor-proxy-build.sh user@tablet
```

`PERSIST` is your own backup of the `persist` partition. **Never publish it.** Like EFS, it holds data that is unique to your device.

If you ran an older `rotation-setup.sh`, run `einrichten` once more to get the start order fix.

## AI assistance

These fixes were written with an AI coding assistant (Claude) and tested by hand on the device.
For that reason they are not meant for submission to postmarketOS / Nura as they are.

## License

Kernel patches: under the license of the files they change. `iio-sensor-proxy` patch and `scripts/iio-sensor-proxy-build.sh`
(contains the patched source): GPL-3.0. Everything else, including `initramfs/`: GPL-2.0.
