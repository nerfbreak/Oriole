#!/system/bin/sh
# Dynamic foreground app and thermal watcher daemon for Oriole (Pixel 6).
# POSIX / BusyBox ash compatible. Set ORIOLE_TEST=1 to source helpers without running loop.

case "$0" in
  */*) _self_dir="${0%/*}" ;;
  *)   _self_dir="." ;;
esac

if [ -n "${SERVICE_SH:-}" ] && [ -f "${SERVICE_SH%/*}/common/tunables.sh" ]; then
  MODDIR="${SERVICE_SH%/*}"
elif [ -f "$_self_dir/common/tunables.sh" ]; then
  MODDIR="$_self_dir"
elif [ -f "$_self_dir/../common/tunables.sh" ]; then
  MODDIR="$_self_dir/.."
else
  MODDIR="$_self_dir"
fi

. "$MODDIR/common/tunables.sh"

extract_fg_pkg() {
  sed -n 's/.*[[:space:]]u[0-9][0-9]*[[:space:]]\{1,\}\([^[:space:]/}]\{1,\}\)\/.*/\1/p' | head -n 1
}

is_game_pkg() {
  _pkg="${1:-}"
  _list_file="${2:-}"
  [ -n "$_pkg" ] || return 1
  [ -r "$_list_file" ] || return 1
  sed 's/\r$//; s/#.*//; s/^[[:space:]]*//; s/[[:space:]]*$//' "$_list_file" | {
    while IFS= read -r _line || [ -n "$_line" ]; do
      [ -n "$_line" ] || continue
      if [ "$_line" = "$_pkg" ]; then
        exit 0
      fi
    done
    exit 1
  }
}

read_mode() {
  _mode_file="${1:-}"
  if [ ! -r "$_mode_file" ]; then
    printf 'auto\n'
    return 0
  fi
  _m="$(tr -d ' \t\r\n' < "$_mode_file" 2>/dev/null)"
  case "$_m" in
    game|daily|auto) printf '%s\n' "$_m" ;;
    *) printf 'auto\n' ;;
  esac
}

write_state() {
  _sf="${1:-}"
  _prof="${2:-DAILY}"
  _throt="${3:-0}"
  _pkg="${4:-}"
  _temp="${5:-0}"
  _tmp="${_sf}.tmp.$$"
  if printf 'PROFILE=%s\nTHROTTLED=%s\nPKG=%s\nTEMP=%s\n' \
    "$_prof" "$_throt" "$_pkg" "$_temp" > "$_tmp" 2>/dev/null; then
    mv -f "$_tmp" "$_sf" 2>/dev/null || rm -f "$_tmp"
  else
    rm -f "$_tmp"
    return 1
  fi
}

_read_sys_val() {
  if [ -r "$1" ]; then
    IFS= read -r _v < "$1" 2>/dev/null && printf '%s\n' "$_v" && return 0
  fi
  printf '%s\n' "${2:-}"
}

_detect_fg_pkg() {
  _fg="$(dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity|mResumedActivity|ResumedActivity:' | extract_fg_pkg)"
  if [ -z "$_fg" ]; then
    _fg="$(dumpsys window 2>/dev/null | grep 'mCurrentFocus' | head -n 1 | extract_fg_pkg)"
  fi
  printf '%s\n' "$_fg"
}

if [ "${ORIOLE_TEST:-0}" != "1" ]; then
  while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ]; do
    sleep 2
  done

  CONFIG_DIR="${CONFIG_DIR:-/data/adb/oriole_tuner}"
  GAMES_FILE="$CONFIG_DIR/games.list"
  MODE_FILE="$CONFIG_DIR/mode"
  STATE_FILE="$CONFIG_DIR/state"

  _sys_root="${SYSFS_ROOT:-}"
  _sys_root="${_sys_root%/}"
  BRIGHTNESS_NODE="$_sys_root/sys/class/backlight/panel0-backlight/brightness"
  TEMP_NODE="$_sys_root/sys/class/thermal/thermal_zone17/temp"

  mkdir -p "$CONFIG_DIR"

  apply_daily_profile
  CUR_PROFILE="DAILY"
  CUR_THROTTLED=0
  temp_mc="$(_read_sys_val "$TEMP_NODE" "")"
  write_state "$STATE_FILE" "$CUR_PROFILE" "$CUR_THROTTLED" "boot" "$temp_mc"
  LAST_STATE="${CUR_PROFILE}:${CUR_THROTTLED}:boot:${temp_mc}"

  while true; do
    brightness="$(_read_sys_val "$BRIGHTNESS_NODE" "")"
    if [ "$brightness" = "0" ]; then
      if [ "$CUR_PROFILE" != "DAILY" ]; then
        apply_daily_profile
        CUR_PROFILE="DAILY"
        CUR_THROTTLED=0
      fi
      temp_mc="$(_read_sys_val "$TEMP_NODE" "")"
      new_state="${CUR_PROFILE}:${CUR_THROTTLED}:screen_off:${temp_mc}"
      if [ "$new_state" != "$LAST_STATE" ]; then
        write_state "$STATE_FILE" "$CUR_PROFILE" "$CUR_THROTTLED" "screen_off" "$temp_mc"
        LAST_STATE="$new_state"
      fi
      sleep 10
      continue
    fi

    mode="$(read_mode "$MODE_FILE")"
    if [ "$mode" = "game" ]; then
      target="GAME"
      fg_pkg="manual"
    elif [ "$mode" = "daily" ]; then
      target="DAILY"
      fg_pkg="manual"
    else
      fg_pkg="$(_detect_fg_pkg)"
      if is_game_pkg "$fg_pkg" "$GAMES_FILE"; then
        target="GAME"
      else
        target="DAILY"
      fi
    fi

    if [ "$target" != "$CUR_PROFILE" ]; then
      if [ "$target" = "GAME" ]; then
        apply_game_profile
      else
        apply_daily_profile
      fi
      CUR_THROTTLED=0
      CUR_PROFILE="$target"
    fi

    temp_mc="$(_read_sys_val "$TEMP_NODE" "")"
    if [ "$CUR_PROFILE" = "GAME" ]; then
      CUR_THROTTLED="$(apply_thermal_guard "$temp_mc" "$CUR_THROTTLED")"
    fi

    new_state="${CUR_PROFILE}:${CUR_THROTTLED}:${fg_pkg}:${temp_mc}"
    if [ "$new_state" != "$LAST_STATE" ]; then
      write_state "$STATE_FILE" "$CUR_PROFILE" "$CUR_THROTTLED" "$fg_pkg" "$temp_mc"
      LAST_STATE="$new_state"
    fi

    sleep 3
  done
fi
