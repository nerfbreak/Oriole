#!/system/bin/sh
# KernelSU action button script for Honor of Kings Optimizer (Oriole).
# Cycles preset (balanced -> teamfight -> off -> balanced) and prints status.

case "$0" in
  */*) MODDIR="${0%/*}" ;;
  *)   MODDIR="." ;;
esac

PRESETS_SH="${PRESETS_SH:-$MODDIR/common/presets.sh}"
. "$PRESETS_SH"

cur="$(read_preset)"
next="$(next_preset "$cur")"
write_preset "$next"

printf 'Preset: %s -> %s\n' "$cur" "$next"
if [ -r "$CONFIG_DIR/state" ]; then
  printf 'State:\n'
  cat "$CONFIG_DIR/state"
fi
printf 'Dexopt:\n'
dumpsys package "$PKG" 2>/dev/null | grep -E "versionCode|arm64:|status=" || true
