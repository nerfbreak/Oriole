#!/system/bin/sh
# Foreground transition watcher daemon for Honor of Kings Optimizer (Oriole).
# POSIX / BusyBox ash compatible. Set HOK_TEST=1 to source helpers without running loop.

case "$0" in
  */*) _self_dir="${0%/*}" ;;
  *)   _self_dir="." ;;
esac

if [ -n "${SERVICE_SH:-}" ] && [ -f "${SERVICE_SH%/*}/common/presets.sh" ]; then
  MODDIR="${SERVICE_SH%/*}"
elif [ -f "$_self_dir/common/presets.sh" ]; then
  MODDIR="$_self_dir"
elif [ -f "$_self_dir/../common/presets.sh" ]; then
  MODDIR="$_self_dir/.."
else
  MODDIR="$_self_dir"
fi

PRESETS_SH="${PRESETS_SH:-$MODDIR/common/presets.sh}"
. "$PRESETS_SH"

extract_fg_pkg() {
  sed -n 's|.*[[:space:]]u[0-9][0-9]*[[:space:]]\{1,\}\([^[:space:]/}]\{1,\}\)/.*|\1|p' | head -n 1
}

read_sys_val() {
  if [ -r "$1" ]; then
    _v="$(head -n 1 "$1" 2>/dev/null)"
    printf '%s\n' "$_v"
    return 0
  fi
  printf '%s\n' "${2:-}"
}

detect_fg_pkg() {
  _fg="$(dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity|mResumedActivity|ResumedActivity:' | extract_fg_pkg)"
  if [ -z "$_fg" ]; then
    _fg="$(dumpsys window 2>/dev/null | grep 'mCurrentFocus' | head -n 1 | extract_fg_pkg)"
  fi
  printf '%s\n' "$_fg"
}

should_apply_boost() {
  _prev_active="${1:-0}"
  _prev_pid="${2:-}"
  _prev_preset="${3:-}"
  _cur_active="${4:-0}"
  _cur_pid="${5:-}"
  _cur_preset="${6:-}"

  if [ "$_cur_active" != "1" ] || [ -z "$_cur_pid" ] || [ "$_cur_preset" = "off" ]; then
    return 1
  fi
  if [ "$_prev_active" != "1" ] || [ "$_prev_pid" != "$_cur_pid" ] || [ "$_prev_preset" != "$_cur_preset" ]; then
    return 0
  fi
  return 1
}

# A boost is identified by pid plus preset. The previous signature is persisted
# so a release does not depend on catching the exact transition iteration: a
# missed transition used to leave the game at -10 with no future release.
boost_sig() {
  p="${1:-}"
  r="${2:-}"
  [ -n "$p" ] || return 0
  printf '%s:%s\n' "$p" "$r"
}

# 0 when the recorded boost differs from what is wanted now.
should_release_boost() {
  _srb_have="${1:-}"
  _srb_want="${2:-}"
  [ -n "$_srb_have" ] || return 1
  [ "$_srb_have" != "$_srb_want" ]
}

# Read the foreground package the tuner cached, when it is fresh enough.
# This is a cache, not a dependency: an absent or stale file falls through to
# this module's own detection.
read_shared_fg() {
  _rsf_file="${1:-}"
  _rsf_now="${2:-0}"
  _rsf_age="${3:-30}"
  [ -r "$_rsf_file" ] || return 0

  _rsf_fg=""
  _rsf_ts=""
  while IFS= read -r _rsf_line || [ -n "$_rsf_line" ]; do
    case "$_rsf_line" in
      FG=*)    _rsf_fg="${_rsf_line#FG=}" ;;
      FG_TS=*) _rsf_ts="${_rsf_line#FG_TS=}" ;;
    esac
  done < "$_rsf_file"

  [ -n "$_rsf_fg" ] || return 0
  case "$_rsf_ts" in
    ''|*[!0-9]*) return 0 ;;
  esac
  _rsf_delta=$((_rsf_now - _rsf_ts))
  if [ "$_rsf_delta" -ge 0 ] && [ "$_rsf_delta" -le "$_rsf_age" ]; then
    printf '%s\n' "$_rsf_fg"
  fi
  return 0
}

# Seconds between polls. Preset off wins over everything: nothing can be boosted.
hok_poll_interval() {
  [ "${2:-}" = "off" ] && { printf '30\n'; return 0; }
  [ "${3:-1}" = "0" ] && { printf '60\n'; return 0; }
  [ "${1:-on}" = "off" ] && { printf '20\n'; return 0; }
  [ "${4:-0}" = "1" ] && { printf '5\n'; return 0; }
  printf '10\n'
}

write_state() {
  _sf="${1:-}"
  _preset="${2:-balanced}"
  _active="${3:-0}"
  _pid="${4:-}"
  _threads="${5:-0}"
  _dir="${_sf%/*}"
  if [ "$_dir" != "$_sf" ] && [ -n "$_dir" ]; then
    mkdir -p "$_dir" 2>/dev/null || true
  fi
  _tmp="${_sf}.tmp.$$"
  if printf 'PRESET=%s\nACTIVE=%s\nPID=%s\nTHREADS=%s\n' \
    "$_preset" "$_active" "$_pid" "$_threads" > "$_tmp" 2>/dev/null; then
    mv -f "$_tmp" "$_sf" 2>/dev/null || rm -f "$_tmp"
  else
    rm -f "$_tmp"
    return 1
  fi
}

_count_critical_threads() {
  _pid="${1:-}"
  _count=0
  if [ -n "$_pid" ] && [ -d "$PROC_ROOT/$_pid/task" ]; then
    for _cf in "$PROC_ROOT/$_pid/task"/*/comm; do
      [ -r "$_cf" ] || continue
      _comm="$(tr -d '\r\n' < "$_cf" 2>/dev/null || true)"
      if is_critical_thread "$_comm"; then
        _count=$((_count + 1))
      fi
    done
  fi
  printf '%s\n' "$_count"
}

