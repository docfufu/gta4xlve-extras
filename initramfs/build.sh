#!/bin/sh
# Baut auf dem laufenden System das Startsystem, das den internen Speicher entsperrt.
#   sh build.sh ZIELDATEI PARTUUID-INTERN PARTUUID-KARTE
set -eu
Z=$1; INTERN=$2; KARTE=$3; NAME=spieltab; H=$(cd "$(dirname "$0")" && pwd); D=$(mktemp -d /var/tmp/initrd.XXXXXX); trap 'rm -rf "$D"' EXIT
stop() { echo "FEHLER: $*"; exit 1; }
mkdir -p "$D/bin" "$D/usr/bin" "$D/usr/sbin" "$D/etc" "$D/lib" "$D/proc" "$D/sys" "$D/dev" "$D/run" "$D/tmp" "$D/newroot"
# Datei samt Bibliotheken unter demselben Pfad einpacken
lege() { [ -e "$D$1" ] || { mkdir -p "$D$(dirname "$1")"; cp -L "$1" "$D$1"; }; }
pack() {
	lege "$1"
	for l in $(ldd "$1" 2>/dev/null | grep -oE '/[^ )]+' | sort -u); do [ -f "$l" ] && lege "$l"; done
	i=$(head -c 4096 "$1" | tr '\0' '\n' | grep -aoE '^/lib[^ ]*ld-[^ ]*\.so[^ ]*' | head -n1) || true
	[ -n "$i" ] && [ -f "$i" ] && lege "$i"; return 0
}
finde() { for f in "$@"; do [ -x "$f" ] && { echo "$f"; return 0; }; done; return 1; }
BB=$(finde /bin/busybox.static /bin/busybox /usr/bin/busybox) || stop "busybox fehlt"
pack "$BB"; [ "$BB" = /bin/busybox ] || cp -L "$BB" "$D/bin/busybox"
UL=$(command -v unl0kr) || stop "unl0kr fehlt"; CS=$(command -v cryptsetup) || stop "cryptsetup fehlt"
UD=$(finde /usr/lib/systemd/systemd-udevd /lib/systemd/systemd-udevd /sbin/udevd /usr/bin/udevd) || stop "udevd fehlt"
EF=$(command -v e2fsck) || stop "e2fsck fehlt"
UA=$(command -v udevadm) || stop "udevadm fehlt"; BL=$(command -v blkid) || stop "blkid fehlt"
for b in "$UL" "$CS" "$UD" "$UA" "$EF"; do pack "$(readlink -f "$b")"; [ -e "$D$b" ] || { mkdir -p "$D$(dirname "$b")"; ln -s "$(readlink -f "$b")" "$D$b"; }; done
# blkid nur, wenn es nicht von busybox kommt (die Suche ueber /sys geht immer)
case "$(readlink -f "$BL")" in *busybox*) ;; *) pack "$(readlink -f "$BL")"; [ -e "$D$BL" ] || { mkdir -p "$D$(dirname "$BL")"; ln -s "$(readlink -f "$BL")" "$D$BL"; } ;; esac
for l in libgcc_s.so.1 libkmod.so.2 libblkid.so.1 libmount.so.1 libacl.so.1; do for p in /lib /usr/lib /lib/*-linux-gnu; do [ -f "$p/$l" ] && { pack "$p/$l"; break; }; done; done
for r in 50-udev-default 60-evdev 60-input-id 70-touchscreen 90-libinput-fuzz-override; do for p in /usr/lib/udev/rules.d /lib/udev/rules.d; do [ -f "$p/$r.rules" ] && { lege "$p/$r.rules"; break; }; done; done
for d in /usr/share/X11/xkb /usr/share/xkeyboard-config-2 /usr/share/libinput; do [ -d "$d" ] && { mkdir -p "$D$(dirname "$d")"; cp -rL "$d" "$D$d"; }; done
[ -d /usr/share/unl0kr ] && { mkdir -p "$D/usr/share"; cp -rL /usr/share/unl0kr "$D/usr/share/"; }
for g in passwd group; do cp /etc/$g "$D/etc/"; done; : > "$D/etc/fstab"; [ -f /etc/os-release ] && cp -L /etc/os-release "$D/etc/"
cat > "$D/etc/unl0kr.conf" <<'C'
[general]
animations=false
backend=fbdev
timeout=0

[keyboard]
autohide=false
layout=de
popovers=true

[textarea]
obscured=true

[theme]
default=breezy-dark
alternate=breezy-light

[quirks]
fbdev_force_refresh=true
C
printf 'INTERN=%s\nKARTE=%s\nNAME=%s\nUDEVD=%s\nWARTEN=%s\n' "$INTERN" "$KARTE" "$NAME" "$UD" "${WARTEN:-600}" > "$D/etc/entsperren.conf"
# Module und Firmware, ohne die der Bildschirm nicht angeht
KV=${KV:-$(uname -r)}; MODULE=${MODULE-gpio-shared-proxy}; mkdir -p "$D/lib/nachlade"
for m in $MODULE; do
	q=$(find /lib/modules/$KV/ -name "$m.ko*" | head -n1); [ -n "$q" ] || stop "Modul $m fehlt"
	case $q in *.zst) zstd -dcq "$q" ;; *.gz) gzip -dc "$q" ;; *.xz) xz -dc "$q" ;; *) cat "$q" ;; esac > "$D/lib/nachlade/$m.ko"
	[ -s "$D/lib/nachlade/$m.ko" ] || stop "Modul $m nicht lesbar"
done
printf "MODULE='%s'\n" "$MODULE" >> "$D/etc/entsperren.conf"
# Auswahl nur, wenn es ein zweites System gibt
[ -f /debian/etc/spieltab-fertig ] && printf 'AUSWAHL=1\n' >> "$D/etc/entsperren.conf"
[ -f "$H/schrift.psf" ] && cp "$H/schrift.psf" "$D/etc/schrift.psf"
[ -f "$H/tafel" ] && { cp "$H/tafel" "$D/bin/tafel"; chmod 755 "$D/bin/tafel"; TAFEL_PPM=1 chroot "$D" /bin/tafel 3:Test | head -c 2 | grep -q P6 || { rm -f "$D/bin/tafel"; echo "Hinweis: grosse Schrift laeuft nicht, normaler Text"; }; }
for w in qcom/a630_sqe.fw qcom/a630_gmu.bin qcom/sm7125/gta4xlve/a615_zap.mbn; do
	n=0; for q in /lib/firmware/$w /lib/firmware/$w.zst /lib/firmware/$w.xz; do [ -f "$q" ] && { lege "$q"; n=1; }; done
	[ $n = 1 ] || echo "Hinweis: Firmware $w nicht gefunden"
done
[ -n "${VORHER:-}" ] && cp -r "$VORHER"/. "$D/"
cp "$H/init" "$D/init"; chmod 755 "$D/init"
# Startet die Umgebung ueberhaupt? Im Kaefig ausprobieren
chroot "$D" /bin/busybox true || stop "busybox laeuft im Initramfs nicht"
for a in dd od insmod dmesg switch_root timeout mount umount killall cut tr grep head tail basename dirname sleep reboot poweroff cp chmod sync printf; do chroot "$D" /bin/busybox --list | grep -qx "$a" || stop "busybox kann $a nicht"; done
chroot "$D" "$CS" --version >/dev/null || stop "cryptsetup laeuft im Initramfs nicht"
chroot "$D" "$UL" --version || stop "unl0kr laeuft im Initramfs nicht"
chroot "$D" "$EF" -V >/dev/null 2>&1 || stop "e2fsck laeuft im Initramfs nicht"
chroot "$D" "$UA" --version >/dev/null || stop "udevadm laeuft im Initramfs nicht"
(cd "$D" && find . | cpio -o -H newc 2>/dev/null | gzip -9) > "$Z"
gzip -t "$Z"; echo "Initramfs: $(($(wc -c < "$Z") / 1024)) KB"
