#!/system/bin/sh
# Preset, AOT speed, and selective thread booster for hok_opt (POSIX / BusyBox ash)

# Shared helpers live in common/lib.sh, copied into the zip by the build.
case "$0" in
  */*) _hk_dir="${0%/*}" ;;
  *)   _hk_dir="." ;;
esac
if [ -z "${LIB_SH:-}" ]; then
  for _hk_c in "$_hk_dir/lib.sh" "$_hk_dir/common/lib.sh" "$_hk_dir/../common/lib.sh" "$_hk_dir/../../common/lib.sh"; do
    if [ -f "$_hk_c" ]; then LIB_SH="$_hk_c"; break; fi
  done
fi
[ -n "${LIB_SH:-}" ] && [ -f "$LIB_SH" ] && . "$LIB_SH"

PKG="com.levelinfinite.sgameGlobal.midaspay"
CONFIG_DIR="${CONFIG_DIR:-/data/adb/hok_opt}"
PROC_ROOT="${PROC_ROOT:-/proc}"
BUSYBOX_BIN="${BUSYBOX_BIN:-/data/adb/ksu/bin/busybox}"
RENICE_BIN="${RENICE_BIN:-/system/bin/renice}"
IONICE_BIN="${IONICE_BIN:-/system/bin/ionice}"
PS_BIN="${PS_BIN:-/system/bin/ps}"

normalize_preset() {
  clean="$(printf '%s' "${1:-}" | tr -d ' \t\r\n')"
  case "$clean" in
    balanced|teamfight|off) printf '%s\n' "$clean" ;;
    *) printf 'balanced\n' ;;
  esac
}

read_preset() {
  if [ -f "$CONFIG_DIR/preset" ]; then
    raw="$(cat "$CONFIG_DIR/preset" 2>/dev/null || true)"
    normalize_preset "$raw"
  else
    printf 'balanced\n'
  fi
}

write_preset() {
  p="$(normalize_preset "${1:-}")"
  atomic_write "$CONFIG_DIR/preset" "$p"
}

next_preset() {
  p="$(normalize_preset "${1:-}")"
  case "$p" in
    balanced)  printf 'teamfight\n' ;;
    teamfight) printf 'off\n' ;;
    off)       printf 'balanced\n' ;;
  esac
}

get_pkg_version_code() {
  ver="$(dumpsys package "$PKG" 2>/dev/null | sed -n 's/.*versionCode=\([0-9][0-9]*\).*/\1/p' | head -n 1)"
  if [ -z "$ver" ]; then
    return 1
  fi
  printf '%s\n' "$ver"
}

is_pkg_speed_compiled() {
  dumpsys package "$PKG" 2>/dev/null | tr '[]' '  ' | sed 's/$/ /' | grep -q 'status=speed '
}

ensure_aot_speed() {
  force="${1:-0}"
  ver="$(get_pkg_version_code 2>/dev/null || true)"
  if [ -z "$ver" ]; then
    return 0
  fi
  cached=""
  if [ -f "$CONFIG_DIR/compiled_version" ]; then
    cached="$(cat "$CONFIG_DIR/compiled_version" 2>/dev/null | tr -d ' \t\r\n')"
  fi
  if [ "$force" != "1" ] && [ "$force" != "force" ] && [ "$cached" = "$ver" ] && is_pkg_speed_compiled; then
    return 0
  fi
  _out="$(cmd package compile -m speed -f "$PKG" 2>&1)" || {
    [ -n "${_out:-}" ] && printf '%s\n' "$_out" >&2
    return 1
  }
  [ -n "${_out:-}" ] && printf '%s\n' "$_out"
  atomic_write "$CONFIG_DIR/compiled_version" "$ver"
}

set_abs_nice() {
  id="${1:-}"
  target="${2:-}"
  if [ -z "$id" ] || [ -z "$target" ]; then
    return 0
  fi
  if [ "${RENICE_MODE:-}" = "abs" ] || [ -x "$BUSYBOX_BIN" ]; then
    "$BUSYBOX_BIN" renice "$target" -p "$id" >/dev/null 2>&1 || true
    return 0
  fi
  cur="$("$PS_BIN" -o ni= -p "$id" 2>/dev/null | tr -d ' \t\r\n')"
  case "$cur" in
    ''|*[!0-9-]*) return 0 ;;
  esac
  delta=$((target - cur))
  if [ "$delta" -eq 0 ]; then
    return 0
  fi
  "$RENICE_BIN" -n "$delta" -p "$id" >/dev/null 2>&1 || true
}

# Print a process's current nice, trimmed, or nothing when unreadable.
read_nice() {
  [ -n "${1:-}" ] || return 0
  "$PS_BIN" -o ni= -p "$1" 2>/dev/null | tr -d ' \t\r\n'
}

