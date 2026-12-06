#!/system/bin/sh
# One-shot late_start service script for Petit Planet Optimizer (Oriole).
# Re-applies saved GameManager preset after boot and checks AOT speed status.

i=0
while [ "$i" -lt 30 ]; do
  if [ "$(getprop sys.boot_completed 2>/dev/null)" = "1" ]; then
    break
  fi
  sleep 2
  i=$((i + 1))
done

case "$0" in
  */*) MODDIR="${0%/*}" ;;
  *)   MODDIR="." ;;
esac

PRESETS_SH="${PRESETS_SH:-$MODDIR/common/presets.sh}"
. "$PRESETS_SH"

apply_preset_with_retry "$(read_preset)" 10 2 >/dev/null 2>&1 || true

mkdir -p "$CONFIG_DIR" 2>/dev/null || true
ensure_aot_speed > "$CONFIG_DIR/compile.log" 2>&1 &

exit 0
