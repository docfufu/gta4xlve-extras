# Cameras: autofocus, colours, video

The kernel patches and `scripts/camera-setup.sh` are enough for pictures. This page adds autofocus and calibrated colours
for the rear camera, and video recordings without artefacts in Plasma Camera. It needs patched builds of two programs.
Everything was measured on one SM-P613, with postmarketOS edge and Debian forky on 1 and 2 January 2027.

| | Before | Now |
|---|---|---|
| Rear camera focus | fixed, sharp at about one metre | continuous, sharp 1.1 to 1.3 s after the camera starts |
| Rear camera colours | uncalibrated, pale with a grey veil | calibrated |
| 720p recording | 6 fps, picture breaks up on movement | 30 fps, decodes without errors |
| Memory of Plasma Camera while recording | about 900 MB | about 600 MB |

## Autofocus and colours: libcamera 0.8

`userspace/libcamera/` holds two patches for libcamera 0.8.0, they also apply on top of postmarketOS' own package
(`temp/libcamera` in pmaports).

- `0001` adds contrast autofocus to the software ISP. It is **not my work**: it comes unchanged from the Galaxy Tab S6 port
  [SputnikRocket/AOSP-android_device_samsung_gts6lwifi](https://github.com/SputnikRocket/AOSP-android_device_samsung_gts6lwifi)
  (`patches/external/libcamera-upstream/50-softisp-autofocus.patch`).
- `0002` starts it without the application asking for it, makes it about twice as fast, and adds `s5k4ha.yaml`.

Build:

```sh
# libcamera 0.8.0 source, both patches applied
meson setup build --prefix=/usr/local --libdir=lib -Dpipelines=simple -Dipas=softisp -Dsoftisp-gpu=enabled -Dcam=disabled
ninja -C build && sudo ninja -C build install
```

- **Debian:** I rebuilt the package with the patches instead (`dpkg-buildpackage -b`), so that all parts match.
- **postmarketOS:** musl looks in `/lib` before `/usr/local/lib`. With merged `/usr` the packaged library wins, until
  `/etc/ld-musl-aarch64.path` contains `/usr/local/lib:/lib:/usr/lib`. Remove the file together with the library.
- The modules have to be signed by the build they belong to. Do not strip or mix them.

Check it with the camera application closed (`cam` comes with the distribution's libcamera tools):

```sh
LIBCAMERA_LOG_LEVELS='*:INFO,AfContrast:DEBUG' cam -c <id of the back camera> -s width=1280,height=960,role=viewfinder --capture=150
```

It should print `Focused, lens at ...`, around 400 for one to three metres and 460 to 490 for 15 to 20 cm. It focuses on the
middle of the picture. There is no tap to focus. In a very dark room it falls back to about one metre.

**Where the colours come from:** the stock firmware has colour matrices for seven colour temperatures, white points and the black
level for this sensor. I converted these numbers, no Samsung file is included. libcamera's own estimate of the colour temperature
is close to Samsung's white points (incandescent light: 3171 K and 2856 K, daylight: 5857 K and 6500 K).
For the front camera I tried the same and kept the defaults: with the stock matrices the noise in dark areas became colourful.

## Video: Plasma Camera

`userspace/plasma-camera/0001-video-recording.patch`, for 26.08.2 and 26.08.3.

- **Artefacts when something moves:** a timer sent the last camera frame again and again, and set new timestamps each time.
  `QVideoFrame` is explicitly shared, so this also changed the copy that was still waiting in the encoder's queue. Two frames
  then had the same timestamp, the MP4 muxer dropped packets, and the frames after that referred to missing ones.
- **Low frame rate:** the application asked for the full 8 megapixels while recording and scaled every frame on the CPU. It now uses
  1600x900 (rear) or 1280x720 (front). This also stops it from squeezing a 4:3 picture into 16:9.
- **Encoder too slow:** Qt Multimedia uses the `medium` preset of libx264 and has no setting for it. The patch sets `veryfast`.

Choose 720p and 30 fps in the settings. The hardware encoder (Venus) is not used: `h264_v4l2m2m` of FFmpeg hangs
without a kernel message on my tablet.
