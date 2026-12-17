#!/bin/bash
# Installa o aggiorna Septem dall'ultima versione su GitHub.
# Niente password di amministratore: tutto finisce nella tua cartella utente.
#   curl -fsSL https://raw.githubusercontent.com/zetasax/septem/main/install.sh | bash
#
# Septem = Core (notch, musica, statistiche, schermata di blocco) + i moduli che scegli:
#   orario · compiti · focus · managebac · archivio · workspaces · workspacespro · claude · mcp · github
#   preset: studente (orario compiti focus managebac archivio workspaces), developer (claude mcp github workspacespro)
# La prima volta si apre l'installer di Septem: scegli Studente, Developer o Personalizza e i tuoi due colori.
# Dal Terminale, senza finestra:
#   curl -fsSL https://raw.githubusercontent.com/zetasax/septem/main/install.sh | SEPTEM_PACKS="developer" bash
# Agli aggiornamenti la scelta resta (la cambi in Septem › Impostazioni › Personalizza).
# Per riaprire l'installer anche se Septem c'è già: SEPTEM_SETUP=1
set -euo pipefail

REPO="zetasax/septem"
SUPPORT="${HOME}/Library/Application Support/Septem"
DIR="${SUPPORT}/src"
CHOICE="${SUPPORT}/packs"
TMP="$(mktemp -d)"

if ! xcode-select -p >/dev/null 2>&1; then
  echo "❌ Mancano gli strumenti di sviluppo Apple. Scrivi: xcode-select --install  e poi riprova."
  exit 1
fi
mkdir -p "${SUPPORT}"

# Una sola installazione alla volta: due insieme si cancellerebbero i file a vicenda.
LOCK="${SUPPORT}/install.lock"
if ! mkdir "${LOCK}" 2>/dev/null; then
  # È davvero in corso solo se quel processo esiste ancora, è un'installazione (bash)
  # e il blocco ha meno di 20 minuti: altrimenti è rimasto da una volta interrotta.
  OLD_PID="$(cat "${LOCK}/pid" 2>/dev/null || true)"
  FRESH="$(find "${LOCK}" -maxdepth 0 -mmin -20 2>/dev/null || true)"
  if [ -n "${OLD_PID}" ] && [ -n "${FRESH}" ] && ps -p "${OLD_PID}" -o command= 2>/dev/null | grep -q "bash"; then
    echo "❌ C'è già un'installazione di Septem in corso: aspetta che finisca (circa un minuto)."
    echo "   Se sei sicuro di no, scrivi:  rm -rf ~/Library/Application\\ Support/Septem/install.lock  e riprova."
    rm -rf "${TMP}"
    exit 1
  fi
  rm -rf "${LOCK}"
  mkdir "${LOCK}"
fi
echo $$ > "${LOCK}/pid"
trap 'rm -rf "${TMP}" "${LOCK}"' EXIT

# ---- Scarico ----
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
curl -fsSL "${URL}" | tar -xz -C "${TMP}" --exclude "*/docs"
# Da dove arriva questa versione: Septem lo usa per aggiungere o togliere moduli dalla stessa versione.
if [ -n "${SEPTEM_REF:-}" ]; then echo "${SEPTEM_REF}" > "${SUPPORT}/ref"; else rm -f "${SUPPORT}/ref"; fi
SRC="$(find "${TMP}" -mindepth 1 -maxdepth 1 -type d | head -1)"

# ---- Serve l'installer? (prima installazione, o SEPTEM_SETUP=1) ----
NEED_SETUP=0
if [ -n "${SEPTEM_PACKS:-}" ]; then
  echo "${SEPTEM_PACKS}" | tr ',[:upper:]' ' [:lower:]' > "${CHOICE}"
elif [ "${SEPTEM_SETUP:-}" = "1" ]; then
  NEED_SETUP=1
elif [ ! -f "${CHOICE}" ]; then
  if [ -d "${HOME}/Applications/Septem.app" ]; then
    # Avevi già Septem da prima dei moduli: tengo tutto com'era.
    echo "tutto" > "${CHOICE}"
  else
    NEED_SETUP=1
  fi
fi

