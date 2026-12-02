#!/usr/bin/env bash
set -uo pipefail
ORT=$(cd "$(dirname "$0")/.." && pwd)
REGISTER="$HOME/.openclaw/seneca/register.sqlite"
SPERRE="$HOME/.openclaw/seneca/startsperre"
ART=${ART:-plugin}
WARTEN_MIN=${WARTEN_MIN:-30}
VERSUCHE=${VERSUCHE:-3}

exec 9>"$HOME/.openclaw/seneca/ausliefern.lock"
flock -n 9 || { echo "Abbruch: ein anderes Ausliefern läuft gerade. Nicht gleichzeitig neu laden."; exit 3; }

STAND=${1:-origin/zusammen}
ALT=$(git -C "$ORT" rev-parse HEAD)
{ git -C "$ORT" fetch -q origin && git -C "$ORT" rev-parse -q --verify "$STAND^{commit}" >/dev/null; } || { echo "Abbruch: Stand $STAND ließ sich nicht holen."; exit 4; }

aktiv() { sqlite3 -readonly "$REGISTER" "SELECT count(*) FROM lauf WHERE zustand IN ('startet','laeuft','haengt')"; }
sperren() { echo $(( ($(date +%s) + WARTEN_MIN * 60 + 700) * 1000 )) > "$SPERRE"; }
trap 'rm -f "$SPERRE"' EXIT INT TERM
neu() {
  if [ "$ART" = gateway ] || ! timeout -k 30 180 openclaw plugins reload seneca --wait --json; then
    local pid i
    pid=$(systemctl --user show openclaw-gateway -p MainPID --value)
    timeout -k 30 60 openclaw gateway restart --safe --json >/dev/null || return 1
    for i in $(seq 1 100); do [ "$(systemctl --user show openclaw-gateway -p MainPID --value)" != "$pid" ] && break; sleep 5; done
    for i in $(seq 1 24); do openclaw gateway health >/dev/null 2>&1 && return 0; sleep 5; done
    return 1
  fi
}
ruhig() {
  local bis=$(( $(date +%s) + WARTEN_MIN * 60 )) n
  sperren
  while n=$(aktiv) && [ "$n" -gt 0 ]; do
    [ "$(date +%s)" -lt "$bis" ] || { echo "Noch $n Mitarbeiter-Lauf/Läufe aktiv nach $WARTEN_MIN min."; return 1; }
    sleep 20
  done
}

for v in $(seq 1 "$VERSUCHE"); do
  ruhig || { echo "Nicht neu geladen: Mitarbeiter arbeiten noch. Später erneut starten."; exit 2; }
  git -C "$ORT" checkout -q --detach "$STAND" || { echo "Abbruch: Stand $STAND ließ sich nicht auschecken."; exit 4; }
  (cd "$ORT/plugin" && npm ls --omit=dev >/dev/null 2>&1 || npm ci --silent >/dev/null 2>&1) || { git -C "$ORT" checkout -q --detach "$ALT"; echo "Abbruch: Abhängigkeiten des Plugins ließen sich nicht installieren."; exit 4; }
  if neu; then
    echo "Ausgeliefert: $(git -C "$ORT" log --oneline -1)"
    exit 0
  fi
  git -C "$ORT" checkout -q --detach "$ALT"
  echo "Versuch $v: Neuladen kam nicht durch (ein Lauf hielt das Plugin). Alter Stand läuft weiter, Dateien zurück auf ${ALT:0:7}."
done
echo "Nicht neu geladen nach $VERSUCHE Versuchen."
exit 1
