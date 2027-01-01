#!/bin/bash
# Sperrbildschirm am Tablet: Passwortfeld bleibt nach dem Antippen stehen (Plasma-Fehler 507516).
#   bash lockscreen-touch-fix.sh user@tablet             einrichten, gilt fuer das gerade laufende System
#   bash lockscreen-touch-fix.sh user@tablet entfernen   wieder das Original
set -euo pipefail
Z="${1:-}"; M="${2:-einrichten}"; [ -n "$Z" ] || { echo "Ziel fehlt, z. B. user@tablet" >&2; exit 1; }
case "$M" in einrichten|entfernen) ;; *) echo "einrichten oder entfernen angeben" >&2; exit 1 ;; esac
T=$(mktemp -d); trap 'rm -rf "${T:?}"' EXIT; sed '1,/^__DATEN__$/d' "$0" > "$T/sperr.py"
[ "$(tail -n1 "$T/sperr.py")" = "# ENDE" ] || { echo "Skript unvollstaendig, bitte neu herunterladen" >&2; exit 1; }
cat > "$T/innen.sh" <<'I'
set -eu
F="${F:-/usr/share/plasma/shells/org.kde.plasma.desktop/contents/lockscreen/LockScreenUi.qml}"; D="${D:-/usr/local/lib/spieltab}"; H="${H:-/etc/apt/apt.conf.d/90spieltab-sperrbildschirm}"
[ -f "$F" ] || { echo "FEHLER: $F fehlt"; exit 1; }
if [ "$1" = entfernen ]; then rm -f "$H" "$D/sperr.py"; [ ! -f "$D/LockScreenUi.orig" ] || { cat "$D/LockScreenUi.orig" > "$F"; rm "$D/LockScreenUi.orig"; }; echo "ENTFERNT"; exit 0; fi
command -v python3 >/dev/null || { echo "FEHLER: python3 fehlt"; exit 1; }
mkdir -p "$D"; cp /tmp/sperr.py "$D/sperr.py"; chmod 644 "$D/sperr.py"
python3 "$D/sperr.py" "$F" "$D/LockScreenUi.orig"
# Nach Plasma-Updates von selbst wiederholen
[ ! -d "$(dirname "$H")" ] || echo "DPkg::Post-Invoke { \"[ ! -f $D/sperr.py ] || python3 $D/sperr.py $F $D/LockScreenUi.orig || true\"; };" > "$H"
echo "SPERRBILDSCHIRM OK, Sperre testen. Neu anmelden ist nicht noetig"
I
scp -q "$T/sperr.py" "$T/innen.sh" "$Z:/tmp/"; ssh -t "$Z" "sudo sh /tmp/innen.sh $M; rm -f /tmp/innen.sh /tmp/sperr.py"
exit 0
__DATEN__
import re,sys
p=sys.argv[1]; s=open(p,encoding="utf-8").read(); a=s
# Loslassen des Fingers ist kein Verlassen des Bildschirms
s=re.sub(r'(\n[ \t]*)onExited: \{\s*uiVisible = false;\s*\}', r'\1// spieltab: onExited entfernt (Finger)', s)
# Die erste Bewegung darf ein schon sichtbares Feld nicht ausblenden
s=re.sub(r'uiVisible = seenPositionChange;', 'uiVisible = uiVisible || seenPositionChange;', s)
# Beim Tippen sichtbar lassen, auch ohne Mauszeiger
s=re.sub(r'(property bool blockUI: )containsMouse && (\(mainStack)', r'\1\2', s)
# In der Schonfrist nach dem automatischen Sperren laeuft die Passwortpruefung nicht an: nachholen, solange das Feld sichtbar ist
if "spieltab-pruefung" not in s and "id: graceLockTimer" in s and s.count("authenticator.startAuthenticating()")==2:
    s=re.sub(r'(\n[ \t]*)Timer \{\s*id: graceLockTimer\b', lambda m: m.group(1)+"Timer { // spieltab-pruefung"+m.group(1)+"    interval: 1000; repeat: true"+m.group(1)+"    running: lockScreenRoot.uiVisible && !graceLockTimer.running"+m.group(1)+"    onTriggered: authenticator.startAuthenticating()"+m.group(1)+"}"+m.group(0), s, count=1)
if s==a: print("nichts zu aendern, schon korrigiert oder neue Plasma-Fassung"); sys.exit(0)
if s.count("{")!=s.count("}") + (a.count("{")-a.count("}")): sys.exit("unerwarteter Aufbau")
import os
if "spieltab" not in a: open(sys.argv[2],"w",encoding="utf-8").write(a)
open(p,"w",encoding="utf-8").write(s); print("korrigiert")
# ENDE
