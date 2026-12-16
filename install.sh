#!/bin/bash
# Installa o aggiorna Septem dall'ultima versione su GitHub.
# Niente password di amministratore: tutto finisce nella tua cartella utente.
#   curl -fsSL https://raw.githubusercontent.com/zetasax/septem/main/install.sh | bash
set -euo pipefail

REPO="zetasax/septem"
DIR="${HOME}/Library/Application Support/Septem/src"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

if ! xcode-select -p >/dev/null 2>&1; then
  echo "❌ Mancano gli strumenti di sviluppo Apple. Scrivi: xcode-select --install  e poi riprova."
  exit 1
fi

echo "⬇️  Scarico Septem…"
TAG="$(curl -fsSL "https://api.github.com/repos/${REPO}/releases/latest" 2>/dev/null | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -1 || true)"
if [ -n "${TAG}" ]; then
  URL="https://github.com/${REPO}/archive/refs/tags/${TAG}.tar.gz"
  echo "   versione ${TAG}"
else
  URL="https://github.com/${REPO}/archive/refs/heads/main.tar.gz"
fi
curl -fsSL "${URL}" | tar -xz -C "${TMP}"
SRC="$(find "${TMP}" -mindepth 1 -maxdepth 1 -type d | head -1)"

# Un orario personale messo a mano (timetable.json) resta anche dopo l'aggiornamento.
if [ -f "${DIR}/timetable.json" ]; then cp "${DIR}/timetable.json" "${SRC}/"; fi

mkdir -p "$(dirname "${DIR}")"
rm -rf "${DIR}"
mv "${SRC}" "${DIR}"
cd "${DIR}"
bash build.sh
