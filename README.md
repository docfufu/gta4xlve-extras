# Debian and postmarketOS on the Galaxy Tab S6 Lite 2022 (SM-P613, gta4xlve)

Fixes that go on top of [pliskin-industrie/gta4xlve-pmos](https://github.com/pliskin-industrie/gta4xlve-pmos)
(kernel 7.3.3, also running with 7.3.11). That port, and the work by [mikroffarad](https://github.com/mikroffarad/linux/tree/gta4xlve-dev)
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
| Wi-Fi, Bluetooth audio, speakers | works | works, needs a few small fixes |
| USB sticks | works | works |
| Cameras, front and rear | work, autofocus in the rear one | work, autofocus in the rear one |
| Video recording | 720p at 30 fps | 720p at 30 fps |
| Microphone | works | works |
| Light sensor, automatic brightness | works | works |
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
| USB sticks (host mode) | not working | works, the port detects them by itself | `patches/0029-*.patch` |
| Microphone | not working | works, main microphone only | `scripts/microphone-setup.sh` |
| Cameras (front 5 MP, rear 8 MP) | not working | both work at 30 fps, photos in Plasma Camera | `patches/0030-*` to `0033-*`, `scripts/camera-setup.sh` |
| Autofocus and colours, rear camera | fixed focus, pale | sharp in about 1.2 s, calibrated colours | `userspace/libcamera/`, [docs/cameras.md](docs/cameras.md) |
| Video in Plasma Camera | 6 fps with artefacts | 720p at 30 fps | `userspace/plasma-camera/`, [docs/cameras.md](docs/cameras.md) |
| Light sensor | not found | reports lux values to the desktop | `patches/0034-*.patch`, `scripts/rotation-setup.sh` |
| Encrypted internal storage | - | passphrase prompt with on-screen keyboard | `initramfs/`, [docs/encrypted-boot.md](docs/encrypted-boot.md) |
| Charging while switched off | boots the system | charges with the screen off | `initramfs/`, [docs/encrypted-boot.md](docs/encrypted-boot.md) |
| Wi-Fi at boot | sometimes missing | there on every boot so far | `patches/0028-*.patch` |

Not covered: second microphone, headphone jack, tap to focus, hardware video encoding, USB Power Delivery. Keyboards and hubs on the USB port are untested.

Measured once each on my device: 2 % (Debian) and 4 % (postmarketOS, 9 hours) battery overnight in standby, about 9 % per hour of light use.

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

**USB host mode.** Three blocks of the SM5714 work together: Type-C detection at I2C address 0x33 on `i2c11`, the 5 V boost
in the charger (0x49) and the switch for D+/D- (0x25). Patch 0029 supplies 5.1 V with a 900 mA limit, only if nothing else
powers the port, and keeps it off after an overload until you pull the plug. It is USB 2 only, and the port does not charge the
tablet while a device is connected. I tested detach, overload and role changes in QEMU with simulated chips, and a 256 GB stick
followed by a charger on the tablet. **This patch touches the charger chip**, so check afterwards that yours still charges.

**Cameras.** Front: GalaxyCore **GC5035**, 2 lanes on CSIPHY2, I2C 0x37. Rear: Samsung **S5K4HA**, 4 lanes on CSIPHY0,
I2C 0x2d, with a DW9807 compatible lens driver at 0x0c. libcamera 0.8 processes the raw images on the GPU, about 12 ms per
frame at 1280x960. Without a tuning file libcamera does not know these sensors, so colours are neutral at best and it prints
warnings about missing properties. These are harmless.

- **Rear camera silent:** GPIO 10 switches its 1.2 V supply on this board. The panel node had claimed that pin as the
  display's TE input, so the sensor never answered. Patch 0033 releases it.
- **Lens does not answer:** it needs the camera I/O supply (LDO18) as well, which also pulls up its I2C bus.
- **Focus:** position 400 was the sharpest in my sweep at about one metre, patch 0032 makes it the default, so the camera starts
  sharp at that distance. libcamera 0.8 itself does not focus here.
- **Autofocus, colours, video:** these need patched builds of libcamera and Plasma Camera, see [docs/cameras.md](docs/cameras.md).

This builds on other people's work: the sc7180-camss patches by George Chan, the GC5035 driver from ChromeOS, Samsung's
GPL kernel for the register tables, the S5KJN1 driver as a model, and the Galaxy S10 port by omnipha, which showed the S5K4HA
running on mainline. The autofocus comes from SputnikRocket's port for the Galaxy Tab S6.

**Microphone.** The main microphone is ADC1, recorded through `TX_CODEC_DMA_TX_3`. The route to the DSP has to be in the
`SectionVerb` of the UCM profile. If it is only set by the device, PipeWire cannot open the microphone while probing, drops the
whole profile and you are left with "Dummy Output". It records on `hw:0,1`, separate from playback.

**Rotation.** The accelerometer sits behind the ADSP. No kernel change is needed. It takes `hexagonrpcd`, `libssc`,
`iio-sensor-proxy`, Samsung's sensor configuration from the vendor partition, and the registry from `persist`.
The script reads both from **your own** device. The mount matrix is `-1, 0, 0; 0, -1, 0; 0, 0, 1`.

**Light sensor.** A Vishay **VEML3328** behind the same sensor core. Its 3.0 V supply, pm6150l LDO5, had no user in the device
tree, so Linux switched it off and the sensor core found nothing at boot. Patch 0034 keeps it on. `iio-sensor-proxy` then
reports it without further changes, as `rotation-setup.sh` already enables `ssc-light`. Measured: 43 lux in a lit room,
5 when covered. Automatic brightness in Plasma 6.7 and 6.8 works with it.

`hexagonrpcd` checks only once whether `/dev/fastrpc-adsp` exists. If the ADSP comes up a moment later, the service is
skipped and rotation is missing until the next boot. The script now makes it wait for the device.

**iio-sensor-proxy 3.9.** The service takes its D-Bus name before the sensors are open. The libssc drivers iterate the
main loop while opening, so a desktop can claim the sensor in that window. It is then never started, and the orientation
stays `undefined`. `userspace/iio-sensor-proxy-3.9-start-early-claims.patch` starts it once it is open.

## Usage

Apply the kernel patches on top of the 25 patches of the base port and rebuild kernel, DTB and modules
(`CONFIG_TOUCHSCREEN_WACOM_W9000=m`, `CONFIG_TYPEC_SM5714=m`, `CONFIG_USB_DWC3_DUAL_ROLE=y`,
`CONFIG_MEDIA_CAMERA_SUPPORT=y`, `CONFIG_VIDEO_CAMERA_SENSOR=y`, `CONFIG_I2C_QCOM_CCI=m`, `CONFIG_VIDEO_QCOM_CAMSS=m`,
`CONFIG_VIDEO_GC5035=m`, `CONFIG_VIDEO_S5K4HA=m`, `CONFIG_VIDEO_DW9807_VCM=m`, `CONFIG_UDMABUF=y`, `CONFIG_DMABUF_HEAPS_SYSTEM=y`):

```sh
git apply /path/to/gta4xlve-extras/patches/*.patch
```

The kernel is the same for both systems. The scripts below are for postmarketOS, `microphone-setup.sh` and `camera-setup.sh` work on both. For Debian see [docs/debian.md](docs/debian.md).
Run them on a PC that can reach the tablet over SSH. Their messages are in German.

```sh
bash scripts/speakers-setup.sh user@tablet
bash scripts/microphone-setup.sh user@tablet         # after speakers-setup.sh, records a short sample
bash scripts/camera-setup.sh user@tablet             # libcamera, access rights, one test picture per camera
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
(contains the patched source): GPL-3.0. libcamera patches: LGPL-2.1-or-later, tuning file CC0-1.0. Plasma Camera patch: GPL-2.0-or-later. Everything else, including `initramfs/`: GPL-2.0.
