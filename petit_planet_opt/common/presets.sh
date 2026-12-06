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
  if ! get_pkg_version_code >/dev/null 2>&1; then
    write_preset "$p" || return 1
    return 0
  fi
  case "$p" in
    cool)     cmd game set --downscale 0.75 --fps 60 "$PKG" ;;
    balanced) cmd game set --downscale 0.85 --fps 60 "$PKG" ;;
    sharp)    cmd game set --downscale 0.90 --fps 60 "$PKG" ;;
    native)   cmd game reset "$PKG" ;;
  esac || return 1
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
  cmd package compile -m speed -f "$PKG" || return 1
  atomic_write "$CONFIG_DIR/compiled_version" "$ver"
}
