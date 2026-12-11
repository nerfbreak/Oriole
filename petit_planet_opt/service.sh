#!/system/bin/sh
# One-shot late_start service script for Petit Planet Optimizer (Oriole).
# Re-applies saved GameManager preset after boot and checks AOT speed status.

i=0
while [ "$i" -lt 150 ]; do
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

mkdir -p "$CONFIG_DIR" 2>/dev/null || true

j=0
while [ "$j" -lt 15 ]; do
  if cmd game list-modes "$PKG" >/dev/null 2>&1; then
    break
  fi
  sleep 2
  j=$((j + 1))
done

sleep 3
apply_preset_with_retry "$(read_preset)" 15 2 > "$CONFIG_DIR/service.log" 2>&1 || true

# Written after the retry redirect, which truncates the same file.
if [ "$i" -ge 150 ]; then
  printf 'BOOT=timeout\n' >> "$CONFIG_DIR/service.log"
fi

(
  sleep 5
  ensure_aot_speed 2>&1
) | cat > "$CONFIG_DIR/compile.log" &

exit 0
