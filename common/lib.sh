#!/system/bin/sh
# Shared helpers for the Oriole KernelSU modules.
# POSIX / BusyBox ash compatible. Sourced by every module; the build copies this
# file into each zip so no module reaches across directories at runtime.
#
# ash has no `local`, so every function keeps its variables in a leading-underscore
# namespace named for the function. Callers must not use those names.

# Print the foreground package name from a dumpsys focus/activity line.
extract_fg_pkg() {
  sed -n 's|.*[[:space:]]u[0-9][0-9]*[[:space:]]\{1,\}\([^[:space:]/}]\{1,\}\)/.*|\1|p' | head -n 1
}

# Print the first line of a file, or the fallback when it is unreadable.
# Uses head, not `read`: mksh sizes its read buffer from st_size, and procfs
# reports st_size=0, which truncates the value to one character ("60" -> "6").
read_sys_val() {
  if [ -r "$1" ]; then
    _rsv_v="$(head -n 1 "$1" 2>/dev/null)"
    printf '%s\n' "$_rsv_v"
    return 0
  fi
  printf '%s\n' "${2:-}"
}

# Replace a file's contents atomically. Returns 1 only when both the atomic
# rename and the direct write fail.
atomic_write() {
  _aw_target="$1"
  _aw_val="$2"
  _aw_dir="${_aw_target%/*}"
  if [ "$_aw_dir" != "$_aw_target" ] && [ -n "$_aw_dir" ]; then
    mkdir -p "$_aw_dir" || return 1
  fi
  _aw_tmp="${_aw_target}.tmp.$$"
  if printf '%s\n' "$_aw_val" > "$_aw_tmp" 2>/dev/null && mv -f "$_aw_tmp" "$_aw_target" 2>/dev/null; then
    return 0
  fi
  rm -f "$_aw_tmp" 2>/dev/null
  printf '%s\n' "$_aw_val" > "$_aw_target"
}

# Append a timestamped line, keeping the log at 200 lines.
log_append() {
  _la_file="$1"
  shift
  _la_dir="${_la_file%/*}"
  if [ "$_la_dir" != "$_la_file" ] && [ -n "$_la_dir" ]; then
    mkdir -p "$_la_dir" 2>/dev/null
  fi
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$*" >> "$_la_file" 2>/dev/null || return 0
  _la_n="$(wc -l < "$_la_file" 2>/dev/null | tr -d ' ')"
  case "$_la_n" in
    ''|*[!0-9]*) _la_n=0 ;;
  esac
  if [ "$_la_n" -gt 200 ]; then
    tail -n 200 "$_la_file" > "${_la_file}.new" 2>/dev/null && mv -f "${_la_file}.new" "$_la_file" 2>/dev/null
  fi
  return 0
}

# Succeed when the pid recorded in a pidfile is still running.
pid_alive() {
  [ -f "$1" ] || return 1
  _pa_p="$(head -n 1 "$1" 2>/dev/null | tr -d ' \t\r\n')"
  case "$_pa_p" in
    ''|*[!0-9]*) return 1 ;;
  esac
  [ -d "/proc/$_pa_p" ] || return 1
  return 0
}

# Map a Display.STATE_* property value and a backlight reading to on/off/unknown.
# On states: 2 (ON), 5 (VR), 6 (ON_SUSPEND). Off: 1 (OFF), 3 (DOZE), 4 (DOZE_SUSPEND).
# Doze counts as off for profile purposes: the device is not interactive.
screen_state_from() {
  case "${1:-}" in
    2|5|6) printf 'on\n'; return 0 ;;
    1|3|4) printf 'off\n'; return 0 ;;
  esac
  case "${2:-}" in
    ''|*[!0-9]*) printf 'unknown\n' ;;
    0)           printf 'off\n' ;;
    *)           printf 'on\n' ;;
  esac
}

# Read the screen state from the platform, falling back to the backlight node.
read_screen_state() {
  _rss_prop="${SCREEN_PROP_OVERRIDE:-}"
  if [ -z "$_rss_prop" ]; then
    _rss_prop="$(getprop debug.tracing.screen_state 2>/dev/null | tr -d ' \t\r\n')"
  fi
  _rss_bl="$(read_sys_val "${1%/}/sys/class/backlight/panel0-backlight/brightness" "")"
  screen_state_from "$_rss_prop" "$_rss_bl"
}

# Seconds to sleep between foreground polls. No path polls faster than 5s:
# dumpsys holds the AMS lock and frequent dumps can block activity startup.
poll_interval() {
  _pi_screen="${1:-unknown}"
  _pi_mode="${2:-auto}"
  _pi_game="${3:-0}"
  if [ "$_pi_screen" = "off" ]; then printf '20\n'; return 0; fi
  case "$_pi_mode" in
    game)  printf '5\n' ;;
    daily) printf '20\n' ;;
    *)     if [ "$_pi_game" = "1" ]; then printf '5\n'; else printf '10\n'; fi ;;
  esac
}

# Normalise a thermal reading to millidegrees. Some devices report Celsius.
# Values outside 0..200 are left alone: 0 is a missing reading, negatives are
# invalid, and a millidegree value above 200 can only be a real temperature.
normalize_temp() {
  _nt_v="${1:-}"
  case "$_nt_v" in
    ''|*[!0-9-]*) printf '%s\n' "$_nt_v"; return 0 ;;
  esac
  if [ "$_nt_v" -gt 0 ] && [ "$_nt_v" -lt 200 ]; then
    printf '%s\n' "$((_nt_v * 1000))"
  else
    printf '%s\n' "$_nt_v"
  fi
}

# Print the thermal zone node to read for the skin guard.
# Pixel 6 names the skin sensor quiet_therm; other names and the old fixed
# index are fallbacks, and an empty result means the guard cannot run.
find_thermal_zone() {
  _ftz_root="${1%/}"
  _ftz_base="$_ftz_root/sys/class/thermal"

  for _ftz_z in "$_ftz_base"/thermal_zone*; do
    [ -d "$_ftz_z" ] || continue
    [ "$(read_sys_val "$_ftz_z/type" "")" = "quiet_therm" ] || continue
    printf '%s\n' "$_ftz_z"
    return 0
  done

  for _ftz_z in "$_ftz_base"/thermal_zone*; do
    [ -d "$_ftz_z" ] || continue
    case "$(read_sys_val "$_ftz_z/type" "")" in
      *quiet*) printf '%s\n' "$_ftz_z"; return 0 ;;
    esac
  done

  for _ftz_z in "$_ftz_base"/thermal_zone*; do
    [ -d "$_ftz_z" ] || continue
    case "$(read_sys_val "$_ftz_z/type" "")" in
      *skin*) printf '%s\n' "$_ftz_z"; return 0 ;;
    esac
  done

  if [ -d "$_ftz_base/thermal_zone17" ]; then
    printf '%s\n' "$_ftz_base/thermal_zone17"
    return 0
  fi
  return 1
}
