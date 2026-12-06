#!/system/bin/sh
# Preset & AOT speed helper for petit_planet_opt (POSIX / BusyBox ash)

PKG="com.HoYoverse.Planet"
CONFIG_DIR="${CONFIG_DIR:-/data/adb/petit_planet_opt}"

atomic_write() {
  target="$1"
  val="$2"
  dir="${target%/*}"
  if [ "$dir" != "$target" ] && [ -n "$dir" ]; then
    mkdir -p "$dir" || return 1
  fi
  tmp="${target}.tmp.$$"
  if printf '%s\n' "$val" > "$tmp" 2>/dev/null && mv -f "$tmp" "$target" 2>/dev/null; then
    return 0
  fi
  rm -f "$tmp" 2>/dev/null
  printf '%s\n' "$val" > "$target"
}

normalize_preset() {
  clean="$(printf '%s' "${1:-}" | tr -d ' \t\r\n')"
  case "$clean" in
    cool|balanced|sharp|native) printf '%s\n' "$clean" ;;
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
    balanced) printf 'cool\n' ;;
    cool)     printf 'sharp\n' ;;
    sharp)    printf 'native\n' ;;
    native)   printf 'balanced\n' ;;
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

apply_preset() {
  p="$(normalize_preset "${1:-}")"
  case "$p" in
    cool)     _out="$(cmd game set --downscale 0.75 --fps 60 "$PKG" 2>&1)" ;;
    balanced) _out="$(cmd game set --downscale 0.85 --fps 60 "$PKG" 2>&1)" ;;
    sharp)    _out="$(cmd game set --downscale 0.90 --fps 60 "$PKG" 2>&1)" ;;
    native)   _out="$(cmd game reset "$PKG" 2>&1)" ;;
  esac || {
    [ -n "${_out:-}" ] && printf '%s\n' "$_out" >&2
    return 1
  }
  [ -n "${_out:-}" ] && printf '%s\n' "$_out"
  write_preset "$p"
}

apply_preset_with_retry() {
  preset="${1:-balanced}"
  max_tries="${2:-10}"
  delay_sec="${3:-2}"
  i=1
  while [ "$i" -le "$max_tries" ]; do
    if apply_preset "$preset"; then
      return 0
    fi
    if [ "$i" -lt "$max_tries" ] && [ "$delay_sec" -gt 0 ] 2>/dev/null; then
      sleep "$delay_sec"
    fi
    i=$((i + 1))
  done
  return 1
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

case "${0##*/}" in
  presets.sh|presets.lf.sh)
    case "${1:-}" in
      apply)
        apply_preset "${2:-}" || exit 1
        printf 'PRESET=%s\n' "$(read_preset)"
        cmd game list-configs "$PKG" 2>/dev/null || true
        ;;
      compile)
        ensure_aot_speed force || exit 1
        dexopt="$(dumpsys package "$PKG" 2>/dev/null | grep 'status=' | head -n 1 | sed 's/^ *//')"
        printf 'DEXOPT=%s\n' "${dexopt:-not-installed}"
        ;;
      status)
        modes="$(cmd game list-modes "$PKG" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g; s/ *$//')"
        configs="$(cmd game list-configs "$PKG" 2>/dev/null | tr '\n' ' ' | sed 's/  */ /g; s/ *$//')"
        dexopt="$(dumpsys package "$PKG" 2>/dev/null | grep 'status=' | head -n 1 | sed 's/^ *//')"
        data_free="$(df -h /data 2>/dev/null | tail -n 1 | tr -s ' ')"
        printf 'PRESET=%s\n' "$(read_preset)"
        printf 'MODES=%s\n' "${modes:-unknown}"
        printf 'CONFIGS=%s\n' "${configs:-unknown}"
        printf 'DEXOPT=%s\n' "${dexopt:-not-installed}"
        printf 'DATA_FREE=%s\n' "${data_free:-unknown}"
        ;;
      *)
        printf 'Usage: %s {apply <cool|balanced|sharp|native>|compile|status}\n' "${0##*/}" >&2
        exit 1
        ;;
    esac
    ;;
esac
