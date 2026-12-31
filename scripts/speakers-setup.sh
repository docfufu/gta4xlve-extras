#!/bin/bash
# Richtet die Lautsprecher des Galaxy Tab S6 Lite 2022 unter Nura/postmarketOS ein.
#   bash speakers-setup.sh user@tablet
# Rueckgaengig: auf dem Tablet  sudo sh /usr/local/share/ton-entfernen.sh
set -euo pipefail
[ -n "${1:-}" ] || { echo "Ziel fehlt, z. B. user@tablet" >&2; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cat > "$T/ton-tablet.sh" <<'EOT'
set -eu
U=/usr/share/alsa/ucm2
grep -q "Galaxy Tab S6 Lite" /proc/asound/cards || { echo "FEHLER: Soundkarte fehlt"; exit 1; }
mkdir -p $U/Samsung/gta4xlve $U/conf.d/sm8250 /usr/local/bin /usr/local/share
cat > "$U/conf.d/sm8250/Galaxy Tab S6 Lite.conf" <<'E1'
Syntax 3

SectionUseCase."HiFi" {
	File "/Samsung/gta4xlve/HiFi.conf"
	Comment "HiFi"
}
E1
cat > $U/Samsung/gta4xlve/HiFi.conf <<'E2'
SectionVerb {
	Value {
		TQ "HiFi"
	}

	EnableSequence [
		cset "name='QUIN_MI2S_RX Audio Mixer MultiMedia1' 1"
	]

	DisableSequence [
		cset "name='QUIN_MI2S_RX Audio Mixer MultiMedia1' 0"
	]
}

SectionDevice."Speaker" {
	Comment "Lautsprecher"

	# Vorsichtige Pegel: Samsungs Lautsprecherschutz im DSP laeuft hier nicht.
	# Amp Gain: 0 = 8,5 dBV ... 28 = 22,5 dBV, Digital: 110 = 0 dB
	EnableSequence [
		cset "name='Left ASI1 Sel' Left"
		cset "name='Right ASI1 Sel' Right"
		cset "name='Left Amp Gain Volume' 8"
		cset "name='Right Amp Gain Volume' 8"
		cset "name='Left Digital Volume Control' 110"
		cset "name='Right Digital Volume Control' 110"
	]

	Value {
		PlaybackPriority 100
		PlaybackPCM "hw:${CardId},0"
		PlaybackChannels 2
	}
}
E2
cat > /usr/local/bin/ton-fix <<'E3'
#!/bin/sh
# Verstaerker nach dem Start einmal ab- und anmelden, sonst bleiben sie stumm.
D=/sys/bus/i2c/drivers/tas2562
i=0
until grep -q "Galaxy Tab S6 Lite" /proc/asound/cards; do
	i=$((i+1)); [ $i -gt 60 ] && exit 1; sleep 1
done
sleep 5
for a in 0-004c 0-004d; do [ -e $D/$a ] && echo $a > $D/unbind; done
sleep 2
for a in 0-004c 0-004d; do [ -e $D/$a ] || echo $a > $D/bind; done
exit 0
E3
chmod 755 /usr/local/bin/ton-fix
mkdir -p /etc/systemd/system
cat > /etc/systemd/system/ton-fix.service <<'E4'
[Unit]
Description=Lautsprecher-Verstaerker (TAS2562) neu anmelden

[Service]
Type=oneshot
ExecStart=/usr/local/bin/ton-fix

[Install]
WantedBy=multi-user.target
E4
cat > /usr/local/share/ton-entfernen.sh <<'E5'
systemctl disable ton-fix.service
rm -rf /usr/share/alsa/ucm2/Samsung/gta4xlve "/usr/share/alsa/ucm2/conf.d/sm8250/Galaxy Tab S6 Lite.conf"
rm -f /etc/systemd/system/ton-fix.service /usr/local/bin/ton-fix
E5
systemctl daemon-reload; systemctl enable ton-fix.service 2>/dev/null
apk add -q alsa-utils </dev/null >/dev/null 2>&1 || apk add --no-interactive alsa-utils
echo "== Regler"
amixer -c 0 controls | grep -E "QUIN_MI2S_RX Audio Mixer MultiMedia1'|ASI1 Sel|Amp Gain|Digital Volume Control"
echo "== Profil"
alsaucm -c hw:0 set _verb HiFi list _devices/HiFi 2>&1 | head -8
echo "EINRICHTUNG FERTIG"
EOT
cat > "$T/ton-benutzer.sh" <<'EOT'
systemctl --user restart wireplumber pipewire pipewire-pulse; sleep 4
wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.3
wpctl status | sed -n '/Audio/,/Video/p'
EOT
scp "$T/ton-tablet.sh" "$T/ton-benutzer.sh" "$1:/tmp/"
ssh -t "$1" "sudo sh /tmp/ton-tablet.sh"
ssh "$1" "sh /tmp/ton-benutzer.sh"
