# Debian testing (forky) with Plasma

Debian runs with the same kernel, modules and fixes. These packages from Debian itself cover the hardware:

`rmtfs tqftpserv qrtr-tools hexagonrpcd libssc-dev iio-sensor-proxy alsa-ucm-conf mesa-vulkan-drivers libgl1-mesa-dri unl0kr`

Working on my tablet: display, GPU, touch, S Pen, rotation, Wi-Fi, Bluetooth audio, speakers, microphone (`scripts/microphone-setup.sh`), USB sticks, both cameras (`scripts/camera-setup.sh`), standby, on-screen keyboard (`plasma-keyboard`).

## What Debian does not do by itself

| Problem | Fix |
|---|---|
| No Wi-Fi adapter | The modem processor needs `modem.mbn` and its `modem.b*` parts. postmarketOS finds them with `msm-firmware-loader` on the modem partition. In Debian I copied them from **my own** device to `/usr/lib/firmware/qcom/sm7125/gta4xlve/` |
| Speakers stay silent | PipeWire picks 24 bit, only 16 bit is audible. Set `audio.format = "S16LE"` for `~alsa_output.*` in a WirePlumber rule |
| Kernel already has a pd-mapper | `systemctl mask pd-mapper.service` (`CONFIG_QCOM_PD_MAPPER=y` in this kernel) |
| Desktop stays black for minutes, no battery icon | with `Install-Recommends "false"`, install `upower` yourself |
| Sensors | `hexagonrpcd` as two services (`-d adsp`, and `-d adsp -s`) with `-R` pointing to the sensor files, started by the `fastrpc-adsp` device |
| Password field on the lock screen vanishes as soon as you lift your finger | Plasma 6.7 bug ([KDE 507516](https://bugs.kde.org/show_bug.cgi?id=507516)), does not happen with 6.8.4 on postmarketOS. `scripts/lockscreen-touch-fix.sh` patches the QML file and repeats that after updates. **Applied it before the evening of 1 January 2027? Please run it again:** the first version could leave you with a lock screen that ignores Enter, if you touched it within the 5 seconds grace period after an automatic lock |
| Programs killed when memory runs out | Debian sets up no swap. Install `systemd-zram-generator` with `zram-size = ram`, `compression-algorithm = zstd` (the only one in this kernel) |
| Tablet does not wake up from standby | The two `hexagonrpcd` services have to stop before suspend, as they do in postmarketOS: `Conflicts=suspend.target` and `Before=suspend.target` in the `[Unit]` section. Before: 0 of 1 resumes, after: 4 of 4 |

WirePlumber rule, `/etc/wireplumber/wireplumber.conf.d/51-gta4xlve.conf`:

```
monitor.alsa.rules = [
  {
    matches = [ { node.name = "~alsa_output.*" } ]
    actions = { update-props = { audio.format = "S16LE", audio.rate = 48000 } }
  }
]
```

Do not publish firmware or sensor files from your device. They belong to Samsung and Qualcomm, and the sensor registry is unique to your tablet.
