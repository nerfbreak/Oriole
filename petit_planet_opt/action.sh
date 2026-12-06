#!/system/bin/sh
# KernelSU action button script for Petit Planet Optimizer (Oriole).
# Cycles preset (balanced -> cool -> sharp -> native -> balanced) and prints status.

case "$0" in
  */*) MODDIR="${0%/*}" ;;
  *)   MODDIR="." ;;
esac

PRESETS_SH="${PRESETS_SH:-$MODDIR/common/presets.sh}"
. "$PRESETS_SH"

cur="$(read_preset)"
next="$(next_preset "$cur")"
apply_preset "$next"

printf 'Preset: %s -> %s\n' "$cur" "$next"
printf 'Modes:\n'
cmd game list-modes "$PKG" 2>&1 || true
printf 'Configs:\n'
cmd game list-configs "$PKG" 2>&1 || true
printf 'Dexopt:\n'
dumpsys package "$PKG" 2>/dev/null | grep -E 'status=|reason=' | head -n 5 || true
