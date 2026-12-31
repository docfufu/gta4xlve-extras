# Encrypted internal storage and charging mode

I moved the system from microSD to the internal `userdata` partition, encrypted with LUKS2. The files in `initramfs/` are
what my tablet boots with. They are a **reference, not an installer**: comments and messages are in German, and nothing here
partitions or encrypts anything for you.

> Encrypting `userdata` erases all LineageOS / Android apps and data. Keep a way back (a backup of your own `boot` partition).

## Files

| File | Purpose |
|---|---|
| `init` | asks for the passphrase, unlocks, checks and mounts the file system, then starts it |
| `build.sh OUT INTERNAL-PARTUUID CARD-PARTUUID` | builds the ramdisk on the running system (needs `busybox`, `unl0kr`, `cryptsetup`, `e2fsck`, `udev`) |
| `swap-ramdisk.py OLD.img RAMDISK NEW.img MAX-SIZE` | puts the ramdisk into an existing boot image (header v2), kernel and DTB stay the same |

The prompt is `unl0kr` from [BuffyBox](https://gitlab.postmarketos.org/postmarketOS/buffybox).

## Things that cost me time

- **Black screen.** The panel stays dark without the module `gpio-shared-proxy` ("Cannot get enable GPIO"). The GPU firmware
  has to be in the ramdisk as well.
- **Wait for the real framebuffer.** `/dev/fb0` exists early as `simple`, which is only the bootloader's picture.
- **"Power off" does not work with a cable plugged in.** Samsung's bootloader switches the tablet on again at once and adds
  `androidboot.mode=charger` to the command line. `init` looks for that, turns the screen off and just charges. The power
  key continues to the prompt, unplugging the cable switches the tablet off.
- **Fallback.** Without a picture or without the internal storage, `init` starts the system on the microSD instead.
- **Two systems.** If a second system exists in `/debian` on the same file system, volume up selects it and volume down
  selects the first one.

## Recovery

Keep the last working boot image on your PC. In download mode, `odin4 -a` with a tar that contains only `boot.img` brings it back.
