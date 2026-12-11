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

# Persist the watcher's view of the world. The first four fields keep their
# original positions so older readers still parse the file; the rest were added
# for the shared-foreground cache and for UI diagnostics.
write_state() {
  _sf="${1:-}"
  _prof="${2:-DAILY}"
  _throt="${3:-0}"
  _pkg="${4:-}"
  _temp="${5:-0}"
  _fg="${6:-}"
  _fg_ts="${7:-0}"
  _screen="${8:-unknown}"
  _thermal="${9:-unavailable}"
  _thermal_node="${10:-}"
  _dir="${_sf%/*}"
  if [ "$_dir" != "$_sf" ] && [ -n "$_dir" ]; then
    mkdir -p "$_dir" 2>/dev/null
  fi
  _tmp="${_sf}.tmp.$$"
  if printf 'PROFILE=%s\nTHROTTLED=%s\nPKG=%s\nTEMP=%s\nFG=%s\nFG_TS=%s\nSCREEN=%s\nTHERMAL=%s\nTHERMAL_NODE=%s\n' \
    "$_prof" "$_throt" "$_pkg" "$_temp" "$_fg" "$_fg_ts" "$_screen" "$_thermal" "$_thermal_node" > "$_tmp" 2>/dev/null; then
    mv -f "$_tmp" "$_sf" 2>/dev/null || rm -f "$_tmp"
  else
    rm -f "$_tmp"
    return 1
  fi
}

# An undiscovered screen state is treated as on: a game that starts while the
# platform property is missing must still get its boost.
resolve_screen() {
  _rs="$(screen_state_from "${1:-}" "${2:-}")"
  if [ "$_rs" = "unknown" ]; then
    printf 'on\n'
  else
    printf '%s\n' "$_rs"
  fi
}

# Marker file preventing a second boot apply within one boot, which the
# watchdog would otherwise trigger every time it restarts a slow daemon.
boot_marker_path() {
  [ -n "${2:-}" ] || return 0
  printf '%s/.applied.%s\n' "${1%/}" "$2"
}

_detect_fg_pkg() {
  # dumpsys holds the AMS lock; grep -m1 closes the pipe and stops the dump as
  # soon as the focused window is found. window displays is the smaller dump.
  _fg="$(dumpsys window displays 2>/dev/null | grep -m1 -E 'mCurrentFocus|mFocusedApp' | extract_fg_pkg)"
  if [ -z "$_fg" ]; then
    _fg="$(dumpsys activity activities 2>/dev/null | grep -m1 -E 'mResumedActivity|topResumedActivity' | extract_fg_pkg)"
  fi
  printf '%s\n' "$_fg"
}

