#!/bin/bash
# Controlla che Septem compili con ogni combinazione di pacchetti (solo controllo, non installa niente).
#   bash scripts/check-packs.sh
cd "$(dirname "$0")/.."
SDK="$(xcrun --sdk macosx --show-sdk-path)"
ARCH="$(uname -m)"
ok=0; fail=0
for combo in "" "STUDENTE" "DEVELOPER" "STUDENTE DEVELOPER"; do
  FILES=(Sources/*.swift); FLAGS=()
  for f in ${combo}; do
    name="$(echo "${f:0:1}")$(echo "${f:1}" | tr '[:upper:]' '[:lower:]')"
    FILES+=(Packs/${name}/*.swift); FLAGS+=(-D "${f}")
  done
  label="Core${combo:+ + ${combo}}"
  if out="$(xcrun swiftc -typecheck -swift-version 5 -target "${ARCH}-apple-macos14.0" -sdk "${SDK}" -module-name Septem ${FLAGS[@]+"${FLAGS[@]}"} "${FILES[@]}" 2>&1)" && ! echo "${out}" | grep -q "error:"; then
    echo "✅ ${label}"; ok=$((ok+1))
  else
    echo "❌ ${label}"; echo "${out}" | grep -A3 "error:" | head -40; fail=$((fail+1))
  fi
done
echo "${ok} ok, ${fail} con errori"
