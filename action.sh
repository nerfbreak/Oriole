#!/system/bin/sh
# KernelSU action button script for Oriole Dynamic Game & Battery Tuner.
# Cycles mode (auto -> game -> daily -> auto) and prints live status/temps.
# POSIX / BusyBox ash compatible.

CONFIG_DIR="${CONFIG_DIR:-/data/adb/oriole_tuner}"
MODE_FILE="$CONFIG_DIR/mode"
STATE_FILE="$CONFIG_DIR/state"

_sys_root="${SYSFS_ROOT:-}"
_sys_root="${_sys_root%/}"
QUIET_NODE="$_sys_root/sys/class/thermal/thermal_zone17/temp"
BIG_NODE="$_sys_root/sys/class/thermal/thermal_zone9/temp"

mkdir -p "$CONFIG_DIR"
cur_mode="auto"
if [ -r "$MODE_FILE" ]; then
  _raw="$(tr -d ' \t\r\n' < "$MODE_FILE" 2>/dev/null)"
  case "$_raw" in
    auto|game|daily) cur_mode="$_raw" ;;
  esac
fi

case "$cur_mode" in
  auto)  next_mode="game" ;;
  game)  next_mode="daily" ;;
  daily) next_mode="auto" ;;
  *)     next_mode="game" ;;
esac

_tmp="$MODE_FILE.tmp.$$"
if printf '%s\n' "$next_mode" > "$_tmp" 2>/dev/null; then
  mv -f "$_tmp" "$MODE_FILE" 2>/dev/null || {
    rm -f "$_tmp"
    printf '%s\n' "$next_mode" > "$MODE_FILE"
  }
else
  rm -f "$_tmp"
  printf '%s\n' "$next_mode" > "$MODE_FILE"
fi

profile="unknown"
throttled="0"
pkg=""
thermal_node=""
if [ -r "$STATE_FILE" ]; then
  _cr="$(printf '\r')"
  while IFS= read -r _line || [ -n "$_line" ]; do
    _line="${_line%"$_cr"}"
    case "$_line" in
      PROFILE=*)      profile="${_line#PROFILE=}" ;;
      THROTTLED=*)    throttled="${_line#THROTTLED=}" ;;
      PKG=*)          pkg="${_line#PKG=}" ;;
      THERMAL_NODE=*) thermal_node="${_line#THERMAL_NODE=}" ;;
    esac
  done < "$STATE_FILE"
fi

# The watcher discovers the sensor at runtime; follow it rather than repeating
# a fixed index that may not exist on this kernel.
if [ -n "$thermal_node" ]; then
  QUIET_NODE="$thermal_node/temp"
fi

fmt_temp() {
  _node="$1"
  if [ ! -r "$_node" ]; then
    printf 'N/A'
    return 0
  fi
  IFS= read -r _mc < "$_node" 2>/dev/null || _mc=""
  _mc="$(printf '%s' "$_mc" | tr -d ' \t\r\n')"
  if ! [ "$_mc" -eq "$_mc" ] 2>/dev/null; then
    printf 'N/A'
    return 0
  fi
  if [ "$_mc" -lt 0 ]; then
    _abs="$(( -_mc ))"
    printf -- '-%d.%d°C' "$((_abs / 1000))" "$(((_abs % 1000) / 100))"
  else
    printf '%d.%d°C' "$((_mc / 1000))" "$(((_mc % 1000) / 100))"
  fi
}

quiet_c="$(fmt_temp "$QUIET_NODE")"
big_c="$(fmt_temp "$BIG_NODE")"

printf 'Mode: %s (was: %s)\n' "$next_mode" "$cur_mode"
if [ "$throttled" = "1" ]; then
  printf 'Profile: %s (throttled)\n' "$profile"
elif [ -n "$pkg" ]; then
  printf 'Profile: %s (%s)\n' "$profile" "$pkg"
else
  printf 'Profile: %s\n' "$profile"
fi
printf 'Quiet: %s\n' "$quiet_c"
printf 'BIG: %s\n' "$big_c"
