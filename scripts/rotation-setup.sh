#!/bin/bash
# Automatische Drehung fuer das Galaxy Tab S6 Lite 2022 (Lagesensor am ADSP).
#   bash rotation-setup.sh user@tablet einrichten    danach Tablet neu starten
#   bash rotation-setup.sh user@tablet test
#   bash rotation-setup.sh user@tablet ausrichten 180   (0, 90, 180, 270), danach neu starten
#   bash rotation-setup.sh user@tablet entfernen     danach Tablet neu starten
# Internen Speicher und Sicherung liest das Skript nur.
set -euo pipefail
Z="${1:-}"; M="${2:-}"
[ -n "$Z" ] || { echo "Ziel fehlt, z. B. user@tablet" >&2; exit 1; }
case "$M" in
	einrichten|test|entfernen) ;;
	ausrichten) case "${3:-}" in 0|90|180|270) ;; *) echo "0, 90, 180 oder 270 angeben" >&2; exit 1;; esac ;;
	*) echo "einrichten, test, ausrichten oder entfernen angeben" >&2; exit 1;;
esac
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir "$T/drehung"

cat > "$T/drehung/super.py" <<'E1'
"""Gibt die dmsetup-Tabelle einer logischen Partition aus super aus (liest nur)."""
import struct, sys
dev, name = sys.argv[1], sys.argv[2]
with open(dev, "rb") as f:
    f.seek(4096)
    geo = f.read(52)
    magic, _, _, maxsize, slots, _ = struct.unpack("<II32sIII", geo)
    if magic != 0x616C4467:
        sys.exit("super: Kopf nicht erkannt")
    for slot in range(slots):
        base = 12288 + slot * maxsize
        f.seek(base)
        h = f.read(128)
        if struct.unpack_from("<I", h)[0] != 0x414C5030:
            continue
        hsize = struct.unpack_from("<I", h, 8)[0]
        po, pn, ps, eo, en, es = struct.unpack_from("<6I", h, 80)
        f.seek(base + hsize)
        t = f.read(maxsize - hsize)
        for i in range(pn):
            p = po + i * ps
            nm = t[p:p + 36].split(b"\0")[0].decode()
            first, num = struct.unpack_from("<II", t, p + 40)
            if nm not in (name, name + "_a") or not num:
                continue
            pos = 0
            for e in range(first, first + num):
                n, typ, data, _src = struct.unpack_from("<QIQI", t, eo + e * es)
                print(pos, n, "linear %s %d" % (dev, data) if typ == 0 else "zero")
                pos += n
            sys.exit(0)
sys.exit("super: Partition %s nicht gefunden" % name)
E1

cat > "$T/drehung/einrichten.sh" <<'E2'
set -u
cd "$(dirname "$0")"
R=/usr/share/qcom/sm7125/Samsung/gta4xlve
stop() { echo "FEHLER: $*"; exit 1; }
echo "== Kernel"
ls -l /dev/fastrpc-* 2>&1
[ -e /dev/fastrpc-adsp ] || stop "/dev/fastrpc-adsp fehlt, Ausgabe bitte schicken"
echo "== Programme"
PK="hexagonrpcd hexagonrpcd-systemd hexagonrpcd-udev libssc iio-sensor-proxy iio-sensor-proxy-systemd iio-sensor-proxy-udev device-mapper erofs-utils python3"
apk add --no-interactive $PK </dev/null >/tmp/drehung-apk.log 2>&1 || { tail -5 /tmp/drehung-apk.log; for p in $PK; do apk add --no-interactive $p </dev/null >/dev/null 2>&1 || echo "fehlt: $p"; done; }
for c in hexagonrpcd ssccli dmsetup python3; do command -v $c >/dev/null || stop "$c fehlt"; done
echo "== Sensor-Einstellungen vom internen Speicher (nur lesen)"
S=$(readlink -f /dev/disk/by-partlabel/super) && [ -b "$S" ] || stop "Partition super nicht gefunden"
python3 super.py "$S" vendor > tabelle || stop "vendor nicht gefunden"
dmsetup remove drehung-vendor 2>/dev/null
dmsetup create --readonly drehung-vendor < tabelle || stop "vendor nicht lesbar"
V=/dev/mapper/drehung-vendor; A=/var/tmp/drehung-vendor; rm -rf $A; mkdir -p $A
[ -e $V ] || dmsetup mknodes
if [ "$(od -An -tx1 -j1024 -N4 $V | tr -d ' \n')" = e2e1f5e0 ]; then
	echo "Dateisystem: erofs"; fsck.erofs --extract=$A/x --overwrite $V >/tmp/drehung-erofs.log 2>&1 || tail -3 /tmp/drehung-erofs.log
	Q=$A/x
