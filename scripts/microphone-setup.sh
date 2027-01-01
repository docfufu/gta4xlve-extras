#!/bin/bash
# Richtet das eingebaute Mikrofon des Galaxy Tab S6 Lite 2022 dauerhaft ein, gilt fuer das gerade laufende System.
#   bash microphone-setup.sh user@tablet             einrichten und 6 Sekunden Probe aufnehmen
#   bash microphone-setup.sh user@tablet test        nur Probe aufnehmen
#   bash microphone-setup.sh user@tablet entfernen   wieder ohne Mikrofon
set -euo pipefail
Z="${1:-}"; M="${2:-einrichten}"; [ -n "$Z" ] || { echo "Ziel fehlt, z. B. user@tablet" >&2; exit 1; }
case "$M" in einrichten|test|entfernen) ;; *) echo "einrichten, test oder entfernen angeben" >&2; exit 1 ;; esac
T=$(mktemp -d); trap 'rm -rf "${T:?}"' EXIT
cat > "$T/mikro-system.sh" <<'I'
set -eu; export LC_ALL=C
F="${F:-/usr/share/alsa/ucm2/Samsung/gta4xlve/HiFi.conf}"; W="${W:-/etc/wireplumber/wireplumber.conf.d/52-spieltab-mikro.conf}"
[ -f "$F" ] || { echo "FEHLER: $F fehlt"; exit 1; }
sed '/^[[:space:]]*# mikro-anfang$/,/^[[:space:]]*# mikro-ende$/d' "$F" > "$F.neu"
if [ "$1" = entfernen ]; then cat "$F.neu" > "$F"; rm -f "$F.neu" "$W"; echo "ENTFERNT"; exit 0; fi
# Der Aufnahmeweg muss schon beim Pruefen durch PipeWire stehen, sonst verwirft es das ganze Profil samt Lautsprecher
awk -v q="'" 'function w(n,v){printf "\t\tcset \"name=%s%s%s %s\"\n",q,n,q,v}
{print}
/^SectionVerb/{v=1} /^}/{v=0}
v && /EnableSequence \[/ {print "\t\t# mikro-anfang"; w("TX DEC0 MUX","SWR_MIC"); w("TX SMIC MUX0","ADC0"); w("TX_AIF1_CAP Mixer DEC0",1); w("TX0 MODE","ADC_NORMAL"); w("ADC1_MIXER Switch",1); w("MultiMedia2 Mixer TX_CODEC_DMA_TX_3",1); print "\t\t# mikro-ende"}
v && /DisableSequence \[/ {print "\t\t# mikro-anfang"; w("MultiMedia2 Mixer TX_CODEC_DMA_TX_3",0); w("ADC1_MIXER Switch",0); w("TX_AIF1_CAP Mixer DEC0",0); print "\t\t# mikro-ende"}' "$F.neu" > "$F.neu2"
mv "$F.neu2" "$F.neu"
cat >> "$F.neu" <<'U'
# mikro-anfang
SectionDevice."Mic" {
	Comment "Mikrofon"

	EnableSequence [
		cset "name='ADC1 Switch' 1"
		cset "name='ADC1 Volume' 18"
		cset "name='TX_DEC0 Volume' 100"
	]

	DisableSequence [
		cset "name='ADC1 Switch' 0"
	]

	Value {
		CapturePriority 100
		CapturePCM "hw:${CardId},1"
		CaptureChannels 1
	}
}
# mikro-ende
U
cp "$F" "$F.alt"; cat "$F.neu" > "$F"; rm "$F.neu"
if ! alsaucm -c hw:0 list _devices/HiFi 2>&1 | grep -q Mic; then echo "FEHLER: Profil wird nicht angenommen, Original bleibt"; alsaucm -c hw:0 list _devices/HiFi 2>&1 | head -5; cat "$F.alt" > "$F"; rm "$F.alt"; exit 1; fi
rm "$F.alt"; mkdir -p "$(dirname "$W")"
cat > "$W" <<'U'
# Der Audio-DSP liefert nur mit 16 Bit sauber
monitor.alsa.rules = [
  {
    matches = [ { node.name = "~alsa_input.platform-.*" } ]
    actions = { update-props = { audio.format = "S16LE" } }
  }
]
U
echo "PROFIL OK"
I
cat > "$T/mikro-probe.sh" <<'I'
export LC_ALL=C; W=/tmp/mikro-probe.wav; rm -f $W
[ "$1" = test ] || { systemctl --user restart wireplumber pipewire pipewire-pulse; sleep 5; }
echo "== Ton in Plasma"; wpctl status | sed -n '/^Audio/,/^Video/p' | grep -A4 -E 'Sinks|Sources'
if ! pw-cli ls Node 2>/dev/null | grep -q 'node.name = "alsa_output.platform'; then echo "LAUTSPRECHER FEHLT"; journalctl --user -u wireplumber -u pipewire -n 200 --no-pager -o cat | grep -iE 'alsa|ucm|acp|spa' | tail -n 10 | cut -c1-200; exit 3; fi
echo "Lautsprecher ok"
[ "$1" != entfernen ] || exit 0
S=$(wpctl inspect @DEFAULT_AUDIO_SOURCE@ 2>/dev/null | sed -n 's/.*node.name = "\(.*\)"/\1/p'); echo "Aufnahmequelle: ${S:-keine}"
case "$S" in alsa_input.platform-*) ;; *) echo "ERGEBNIS: eingebautes Mikrofon ist nicht die Aufnahmequelle"; exit 1 ;; esac
echo; echo ">>>>>>  SPRICH JETZT, 6 Sekunden  <<<<<<"
timeout -s INT 6 pw-record --target "$S" --rate 48000 --channels 1 --format s16 $W
python3 - $W <<'K'
import sys,wave,array,math
try: w=wave.open(sys.argv[1]); a=array.array('h',w.readframes(w.getnframes()))
except Exception as e: sys.exit("ERGEBNIS: keine Aufnahme (%s)"%e)
if len(a)<48000: sys.exit("ERGEBNIS: Aufnahme zu kurz")
m=sum(a)/len(a); n=24000; l=[round(20*math.log10(max(1,math.sqrt(sum((x-m)**2 for x in a[i:i+n])/n))/32768)) for i in range(0,len(a)-n+1,n)]
p=max(abs(x-m) for x in a); print("Pegel je halbe Sekunde:",*l,"dB   Spitze: %d von 32768"%p)
print("ERGEBNIS:","nur Stille" if p<8 else "MIKROFON OK" if max(l)-min(l)>=6 else "Signal da, aber kaum Unterschied zwischen Sprache und Ruhe")
K
I
scp -q "$T"/mikro-*.sh "$Z:/tmp/"
[ "$M" = test ] || ssh -t "$Z" "sudo sh /tmp/mikro-system.sh $M"
ssh "$Z" "sh /tmp/mikro-probe.sh $M; rm -f /tmp/mikro-system.sh /tmp/mikro-probe.sh" | tee mikro-einrichten.txt
if [ "$M" = einrichten ] && grep -q 'LAUTSPRECHER FEHLT' mikro-einrichten.txt; then
	echo; echo "== Profil passt noch nicht, stelle den bisherigen Ton wieder her"
	scp -q "$T"/mikro-*.sh "$Z:/tmp/"; ssh -t "$Z" "sudo sh /tmp/mikro-system.sh entfernen"
	ssh "$Z" "sh /tmp/mikro-probe.sh entfernen; rm -f /tmp/mikro-system.sh /tmp/mikro-probe.sh"; echo "Bitte die ganze Ausgabe schicken"; exit 1
fi
if [ "$M" != entfernen ] && scp -q "$Z:/tmp/mikro-probe.wav" ./mikro-aufnahme.wav 2>/dev/null; then ssh "$Z" "rm -f /tmp/mikro-probe.wav"; echo "Anhoeren: mpv mikro-aufnahme.wav"; fi