if [ "${HOK_TEST:-0}" != "1" ]; then
  _boot_wait=0
  while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ]; do
    _boot_wait=$((_boot_wait + 1))
    if [ "$_boot_wait" -ge 150 ]; then
      break
    fi
    sleep 2
  done

  mkdir -p "$CONFIG_DIR" 2>/dev/null || true
  STATE_FILE="$CONFIG_DIR/state"
  BOOST_FILE="$CONFIG_DIR/boosted"

  _sys_root="${SYSFS_ROOT:-}"
  _sys_root="${_sys_root%/}"
  BRIGHTNESS_NODE="$_sys_root/sys/class/backlight/panel0-backlight/brightness"

  prev_preset="$(read_preset)"
  [ "$prev_preset" != "off" ] && ensure_aot_speed >/dev/null 2>&1 &

  prev_active=0
  prev_pid=""
  prev_threads=0
  last_state=""
  _installed=1
  _install_check=0
  # Pick up any boost recorded before a restart, so it can still be released.
  _boost_sig="$(head -n 1 "$BOOST_FILE" 2>/dev/null | tr -d ' \t\r\n')"

  printf '%s\n' "$$" > "$CONFIG_DIR/service.pid" 2>/dev/null
  # The watchdog restarts this script with ORIOLE_NO_WATCHDOG=1: a restarted
  # daemon must not spawn a second watchdog, or they multiply on every restart.
  if [ "${WATCHDOG:-1}" != "0" ] && [ "${ORIOLE_NO_WATCHDOG:-0}" != "1" ] && [ -f "$MODDIR/common/watchdog.sh" ]; then
    sh "$MODDIR/common/watchdog.sh" "$MODDIR/service.sh" "$CONFIG_DIR/service.pid" "$CONFIG_DIR/service.log" "$CONFIG_DIR/service.stop" &
  fi

  write_state "$STATE_FILE" "$prev_preset" "0" "" "0"
  last_state="${prev_preset}:0::0"

  while true; do
    brightness="$(read_sys_val "$BRIGHTNESS_NODE" "")"
    if [ "$brightness" = "0" ]; then
      cur_preset="$(read_preset)"
      cur_active=0
      cur_pid=""
      cur_threads=0
      new_state="${cur_preset}:${cur_active}:${cur_pid}:${cur_threads}"
      if [ "$new_state" != "$last_state" ]; then
        write_state "$STATE_FILE" "$cur_preset" "$cur_active" "$cur_pid" "$cur_threads"
        last_state="$new_state"
      fi
      prev_active=0
      prev_pid=""
      prev_preset="$cur_preset"
      prev_threads=0
      sleep 20
      continue
    fi

    # Re-check installation occasionally: a game installed while the daemon runs
    # should start being boosted without a reboot.
    if [ "$_install_check" -le 0 ]; then
      if get_pkg_version_code >/dev/null 2>&1; then
        _installed=1
      else
        _installed=0
      fi
      _install_check=12
    fi
    _install_check=$((_install_check - 1))

    cur_preset="$(read_preset)"
    fg="$(read_shared_fg "${SHARED_STATE:-/data/adb/oriole_tuner/state}" "$(date +%s)" 30)"
    if [ -z "$fg" ]; then
      fg="$(detect_fg_pkg)"
    fi

    _is_target=0
    if [ "$_installed" = "1" ] && [ "$fg" = "$PKG" ]; then
      # shellcheck disable=SC2046
      set -- $(pidof "$PKG" 2>/dev/null)
      cur_pid="${1:-}"
      if [ -n "$cur_pid" ]; then
        cur_active=1
        _is_target=1
      else
        cur_active=0
      fi
    else
      cur_active=0
      cur_pid=""
    fi

    # A boost is released whenever the wanted signature differs from the
    # recorded one. This survives a missed iteration and a daemon restart.
    _want_sig=""
    if [ "$cur_active" = "1" ] && [ "$cur_preset" != "off" ]; then
      _want_sig="$(boost_sig "$cur_pid" "$cur_preset")"
    fi
    if should_release_boost "$_boost_sig" "$_want_sig"; then
      restore_boost "${_boost_sig%%:*}"
      _boost_sig=""
      atomic_write "$BOOST_FILE" ""
    fi

    if should_apply_boost "$prev_active" "$prev_pid" "$prev_preset" "$cur_active" "$cur_pid" "$cur_preset"; then
      boost_process "$cur_pid" "$cur_preset"
      _boost_sig="$_want_sig"
      atomic_write "$BOOST_FILE" "$_boost_sig"
      if [ "$cur_preset" = "teamfight" ]; then
        trim_bg_apps
        cur_threads="$(_count_critical_threads "$cur_pid")"
      else
        cur_threads=0
      fi
    elif [ "$cur_active" = "1" ] && [ "$cur_preset" != "off" ]; then
      cur_threads="$prev_threads"
    else
      cur_threads=0
    fi

    new_state="${cur_preset}:${cur_active}:${cur_pid}:${cur_threads}"
    if [ "$new_state" != "$last_state" ]; then
      write_state "$STATE_FILE" "$cur_preset" "$cur_active" "$cur_pid" "$cur_threads"
      last_state="$new_state"
    fi

    prev_active="$cur_active"
    prev_pid="$cur_pid"
    prev_preset="$cur_preset"
    prev_threads="$cur_threads"

    sleep "$(hok_poll_interval on "$cur_preset" "$_installed" "$_is_target")"
  done
fi
