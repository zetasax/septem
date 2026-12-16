#!/bin/bash
# Installa o aggiorna Septem dall'ultima versione su GitHub.
# Niente password di amministratore: tutto finisce nella tua cartella utente.
#   curl -fsSL https://raw.githubusercontent.com/zetasax/septem/main/install.sh | bash
#
# Septem = Core (notch, musica, widget, statistiche, schermata di blocco) + i pacchetti che scegli:
#   studente   → orario e lezioni, compiti, scadenze ManageBac, archivio della scuola (IB), Workspaces
#   developer  → Claude nel notch, Septem MCP, Workspaces
# Al primo avvio una finestrella ti chiede quali vuoi. Puoi anche sceglierli dal Terminale:
#   curl -fsSL https://raw.githubusercontent.com/zetasax/septem/main/install.sh | SEPTEM_PACKS="developer" bash
# Agli aggiornamenti la scelta resta (la cambi in Septem › Impostazioni › Pacchetti).
set -euo pipefail

REPO="zetasax/septem"
SUPPORT="${HOME}/Library/Application Support/Septem"
DIR="${SUPPORT}/src"
CHOICE="${SUPPORT}/packs"
ALL="studente developer"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

if ! xcode-select -p >/dev/null 2>&1; then
  echo "❌ Mancano gli strumenti di sviluppo Apple. Scrivi: xcode-select --install  e poi riprova."
  exit 1
fi

mkdir -p "${SUPPORT}"

# ---- Quali pacchetti? ----
ask_packs() {
  osascript <<'OSA' 2>/dev/null || echo "ERROR"
set opts to {"Studente IB  —  orario, compiti, ManageBac, archivio, Workspaces", "Developer  —  Claude nel notch, Workspaces, Septem MCP"}
set picked to choose from list opts with title "Septem" with prompt "Septem Core (notch, musica, widget, statistiche) c'è sempre.

Quali pacchetti vuoi aggiungere? (⌘-clic per sceglierne più di uno, nessuno = solo Core)" default items opts OK button name "Installa" cancel button name "Annulla" with multiple selections allowed and empty selection allowed
if picked is false then return "CANCEL"
set AppleScript's text item delimiters to "|"
return picked as text
OSA
}

if [ -n "${SEPTEM_PACKS:-}" ]; then
  PACKS="$(echo "${SEPTEM_PACKS}" | tr ',[:upper:]' ' [:lower:]')"
elif [ -f "${CHOICE}" ]; then
  PACKS="$(cat "${CHOICE}")"
elif [ -d "${HOME}/Applications/Septem.app" ]; then
  # Avevi già Septem da prima dei pacchetti: tengo tutto com'era.
  PACKS="${ALL}"
else
  ANSWER="$(ask_packs)"
  if [ "${ANSWER}" = "CANCEL" ]; then echo "Installazione annullata."; exit 0; fi
  if [ "${ANSWER}" = "ERROR" ]; then
    PACKS="${ALL}"
  else
    PACKS=""
    case "${ANSWER}" in *Studente*) PACKS="${PACKS} studente" ;; esac
    case "${ANSWER}" in *Developer*) PACKS="${PACKS} developer" ;; esac
  fi
fi
PACKS="$(echo ${PACKS})"   # spazi puliti
echo "${PACKS}" > "${CHOICE}"
if [ -z "${PACKS}" ]; then echo "📦 Pacchetti: solo Core"; else echo "📦 Pacchetti: Core + ${PACKS}"; fi

# ---- Scarico solo quello che serve ----
echo "⬇️  Scarico Septem…"
TAG="$(curl -fsSL "https://api.github.com/repos/${REPO}/releases/latest" 2>/dev/null | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -1 || true)"
if [ -n "${SEPTEM_REF:-}" ]; then
  # Per provare una versione non ancora uscita: SEPTEM_REF=nome-del-ramo
  URL="https://github.com/${REPO}/archive/refs/heads/${SEPTEM_REF}.tar.gz"
  echo "   ramo ${SEPTEM_REF}"
elif [ -n "${TAG}" ]; then
  URL="https://github.com/${REPO}/archive/refs/tags/${TAG}.tar.gz"
  echo "   versione ${TAG}"
else
  URL="https://github.com/${REPO}/archive/refs/heads/main.tar.gz"
fi

# Le immagini del README e i pacchetti non scelti non vengono estratti.
EXCLUDE=(--exclude "*/docs")
for p in Studente Developer; do
  low="$(echo "${p}" | tr '[:upper:]' '[:lower:]')"
  if [[ " ${PACKS} " != *" ${low} "* ]]; then EXCLUDE+=(--exclude "*/Packs/${p}"); fi
done
curl -fsSL "${URL}" | tar -xz -C "${TMP}" "${EXCLUDE[@]}"
SRC="$(find "${TMP}" -mindepth 1 -maxdepth 1 -type d | head -1)"
# Sicurezza: se tar avesse estratto comunque un pacchetto non scelto, lo tolgo.
for p in "${SRC}"/Packs/*/; do
  [ -d "${p}" ] || continue
  low="$(basename "${p}" | tr '[:upper:]' '[:lower:]')"
  if [[ " ${PACKS} " != *" ${low} "* ]]; then rm -rf "${p}"; fi
done

# Un orario personale messo a mano (timetable.json) resta anche dopo l'aggiornamento.
if [ -f "${DIR}/timetable.json" ]; then cp "${DIR}/timetable.json" "${SRC}/"; fi

rm -rf "${DIR}"
mv "${SRC}" "${DIR}"
cd "${DIR}"
bash build.sh
