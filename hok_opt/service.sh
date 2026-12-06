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
  sed -n 's/.*[[:space:]]u[0-9][0-9]*[[:space:]]\{1,\}\([^[:space:]/}]\{1,\}\)\/.*/\1/p' | head -n 1
}

read_sys_val() {
  if [ -r "$1" ]; then
    IFS= read -r _v < "$1" 2>/dev/null && printf '%s\n' "$_v" && return 0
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
  while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ]; do
    sleep 2
  done

  mkdir -p "$CONFIG_DIR" 2>/dev/null || true
  STATE_FILE="$CONFIG_DIR/state"

  _sys_root="${SYSFS_ROOT:-}"
  _sys_root="${_sys_root%/}"
  BRIGHTNESS_NODE="$_sys_root/sys/class/backlight/panel0-backlight/brightness"

  prev_preset="$(read_preset)"
  [ "$prev_preset" != "off" ] && ensure_aot_speed >/dev/null 2>&1 &

  prev_active=0
  prev_pid=""
  prev_threads=0
  last_state=""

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
      sleep 10
      continue
    fi

    cur_preset="$(read_preset)"
    fg="$(detect_fg_pkg)"
    if [ "$fg" = "$PKG" ]; then
      # shellcheck disable=SC2046
      set -- $(pidof "$PKG" 2>/dev/null)
      cur_pid="${1:-}"
      if [ -n "$cur_pid" ]; then
        cur_active=1
      else
        cur_active=0
      fi
    else
      cur_active=0
      cur_pid=""
    fi

    if should_apply_boost "$prev_active" "$prev_pid" "$prev_preset" "$cur_active" "$cur_pid" "$cur_preset"; then
      boost_process "$cur_pid" "$cur_preset"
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

    sleep 3
  done
fi