if [ "${ORIOLE_TEST:-0}" != "1" ]; then
  _boot_wait=0
  while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ]; do
    _boot_wait=$((_boot_wait + 1))
    if [ "$_boot_wait" -ge 150 ]; then
      break
    fi
    sleep 2
  done

  CONFIG_DIR="${CONFIG_DIR:-/data/adb/oriole_tuner}"
  GAMES_FILE="$CONFIG_DIR/games.list"
  MODE_FILE="$CONFIG_DIR/mode"
  STATE_FILE="$CONFIG_DIR/state"
  LOG_FILE="$CONFIG_DIR/service.log"
  PID_FILE="$CONFIG_DIR/service.pid"
  STOP_FILE="$CONFIG_DIR/service.stop"

  mkdir -p "$CONFIG_DIR"

  _sys_root="${SYSFS_ROOT:-}"
  _sys_root="${_sys_root%/}"
  BRIGHTNESS_NODE="$_sys_root/sys/class/backlight/panel0-backlight/brightness"

  printf '%s\n' "$$" > "$PID_FILE" 2>/dev/null
  if [ "$_boot_wait" -ge 150 ]; then
    log_append "$LOG_FILE" "boot: sys.boot_completed timeout, continuing best-effort"
  fi

  THERMAL_NODE="$(find_thermal_zone "$_sys_root" 2>/dev/null)"
  if [ -n "$THERMAL_NODE" ]; then
    THERMAL_NAME="$(read_sys_val "$THERMAL_NODE/type" "unknown")"
  else
    THERMAL_NAME="unavailable"
    log_append "$LOG_FILE" "thermal: no zone found, guard disabled"
  fi
  TEMP_NODE="${THERMAL_NODE:-$_sys_root/sys/class/thermal/thermal_zone17}/temp"

  _boot_id="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
  _marker="$(boot_marker_path "$CONFIG_DIR" "$_boot_id")"
  if [ -n "$_marker" ] && [ -f "$_marker" ]; then
    log_append "$LOG_FILE" "boot: profile already applied this boot"
  else
    apply_daily_profile
    # One marker per boot would accumulate forever; keep only this boot's.
    rm -f "$CONFIG_DIR"/.applied.* 2>/dev/null
    [ -n "$_marker" ] && : > "$_marker" 2>/dev/null
    log_append "$LOG_FILE" "boot: applied DAILY"
  fi

  CUR_PROFILE="DAILY"
  CUR_THROTTLED=0
  LAST_FG=""
  temp_mc="$(normalize_temp "$(read_sys_val "$TEMP_NODE" "")")"
  write_state "$STATE_FILE" "$CUR_PROFILE" "$CUR_THROTTLED" "boot" "$temp_mc" "" "0" "unknown" "$THERMAL_NAME" "$THERMAL_NODE"
  LAST_STATE="${CUR_PROFILE}:${CUR_THROTTLED}:boot:${temp_mc}:unknown"

  # The watchdog restarts this script with ORIOLE_NO_WATCHDOG=1: a restarted
  # daemon must not spawn a second watchdog, or they multiply on every restart.
  if [ "${WATCHDOG:-1}" != "0" ] && [ "${ORIOLE_NO_WATCHDOG:-0}" != "1" ] && [ -f "$MODDIR/common/watchdog.sh" ]; then
    sh "$MODDIR/common/watchdog.sh" "$MODDIR/service.sh" "$PID_FILE" "$LOG_FILE" "$STOP_FILE" &
  fi

  while true; do
    _screen="$(resolve_screen "$(getprop debug.tracing.screen_state 2>/dev/null | tr -d ' \t\r\n')" "$(read_sys_val "$BRIGHTNESS_NODE" "")")"

    if [ "$_screen" = "off" ]; then
      if [ "$CUR_PROFILE" != "DAILY" ]; then
        apply_daily_profile
        CUR_PROFILE="DAILY"
        CUR_THROTTLED=0
      fi
      temp_mc="$(normalize_temp "$(read_sys_val "$TEMP_NODE" "")")"
      new_state="${CUR_PROFILE}:${CUR_THROTTLED}:screen_off:${temp_mc}:${_screen}"
      if [ "$new_state" != "$LAST_STATE" ]; then
        write_state "$STATE_FILE" "$CUR_PROFILE" "$CUR_THROTTLED" "screen_off" "$temp_mc" "$LAST_FG" "$(date +%s)" "$_screen" "$THERMAL_NAME" "$THERMAL_NODE"
        LAST_STATE="$new_state"
      fi
      sleep 20
      continue
    fi

    mode="$(read_mode "$MODE_FILE")"
    _is_game=0
    if [ "$mode" = "game" ]; then
      target="GAME"
      fg_pkg="manual"
    elif [ "$mode" = "daily" ]; then
      target="DAILY"
      fg_pkg="manual"
    else
      fg_pkg="$(_detect_fg_pkg)"
      if [ -n "$fg_pkg" ]; then
        LAST_FG="$fg_pkg"
      fi
      if is_game_pkg "$fg_pkg" "$GAMES_FILE"; then
        target="GAME"
        _is_game=1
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
      log_append "$LOG_FILE" "profile: $CUR_PROFILE (${fg_pkg:-none})"
    fi

    temp_mc="$(normalize_temp "$(read_sys_val "$TEMP_NODE" "")")"
    if [ "$CUR_PROFILE" = "GAME" ]; then
      CUR_THROTTLED="$(apply_thermal_guard "$temp_mc" "$CUR_THROTTLED")"
    fi

    new_state="${CUR_PROFILE}:${CUR_THROTTLED}:${fg_pkg}:${temp_mc}:${_screen}"
    if [ "$new_state" != "$LAST_STATE" ]; then
      write_state "$STATE_FILE" "$CUR_PROFILE" "$CUR_THROTTLED" "$fg_pkg" "$temp_mc" "$LAST_FG" "$(date +%s)" "$_screen" "$THERMAL_NAME" "$THERMAL_NODE"
      LAST_STATE="$new_state"
    fi

    sleep "$(poll_interval "$_screen" "$mode" "$_is_game")"
  done
fi
