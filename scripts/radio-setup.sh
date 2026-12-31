#!/bin/bash
# WLAN und Bluetooth nach dem Start zuverlaessig machen (Galaxy Tab S6 Lite 2022, postmarketOS).
#   bash radio-setup.sh user@tablet einrichten    danach Tablet neu starten
#   bash radio-setup.sh user@tablet test
#   bash radio-setup.sh user@tablet entfernen     danach Tablet neu starten
set -euo pipefail
Z="${1:-}"; M="${2:-}"
[ -n "$Z" ] || { echo "Ziel fehlt, z. B. user@tablet" >&2; exit 1; }
case "$M" in einrichten|test|entfernen) ;; *) echo "einrichten, test oder entfernen angeben" >&2; exit 1;; esac
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cat > "$T/einrichten.sh" <<'E1'
set -u
mkdir -p /usr/local/bin /usr/local/share /etc/systemd/user/plasma-powerdevil.service.d
L=/usr/local/share/funk-abgeschaltet
touch $L
aus() {
	systemctl cat "$1" >/dev/null 2>&1 || { echo "nicht vorhanden: $1"; return; }
	[ "$(systemctl is-enabled "$1" 2>/dev/null)" = masked ] && { echo "schon aus: $1"; return; }
	systemctl mask "$1" >/dev/null 2>&1 && { echo "$1" >> $L; echo "abgeschaltet: $1"; }
}
echo "== Bluetooth: doppelte Adressvergabe abschalten"
# bootmac setzt die Adresse genau in dem Moment, in dem der Treiber fertig wird. Danach ist
# der Adapter weg. Unser Geraetebaum bringt die Adresse schon mit. WLAN-Regel bleibt aktiv.
mkdir -p /etc/udev/rules.d
ln -sf /dev/null /etc/udev/rules.d/90-bootmac-bluetooth.rules
aus bootmac@bluetooth.service
udevadm control --reload
[ "$(readlink /etc/udev/rules.d/90-bootmac-bluetooth.rules)" = /dev/null ] && [ "$(systemctl is-enabled bootmac@bluetooth.service 2>/dev/null)" = masked ] && echo "BOOTMAC FUER BLUETOOTH IST AUS" || echo "FEHLER: bootmac noch aktiv"
f=$(find /proc/device-tree/ -name local-bd-address 2>/dev/null | head -1)
case "$( [ -n "$f" ] && od -An -tx1 "$f" | tr -d ' \n')" in ""|000000000000) echo "WARNUNG: keine Adresse im Geraetebaum";; 220000005aad) echo "Adresse: Standardwert";; *) echo "Adresse: eigene";; esac
echo "== Mobilfunkdienste, die es hier nicht braucht"
aus msm-modem-uim-selection.service
aus 81voltd.service
echo "== WLAN-Waechter"
cat > /usr/local/bin/wlan-fix <<'E2'
#!/bin/sh
# Der Modem-Prozessor liefert die WLAN-Firmware. Verpasst er beim Start die Dienstliste
# des Kernels, bleibt er haengen. Dann hier neu starten, hoechstens viermal.
da() { ls -d /sys/class/net/*/phy80211 >/dev/null 2>&1; }
warte() { i=0; while [ $i -lt "$1" ]; do da && return 0; sleep 1; i=$((i+1)); done; return 1; }
R=""
for r in /sys/class/remoteproc/*; do [ "$(cat "$r/name")" = modem ] && R=$r; done
[ -n "$R" ] || { echo "kein Modem-Prozessor gefunden"; exit 0; }
warte 20 && { echo "WLAN ohne Eingriff da"; exit 0; }
for n in 1 2 3 4; do
	echo "WLAN fehlt, Modem-Prozessor ($(cat "$R/state")) wird neu gestartet, Versuch $n"
	[ "$(cat "$R/state")" = running ] && echo stop > "$R/state"
	sleep 1
	[ "$(cat "$R/state")" = offline ] && echo start > "$R/state"
	warte 20 && { echo "WLAN nach Versuch $n da"; exit 0; }
done
echo "WLAN kommt nicht hoch"; exit 0
E2
chmod 755 /usr/local/bin/wlan-fix
cat > /etc/systemd/system/wlan-fix.service <<'E3'
[Unit]
Description=WLAN nach missgluecktem Start wieder anstossen
After=rmtfs.service tqftpserv.service

[Service]
Type=exec
ExecStart=/usr/local/bin/wlan-fix

[Install]
WantedBy=multi-user.target
E3
printf '[Service]\nEnvironment=POWERDEVIL_NO_DDCUTIL=1\n' > /etc/systemd/user/plasma-powerdevil.service.d/kein-ddc.conf
systemctl daemon-reload; systemctl enable wlan-fix.service 2>/dev/null
echo "EINRICHTUNG FERTIG, jetzt Tablet neu starten"
E1
cat > "$T/test.sh" <<'E4'
m() { sed -E 's/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/XX/g' | cut -c1-170; }
echo "== WLAN-Waechter"; journalctl -b --no-pager -o cat -u wlan-fix | grep -v systemd | tail -8
echo "== Modem und Dienstliste"; journalctl -k -b --no-pager -o short-monotonic | grep -E 'remoteproc0|announce new service|handling packet|ath10k.*htt-ver' | m | head -20
echo "== Bluetooth"; echo "bootmac-Aufrufe seit dem Start: $(journalctl -b --no-pager -o cat | grep -c 'Configuring MAC address for Bluetooth')"
timeout 10 bluetoothctl show </dev/null 2>&1 | grep -E 'ontroller|Powered' | m
if timeout 10 bluetoothctl show </dev/null 2>&1 | grep -q '^Controller'; then echo "BLUETOOTH OK"; else echo "BLUETOOTH FEHLT"; journalctl -k -b --no-pager | grep -i hci0 | m | tail -12; fi
echo "== Stift: Uebertragungsfehler und Standby"
journalctl -k -b --no-pager -o short-monotonic | grep -E 'a84000|gpi a00000|wacom.*fail|PM: suspend' > /tmp/stift.log
grep -c 'GPI transfer failed' /tmp/stift.log
m < /tmp/stift.log | head -15; echo ...; m < /tmp/stift.log | tail -4; rm -f /tmp/stift.log
echo "== Startdauer"; systemd-analyze 2>/dev/null | head -1
echo "TEST FERTIG"
E4
cat > "$T/entfernen.sh" <<'E5'
systemctl disable wlan-fix.service 2>/dev/null
L=/usr/local/share/funk-abgeschaltet
[ -f $L ] && while read -r u; do systemctl unmask "$u"; done < $L
rm -f $L /etc/udev/rules.d/90-bootmac-bluetooth.rules /etc/systemd/system/wlan-fix.service /usr/local/bin/wlan-fix /etc/systemd/user/plasma-powerdevil.service.d/kein-ddc.conf
systemctl daemon-reload; echo "ENTFERNT, jetzt Tablet neu starten"
E5
scp -q "$T/$M.sh" "$Z:/tmp/funk-teil.sh"
ssh -t "$Z" "sudo sh /tmp/funk-teil.sh"
