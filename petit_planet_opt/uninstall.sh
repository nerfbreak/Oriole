#!/system/bin/sh
# Uninstall hook for petit_planet_opt.
# The GameManager preset is system state, so it is reset to stock before the
# module directory goes away; otherwise the game keeps the last downscale.
# POSIX / BusyBox ash compatible.

case "$0" in
  */*) MODDIR="${0%/*}" ;;
  *)   MODDIR="." ;;
esac

CONFIG_DIR="${CONFIG_DIR:-/data/adb/petit_planet_opt}"
PKG="com.HoYoverse.Planet"

if [ -f "$MODDIR/common/presets.sh" ]; then
  CONFIG_DIR="$CONFIG_DIR" . "$MODDIR/common/presets.sh"
  cmd game reset "$PKG" >/dev/null 2>&1 || true
fi

rm -rf "$CONFIG_DIR" 2>/dev/null
exit 0
