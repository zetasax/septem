#!/bin/bash
# Controlla che Septem compili con le combinazioni di moduli più importanti
# (solo controllo: non produce e non installa niente).
#   bash scripts/check-packs.sh
cd "$(dirname "$0")/.."
ok=0; fail=0
for combo in "nessuno" "studente" "developer" "tutto" \
             "orario" "compiti" "focus" "managebac" "archivio" "workspaces" "workspacespro" "claude" "mcp" "github"; do
  want="${combo}"; [ "${combo}" = "nessuno" ] && want=" "
  if out="$(SEPTEM_CHECK=1 SEPTEM_PACKS="${want}" bash build.sh 2>&1)" && ! echo "${out}" | grep -q "error:"; then
    echo "✅ ${combo}"; ok=$((ok+1))
  else
    echo "❌ ${combo}"; echo "${out}" | grep -A3 "error:" | head -30; fail=$((fail+1))
  fi
done
echo "${ok} ok, ${fail} con errori"