# Undo a boost, but only where this module set it. A value the system or another
# module changed is left alone: fighting the scheduler is worse than a stale nice.
restore_boost() {
  _rb_pid="${1:-}"
  [ -n "$_rb_pid" ] || return 0

  if [ "$(read_nice "$_rb_pid")" = "-10" ]; then
    set_abs_nice "$_rb_pid" 0
  fi

  if [ -d "$PROC_ROOT/$_rb_pid/task" ]; then
    for _rb_cf in "$PROC_ROOT/$_rb_pid/task"/*/comm; do
      [ -r "$_rb_cf" ] || continue
      _rb_comm="$(tr -d '\r\n' < "$_rb_cf" 2>/dev/null || true)"
      if is_critical_thread "$_rb_comm"; then
        _rb_tid_dir="${_rb_cf%/comm}"
        _rb_tid="${_rb_tid_dir##*/}"
        if [ "$(read_nice "$_rb_tid")" = "-12" ]; then
          set_abs_nice "$_rb_tid" 0
        fi
      fi
    done
  fi

  if [ -x "$IONICE_BIN" ]; then
    # toybox prints "Best-effort: prio 4"; take the class before the colon and
    # compare case-insensitively.
    _rb_class="$("$IONICE_BIN" -p "$_rb_pid" 2>/dev/null | tr -d ' \t\r\n')"
    _rb_class="${_rb_class%%:*}"
    _rb_class="$(printf '%s' "$_rb_class" | tr 'A-Z' 'a-z')"
    if [ "$_rb_class" = "2" ] || [ "$_rb_class" = "best-effort" ]; then
      # toybox requires -n with -c; "-c 0" alone fails with EINVAL.
      "$IONICE_BIN" -c 0 -n 0 -p "$_rb_pid" >/dev/null 2>&1 || true
    fi
  fi
  return 0
}

is_critical_thread() {
  case "${1:-}" in
    "UnityMain"|"UnityGfxDeviceW"|"RenderThread"|"Job.worker 0"|"Job.worker 1"|"ShaderCompileWo"|"Loading.AsyncRe"|"mali-cmar-backe"|"mali-utility-wo"|"hwuiTask0"|"hwuiTask1"|"Network Thread0"|"Network Thread1"|"Network Thread2"|"AudioThread"|"AK::IOThread")
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

boost_process() {
  pid="${1:-}"
  preset="$(normalize_preset "${2:-}")"
  if [ -z "$pid" ]; then
    return 0
  fi
  if [ "$preset" = "off" ]; then
    restore_boost "$pid"
    return 0
  fi
  set_abs_nice "$pid" -10
  if [ -x "$IONICE_BIN" ]; then
    "$IONICE_BIN" -c 2 -n 0 -p "$pid" >/dev/null 2>&1 || true
  fi
  if [ "$preset" = "teamfight" ] && [ -d "$PROC_ROOT/$pid/task" ]; then
    for comm_file in "$PROC_ROOT/$pid/task"/*/comm; do
      [ -r "$comm_file" ] || continue
      comm="$(tr -d '\r\n' < "$comm_file" 2>/dev/null || true)"
      if is_critical_thread "$comm"; then
        tid_dir="${comm_file%/comm}"
        tid="${tid_dir##*/}"
        set_abs_nice "$tid" -12
      fi
    done
  fi
  return 0
}

trim_bg_apps() {
  ime_pkg="$(settings get secure default_input_method 2>/dev/null | sed 's|/.*||' | tr -d ' \t\r\n')"
  launcher_pkg="$(cmd package resolve-activity --brief -c android.intent.category.HOME -a android.intent.action.MAIN 2>/dev/null | grep '/' | tail -n 1 | sed 's|/.*||' | tr -d ' \t\r\n')"
  running_procs="$("$PS_BIN" -A -o name 2>/dev/null || true)"
  if [ -z "$running_procs" ]; then
    return 0
  fi
  pm list packages -3 2>/dev/null | sed 's/^package://' | tr -d '\r' | while IFS= read -r pkg; do
    [ -n "$pkg" ] || continue
    case "$pkg" in
      "$PKG"|"com.HoYoverse.Planet") continue ;;
    esac
    if [ -n "$ime_pkg" ] && [ "$pkg" = "$ime_pkg" ]; then
      continue
    fi
    if [ -n "$launcher_pkg" ] && [ "$pkg" = "$launcher_pkg" ]; then
      continue
    fi
    if printf '%s\n' "$running_procs" | grep -Fqx "$pkg"; then
      am send-trim-memory "$pkg" RUNNING_CRITICAL >/dev/null 2>&1 || true
    fi
  done
  return 0
}