if [ "${NEED_SETUP}" = "1" ] && [ -f "${SRC}/Installer/SeptemInstaller.swift" ]; then
  echo "✨ Preparo l'installer (qualche secondo)…"
  SDK="$(xcrun --sdk macosx --show-sdk-path)"
  ARCH="$(uname -m)"
  if xcrun swiftc -Onone -parse-as-library -swift-version 5 -target "${ARCH}-apple-macos14.0" -sdk "${SDK}" \
       "${SRC}/Installer/SeptemInstaller.swift" -o "${TMP}/SeptemInstaller" >"${TMP}/installer.log" 2>&1; then
    echo "👉 Scegli i moduli e i colori nella finestra di Septem."
    set +e
    "${TMP}/SeptemInstaller" "${SRC}" "${DIR}"
    CODE=$?
    set -e
    if [ "${CODE}" -eq 0 ]; then echo "✅ Fatto. Septem è in ${HOME}/Applications/Septem.app"; exit 0; fi
    if [ "${CODE}" -eq 2 ]; then echo "Installazione annullata."; exit 0; fi
    echo "❌ L'installer si è chiuso con un errore (${CODE}). Riprova, oppure scegli dal Terminale: SEPTEM_PACKS=\"studente\""
    exit 1
  fi
  # Piano B: niente installer grafico, scelta veloce con una finestrella di macOS.
  echo "   (installer grafico non disponibile: scelta veloce)"
  grep -m3 "error:" "${TMP}/installer.log" || true
  # Lo script AppleScript va in un file: la bash 3.2 del Mac non regge gli apostrofi dentro una sostituzione di comando.
  cat > "${TMP}/choose.applescript" <<'OSA'
set opts to {"Studente IB  —  orario, compiti, ManageBac, archivio, Workspaces", "Developer  —  Claude nel notch, Septem MCP, Workspaces Pro"}
set picked to choose from list opts with title "Septem" with prompt "Septem Core (notch, musica, statistiche) c'è sempre.

Cosa vuoi aggiungere? (⌘-clic per sceglierne più di uno, nessuno = solo Core)" default items {item 1 of opts} OK button name "Installa" cancel button name "Annulla" with multiple selections allowed and empty selection allowed
if picked is false then return "CANCEL"
set AppleScript's text item delimiters to "|"
return picked as text
OSA
  ANSWER="$(osascript "${TMP}/choose.applescript" 2>/dev/null || echo "ERROR")"
  if [ "${ANSWER}" = "CANCEL" ]; then echo "Installazione annullata."; exit 0; fi
  if [ "${ANSWER}" = "ERROR" ]; then
    echo "tutto" > "${CHOICE}"
  else
    P=""
    case "${ANSWER}" in *Studente*) P="${P} studente" ;; esac
    case "${ANSWER}" in *Developer*) P="${P} developer" ;; esac
    echo "${P}" > "${CHOICE}"
  fi
elif [ "${NEED_SETUP}" = "1" ]; then
  echo "tutto" > "${CHOICE}"
fi

# ---- Aggiornamento / installazione senza finestra ----
WANT=" $(tr ',[:upper:]' ' [:lower:]' < "${CHOICE}") "
WANT="${WANT// studente / orario compiti focus managebac archivio workspaces }"
WANT="${WANT// developer / claude mcp github workspaces workspacespro }"
echo "📦 Moduli:${WANT}"
# I moduli non scelti non finiscono sul Mac (con "tutto" restano tutti).
if [[ "${WANT}" != *" tutto "* && "${WANT}" != *" all "* ]]; then
  [[ "${WANT}" == *" workspacespro "* ]] && WANT="${WANT} workspaces "
  [[ "${WANT}" == *" mcp "* ]] && WANT="${WANT} claude "
  for p in "${SRC}"/Packs/*/; do
    [ -d "${p}" ] || continue
    low="$(basename "${p}" | tr '[:upper:]' '[:lower:]')"
    if [[ "${WANT}" != *" ${low} "* ]]; then rm -rf "${p}"; fi
  done
fi

# Un orario personale messo a mano (timetable.json) resta anche dopo l'aggiornamento.
if [ -f "${DIR}/timetable.json" ]; then cp "${DIR}/timetable.json" "${SRC}/"; fi

rm -rf "${DIR}"
mv "${SRC}" "${DIR}"
cd "${DIR}"
bash build.sh