else
	mkdir -p $A/m; mount -t ext4 -o ro,noload $V $A/m 2>/dev/null || mount -o ro $V $A/m || stop "vendor laesst sich nicht oeffnen"
	Q=$A/m
fi
rm -rf neu; mkdir -p neu/sensors/config neu/sensors/registry neu/socinfo neu/dsp neu/acdb
cp $Q/etc/sensors/config/* neu/sensors/config/ 2>/dev/null
cp $Q/etc/sensors/sns_reg_config neu/sensors/sns_reg.conf 2>/dev/null
[ -d $Q/dsp ] && cp -r $Q/dsp/. neu/dsp/ 2>/dev/null
[ $Q = $A/m ] && umount $A/m
dmsetup remove drehung-vendor; rm -rf $A
cp registry/* neu/sensors/registry/ 2>/dev/null
n() { ls "$1" | wc -l; }
echo "Einstellungen: $(n neu/sensors/config)  Kalibrierung: $(n neu/sensors/registry)  DSP-Dateien: $(find neu/dsp -type f | wc -l)"
[ "$(n neu/sensors/config)" -gt 0 ] || stop "keine Sensor-Einstellungen gefunden"
[ -s neu/sensors/sns_reg.conf ] || echo "Hinweis: sns_reg_config fehlt"
echo "== Fuer welche Hardware die Einstellungen gelten"
grep -ohE '"(hw_platform|soc_id|platform_subtype_id|platform_version|platform_subtype)" *: *\[[^]]*\]' neu/sensors/config/*.json | sort | uniq -c | sort -rn | head -8
ls neu/sensors/config | tr '\n' ' '; echo
# Angaben zum Chip, die Android unter /sys/devices/soc0 zeigt
W=$(grep -ohE '"hw_platform" *: *\[[^]]*\]' neu/sensors/config/*.json | grep -oE '"[A-Za-z0-9]+"' | tr -d '"' | grep -v hw_platform | sort | uniq -c | sort -rn | awk 'NR==1{print $2}')
for f in /sys/devices/soc0/*; do [ -f "$f" ] && cat "$f" > "neu/socinfo/$(basename "$f")" 2>/dev/null; done
echo 443 > neu/socinfo/soc_id
echo "${W:-IDP}" > neu/socinfo/hw_platform
echo 0 > neu/socinfo/platform_subtype_id; echo Unknown > neu/socinfo/platform_subtype; echo 65536 > neu/socinfo/platform_version
echo "Plattform: $(cat neu/socinfo/hw_platform)"
mkdir -p "$(dirname $R)"; rm -rf $R; cp -r neu $R; chown -R root:root $R; chmod -R a+rX $R
echo "== Dienste"
for d in rootpd sensorspd; do
	u=hexagonrpcd-adsp-$d.service; x=""; [ $d = sensorspd ] && x=" -s"
	mkdir -p /etc/systemd/system/$u.d
	printf '[Unit]\nConditionPathExists=\nWants=dev-fastrpc\\x2dadsp.device\nAfter=dev-fastrpc\\x2dadsp.device\n\n[Service]\nExecStart=\nExecStart=/usr/bin/hexagonrpcd -f /dev/fastrpc-adsp -d adsp -R %s%s\n' "$R" "$x" > /etc/systemd/system/$u.d/gta4xlve.conf
done
mkdir -p /etc/systemd/system/iio-sensor-proxy.service.d /etc/udev/rules.d
printf '[Unit]\nAfter=hexagonrpcd-adsp-sensorspd.service\nStartLimitIntervalSec=0\n\n[Service]\nRestart=on-failure\nRestartSec=5\n' > /etc/systemd/system/iio-sensor-proxy.service.d/gta4xlve.conf
echo 'SUBSYSTEM=="misc", KERNEL=="fastrpc-adsp*", ENV{IIO_SENSOR_PROXY_TYPE}="ssc-accel ssc-light"' > /etc/udev/rules.d/81-gta4xlve-sensoren.rules
systemctl daemon-reload
systemctl enable hexagonrpcd-adsp-rootpd hexagonrpcd-adsp-sensorspd 2>&1 | grep -iv created
echo "EINRICHTUNG FERTIG, jetzt Tablet neu starten"
E2

cat > "$T/drehung/test.sh" <<'E3'
echo "== Dienste"
for u in hexagonrpcd-adsp-rootpd hexagonrpcd-adsp-sensorspd iio-sensor-proxy; do echo "$u: $(systemctl is-active $u)"; done
journalctl -b --no-pager -u hexagonrpcd-adsp-rootpd -u hexagonrpcd-adsp-sensorspd -u iio-sensor-proxy 2>/dev/null | tail -20
echo "== Kernel"
journalctl -k -b --no-pager | grep -iE 'fastrpc|remoteproc.*(adsp|62400000|crash)|sensor_pd|sns' | tail -15
miss() { timeout 6 ssccli --sensor accelerometer </dev/null 2>&1 | tail -2; }
for lage in "FLACH auf den Tisch legen, Bildschirm nach oben" "QUER aufrecht halten, wie beim Filmschauen" "HOCHKANT halten, linke Seite vom Filmschauen nach unten"; do
	printf '\nTablet %s, dann Enter: ' "$lage"; read -r _
	miss
done
echo; echo "== Was der Desktop bekommt (Tablet jetzt 8 Sekunden lang langsam drehen)"
timeout 8 monitor-sensor --accel </dev/null 2>&1 | tail -12
echo "TEST FERTIG"
E3

cat > "$T/drehung/ausrichten.sh" <<'E5'
F=/etc/udev/rules.d/81-gta4xlve-sensoren.rules
case "$1" in
	0)   m="1, 0, 0; 0, 1, 0; 0, 0, 1" ;;
	90)  m="0, -1, 0; 1, 0, 0; 0, 0, 1" ;;
	180) m="-1, 0, 0; 0, -1, 0; 0, 0, 1" ;;
	270) m="0, 1, 0; -1, 0, 0; 0, 0, 1" ;;
	*) exit 1 ;;
esac
[ -f $F ] || { echo "FEHLER: zuerst einrichten"; exit 1; }
echo 'SUBSYSTEM=="misc", KERNEL=="fastrpc-adsp*", ENV{IIO_SENSOR_PROXY_TYPE}="ssc-accel ssc-light", ENV{ACCEL_MOUNT_MATRIX}="'"$m"'"' > $F
udevadm control --reload
udevadm trigger --action=change /dev/fastrpc-adsp; udevadm settle
udevadm info /dev/fastrpc-adsp | grep ACCEL_MOUNT_MATRIX
echo "AUSRICHTUNG $1 GRAD GESPEICHERT, jetzt Tablet neu starten"
E5

cat > "$T/drehung/entfernen.sh" <<'E4'
systemctl disable hexagonrpcd-adsp-rootpd hexagonrpcd-adsp-sensorspd
rm -rf /etc/systemd/system/hexagonrpcd-adsp-rootpd.service.d /etc/systemd/system/hexagonrpcd-adsp-sensorspd.service.d /etc/systemd/system/iio-sensor-proxy.service.d
rm -f /etc/udev/rules.d/81-gta4xlve-sensoren.rules
rm -rf /usr/share/qcom/sm7125/Samsung/gta4xlve
systemctl daemon-reload; echo "ENTFERNT, jetzt Tablet neu starten"
E4

if [ "$M" = einrichten ]; then
	P="${PERSIST:-$HOME/tab-backup/persist.img}"
	[ -f "$P" ] || { echo "FEHLER: $P nicht gefunden" >&2; ls "$HOME/tab-backup" >&2; exit 1; }
	mkdir "$T/drehung/registry" "$T/p"
	debugfs -R "rdump /sensors $T/p" "$P" >/dev/null 2>&1 || true
	for Q in "$T/p/sensors/registry/registry" "$T/p/sensors/registry"; do
		[ -d "$Q" ] || continue
		find "$Q" -maxdepth 1 -type f -exec cp {} "$T/drehung/registry/" \;
		[ -z "$(ls "$T/drehung/registry")" ] || break
	done
	[ -n "$(ls "$T/drehung/registry")" ] || { echo "Hinweis: keine Kalibrierung gefunden, Inhalt der Sicherung:"; find "$T/p" -maxdepth 3; }
	echo "Kalibrierung aus der Sicherung: $(ls "$T/drehung/registry" | wc -l) Dateien"
fi
scp -qr "$T/drehung" "$Z:/tmp/"
ssh -t "$Z" "sudo sh /tmp/drehung/$M.sh ${3:-}; sudo rm -rf /tmp/drehung"
