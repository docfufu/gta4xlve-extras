# Debian testing (forky) with Plasma

Debian runs with the same kernel, modules and fixes. These packages from Debian itself cover the hardware:

`rmtfs tqftpserv qrtr-tools hexagonrpcd libssc-dev iio-sensor-proxy alsa-ucm-conf mesa-vulkan-drivers libgl1-mesa-dri unl0kr`

Working on my tablet: display, GPU, touch, S Pen, rotation, Wi-Fi, Bluetooth audio, speakers, on-screen keyboard (`plasma-keyboard`).

## What Debian does not do by itself

| Problem | Fix |
|---|---|
| No Wi-Fi adapter | The modem processor needs `modem.mbn` and its `modem.b*` parts. postmarketOS finds them with `msm-firmware-loader` on the modem partition. In Debian I copied them from **my own** device to `/usr/lib/firmware/qcom/sm7125/gta4xlve/` |
| Speakers stay silent | PipeWire picks 24 bit, only 16 bit is audible. Set `audio.format = "S16LE"` for `~alsa_output.*` in a WirePlumber rule |
| Kernel already has a pd-mapper | `systemctl mask pd-mapper.service` (`CONFIG_QCOM_PD_MAPPER=y` in this kernel) |
| Desktop stays black for minutes, no battery icon | with `Install-Recommends "false"`, install `upower` yourself |
| Sensors | `hexagonrpcd` as two services (`-d adsp`, and `-d adsp -s`) with `-R` pointing to the sensor files, started by the `fastrpc-adsp` device |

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
