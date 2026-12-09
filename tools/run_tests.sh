#!/usr/bin/env bash
# Executa a suíte automatizada em modo headless e falha se houver teste reprovado
# ou qualquer erro de script/parse no log do Godot.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
GODOT_BIN="${GODOT:-godot}"
LOG="${TEST_LOG:-build/test_output.log}"
mkdir -p "$(dirname "$LOG")"

if [ ! -f ".godot/global_script_class_cache.cfg" ]; then
  echo "Importando o projeto (primeira execução)..."
  "$GODOT_BIN" --headless --path . --import 2>&1 | tee build/import_output.log
fi

"$GODOT_BIN" --headless --path . --script res://src/tests/test_suite.gd 2>&1 | tee "$LOG"
STATUS=${PIPESTATUS[0]}

if grep -qE "SCRIPT ERROR|Parse Error|Failed to load script|Compile Error" "$LOG"; then
  echo "Erros de script detectados no log:"
  grep -nE -m 20 -A3 "SCRIPT ERROR|Parse Error|Failed to load script|Compile Error" "$LOG" || true
  exit 1
fi
if [ "$STATUS" -ne 0 ]; then
  echo "Suíte de testes falhou (código $STATUS)."
  exit "$STATUS"
fi
if ! grep -q "RESULTADO:" "$LOG"; then
  echo "A suíte não chegou ao fim."
  exit 1
fi
echo "Todos os testes passaram."
