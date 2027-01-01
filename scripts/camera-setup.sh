#!/bin/bash
# Macht die Kameras fuer Programme nutzbar (libcamera, PipeWire, Plasma-Kamera). Gilt fuer das gerade laufende System.
#   bash camera-setup.sh user@tablet             einrichten und je Kamera ein Probebild machen
#   bash camera-setup.sh user@tablet test        nur Probebilder
#   bash camera-setup.sh user@tablet entfernen
# Am Tablet muss dein Benutzer angemeldet sein. Ergebnis: kamera-app.txt und app-kamera-*.png
set -uo pipefail
Z="${1:-}"; M="${2:-einrichten}"; [ -n "$Z" ] || { echo "Ziel fehlt, z. B. user@tablet" >&2; exit 1; }
case "$M" in einrichten|test|entfernen) ;; *) echo "einrichten, test oder entfernen angeben" >&2; exit 1 ;; esac
T=$(mktemp -d); trap 'rm -rf "${T:?}"' EXIT
cat > "$T/app-system.sh" <<'I'
export LC_ALL=C DEBIAN_FRONTEND=noninteractive; R=/etc/udev/rules.d/72-gta4xlve-kamera.rules; W=/etc/wireplumber/wireplumber.conf.d/53-gta4xlve-kamera.conf
if [ "$1" = entfernen ]; then rm -f $R $W; udevadm control --reload; echo "ENTFERNT (die Pakete bleiben)"; exit 0; fi
echo "== Pakete"
if command -v apt-get >/dev/null; then apt-get -yq update >/dev/null 2>&1; for p in libcamera-tools libcamera-ipa libspa-0.2-libcamera plasma-camera; do apt-get -yq install --no-install-recommends $p > /tmp/ka.log 2>&1 && echo "$p ok" || { echo "$p FEHLT: $(grep -E '^E:' /tmp/ka.log | head -n1)"; }; done
else for p in libcamera-tools libcamera-ipa pipewire-spa-libcamera plasma-camera; do apk add -q $p > /tmp/ka.log 2>&1 && echo "$p ok" || echo "$p FEHLT: $(head -n1 /tmp/ka.log)"; done; fi
cat > $R <<'U'
# Kameras und die Bildspeicher fuer den angemeldeten Benutzer
SUBSYSTEM=="media", GROUP="video", MODE="0660", TAG+="uaccess"
SUBSYSTEM=="video4linux", GROUP="video", MODE="0660", TAG+="uaccess"
KERNEL=="udmabuf", GROUP="video", MODE="0660", TAG+="uaccess"
SUBSYSTEM=="dma_heap", KERNEL=="system", GROUP="video", MODE="0660", TAG+="uaccess"
U
mkdir -p $(dirname $W); cat > $W <<'U'
# Die Rohdaten-Eingaenge der Kamera-Einheit verstecken, Programme sollen die fertigen libcamera-Kameras nehmen
monitor.v4l2.rules = [
  {
    matches = [ { api.v4l2.cap.driver = "qcom-camss" } ]
    actions = { update-props = { device.disabled = true, node.disabled = true } }
  }
]
U
udevadm control --reload; udevadm trigger --action=change -s media -s video4linux -s misc -s dma_heap; udevadm settle; echo "EINRICHTUNG OK"
I
cat > "$T/app-probe.sh" <<'I'
export LC_ALL=C; D=/tmp/app-kamera; rm -rf $D; mkdir $D; cd $D
echo "Kernel $(uname -r), $(. /etc/os-release; echo "$PRETTY_NAME")"
for f in /dev/media0 /dev/video0 /dev/v4l-subdev0 /dev/udmabuf /dev/dma_heap/system; do [ -r $f ] && [ -w $f ] && echo "Zugriff $f ok" || echo "Zugriff $f FEHLT"; done
[ "$1" = test ] || { systemctl --user restart wireplumber pipewire pipewire-pulse; sleep 4; }
command -v cam >/dev/null || { echo "ERGEBNIS: cam fehlt"; exit 1; }
echo "== Kameras"; timeout 20 cam -l > liste.txt 2>&1; tail -n 25 liste.txt | cut -c1-200
n=$(grep -cE '^[0-9]+: ' liste.txt); i=1
while [ $i -le "$n" ]; do
	echo "== Probebild Kamera $i"; timeout 60 cam -c $i -s width=1280,height=960,pixelformat=BGR888,role=viewfinder --capture=90 --file="k$i-#.ppm" > k$i.log 2>&1; r=$?
	grep -vE '^[0-9]+\.[0-9]+ \(|seq:' k$i.log | tail -n 14 | cut -c1-200; grep -E 'seq:' k$i.log | tail -n 1 | cut -c1-120
	l=$(ls k$i-*.ppm 2>/dev/null | tail -n1); if [ -n "$l" ]; then mv "$l" kamera$i.ppm; echo "ERGEBNIS Kamera $i: Bild da"; else echo "ERGEBNIS Kamera $i: kein Bild (rc $r)"; fi
	rm -f k$i-*.ppm; i=$((i+1)); done
[ "$n" -gt 0 ] || echo "ERGEBNIS: libcamera findet keine Kamera"
echo "== PipeWire"; wpctl status | sed -n '/^Video/,/^Settings/p' | head -n 30
I
scp -q "$T"/app-*.sh "$Z:/tmp/" || exit 1
{ [ "$M" = test ] || ssh -t "$Z" "sudo sh /tmp/app-system.sh $M"; [ "$M" = entfernen ] || ssh "$Z" "sh /tmp/app-probe.sh $M"; } | tee kamera-app.txt; ssh "$Z" "rm -f /tmp/app-system.sh /tmp/app-probe.sh"
[ "$M" != entfernen ] || exit 0
for i in 1 2 3; do rm -f app-kamera-$i.png; scp -q "$Z:/tmp/app-kamera/kamera$i.ppm" "$T/" 2>/dev/null || continue
python3 - "$T/kamera$i.ppm" app-kamera-$i.png <<'K'
import sys,zlib,struct
d=open(sys.argv[1],"rb").read(); t=d[:60].split(None,4); w,h=int(t[1]),int(t[2]); o=len(d)-w*h*3
z=b"".join(b"\0"+d[o+y*w*3:o+(y+1)*w*3] for y in range(h)); c=lambda t,x: struct.pack(">I",len(x))+t+x+struct.pack(">I",zlib.crc32(t+x))
open(sys.argv[2],"wb").write(b"\x89PNG\r\n\x1a\n"+c(b"IHDR",struct.pack(">IIBBBBB",w,h,8,2,0,0,0))+c(b"IDAT",zlib.compress(z,6))+c(b"IEND",b"")); print(sys.argv[2],"%dx%d"%(w,h))
K
done; ssh "$Z" "rm -rf /tmp/app-kamera"; echo "FERTIG, bitte kamera-app.txt und die Bilder schicken"
