#!/usr/bin/env bash
# Gera build/ELEMENTAL_ARENA.apk a partir do preset "Android" (export_presets.cfg).
#
# Requisitos: Godot 4.7.2 (binário em $GODOT ou no PATH como "godot"), export templates 4.7.2,
# JDK 17 (JAVA_HOME) e Android SDK com build-tools (ANDROID_HOME / ANDROID_SDK_ROOT).
#
# Assinatura (nada é gravado no repositório):
#   * Release: defina GODOT_ANDROID_KEYSTORE_RELEASE_PATH, GODOT_ANDROID_KEYSTORE_RELEASE_USER e
#     GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD (o CI preenche a partir dos secrets
#     ANDROID_KEYSTORE_BASE64 / ANDROID_KEYSTORE_ALIAS / ANDROID_KEYSTORE_PASSWORD).
#   * Sem essas variáveis: build de depuração assinado com uma keystore de debug temporária
#     (gerada em build/, que é ignorado pelo git).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

GODOT_BIN="${GODOT:-godot}"
OUT="build/ELEMENTAL_ARENA.apk"
PRESET="Android"

fail() { echo "ERRO: $*" >&2; exit 1; }

command -v "$GODOT_BIN" >/dev/null 2>&1 || fail "Godot não encontrado (defina GODOT ou coloque 'godot' no PATH)."
GODOT_VER="$("$GODOT_BIN" --version | head -n1)"
echo "Godot: $GODOT_VER"
case "$GODOT_VER" in
  4.7.*) ;;
  *) echo "AVISO: o projeto foi configurado para Godot 4.7.x (encontrado: $GODOT_VER)." ;;
esac

TEMPLATE_VER="$(echo "$GODOT_VER" | sed -E 's/^([0-9]+\.[0-9]+(\.[0-9]+)?)\.([a-z0-9]+).*/\1.\3/')"
TEMPLATE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/$TEMPLATE_VER"
if [ ! -f "$TEMPLATE_DIR/android_release.apk" ] && [ ! -f "$TEMPLATE_DIR/android_debug.apk" ]; then
  fail "Export templates Android não encontrados em $TEMPLATE_DIR."
fi

: "${JAVA_HOME:?Defina JAVA_HOME apontando para um JDK 17}"
ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
[ -n "$ANDROID_HOME" ] || fail "Defina ANDROID_HOME (Android SDK)."
export ANDROID_HOME
ls "$ANDROID_HOME/build-tools" >/dev/null 2>&1 || fail "build-tools não encontrado em $ANDROID_HOME."
echo "JDK: $JAVA_HOME"
echo "Android SDK: $ANDROID_HOME (build-tools: $(ls "$ANDROID_HOME/build-tools" | tr '\n' ' '))"

mkdir -p build
rm -f "$OUT"

echo "Importando recursos..."
"$GODOT_BIN" --headless --path . --import

MODE="debug"
if [ -n "${GODOT_ANDROID_KEYSTORE_RELEASE_PATH:-}" ] && [ -f "${GODOT_ANDROID_KEYSTORE_RELEASE_PATH}" ] \
    && [ -n "${GODOT_ANDROID_KEYSTORE_RELEASE_USER:-}" ] && [ -n "${GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD:-}" ]; then
  MODE="release"
fi

if [ "$MODE" = "release" ]; then
  echo "Exportando APK de RELEASE assinado..."
  "$GODOT_BIN" --headless --path . --export-release "$PRESET" "$OUT"
else
  echo "Keystore de release ausente: exportando APK de DEBUG."
  DEBUG_KS="${GODOT_ANDROID_KEYSTORE_DEBUG_PATH:-$ROOT/build/debug.keystore}"
  if [ ! -f "$DEBUG_KS" ]; then
    "$JAVA_HOME/bin/keytool" -genkeypair -v -keystore "$DEBUG_KS" -storepass android -alias androiddebugkey \
      -keypass android -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US" >/dev/null
  fi
  export GODOT_ANDROID_KEYSTORE_DEBUG_PATH="$DEBUG_KS"
  export GODOT_ANDROID_KEYSTORE_DEBUG_USER="${GODOT_ANDROID_KEYSTORE_DEBUG_USER:-androiddebugkey}"
  export GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD="${GODOT_ANDROID_KEYSTORE_DEBUG_PASSWORD:-android}"
  "$GODOT_BIN" --headless --path . --export-debug "$PRESET" "$OUT"
fi

[ -f "$OUT" ] || fail "A exportação terminou sem gerar $OUT."
SIZE=$(du -h "$OUT" | cut -f1)
SHA=$(sha256sum "$OUT" | cut -d' ' -f1)
echo "APK gerado: $OUT ($SIZE, modo $MODE)"
echo "SHA-256: $SHA"
if command -v unzip >/dev/null 2>&1; then
  echo "ABIs incluídas:"
  unzip -l "$OUT" | grep -oE 'lib/[^/]+/' | sort -u || true
fi
echo "$MODE" > build/BUILD_MODE.txt
