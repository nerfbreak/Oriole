#!/system/bin/sh
# Unit tests for service.sh (POSIX / BusyBox ash)

set -u

if [ -z "${SERVICE_SH:-}" ]; then
  case "$0" in
    */*) SERVICE_SH="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)/service.sh" ;;
    *)   SERVICE_SH="./service.sh" ;;
  esac
fi

FAIL=0
PASS=0

assert_eq() {
  label="$1"
  expected="$2"
  actual="$3"
  if [ "$expected" = "$actual" ]; then
    PASS=$((PASS + 1))
  else
    printf 'FAIL: %s (expected=%s actual=%s)\n' "$label" "$expected" "$actual" >&2
    FAIL=$((FAIL + 1))
  fi
}

assert_rc() {
  label="$1"
  expected="$2"
  actual="$3"
  assert_eq "$label" "$expected" "$actual"
}

assert_contains() {
  label="$1"
  haystack="$2"
  needle="$3"
  case "$haystack" in
    *"$needle"*) PASS=$((PASS + 1)) ;;
    *)
      printf 'FAIL: %s (missing "%s" in "%s")\n' "$label" "$needle" "$haystack" >&2
      FAIL=$((FAIL + 1))
      ;;
  esac
}

if [ ! -f "$SERVICE_SH" ]; then
  printf 'FAIL: missing %s\n' "$SERVICE_SH" >&2
  exit 1
fi

TMPDIR="$(mktemp -d "${TMPDIR:-/tmp}/oriole_watcher.XXXXXX" 2>/dev/null || mktemp -d /data/local/tmp/oriole_watcher.XXXXXX)"
trap 'rm -rf "$TMPDIR"' EXIT INT TERM

export ORIOLE_TEST=1
export SYSFS_ROOT="$TMPDIR"
export CONFIG_DIR="$TMPDIR/config"
. "$SERVICE_SH"

# 1. extract_fg_pkg
pkg="$(printf '    mResumedActivity: ActivityRecord{a1b2c3d u0 com.HoYoverse.Planet/.MainActivity t123}\n' | extract_fg_pkg)"
assert_eq "extract mResumedActivity" "com.HoYoverse.Planet" "$pkg"

pkg="$(printf '  topResumedActivity=ActivityRecord{9f8e7d6 u0 com.lightcore.endlessgradespixelsaga/.UnityPlayerActivity t456}\n' | extract_fg_pkg)"
assert_eq "extract topResumedActivity" "com.lightcore.endlessgradespixelsaga" "$pkg"

pkg="$(printf '  ResumedActivity: ActivityRecord{175352615 u0 com.google.android.apps.nexuslauncher/.NexusLauncherActivity t2}\n' | extract_fg_pkg)"
assert_eq "extract ResumedActivity" "com.google.android.apps.nexuslauncher" "$pkg"

pkg="$(printf '  mCurrentFocus=Window{7654321 u0 com.levelinfinite.sgameGlobal.midaspay/com.epicgames.ue4.GameActivity}\n' | extract_fg_pkg)"
assert_eq "extract mCurrentFocus" "com.levelinfinite.sgameGlobal.midaspay" "$pkg"

pkg="$(printf '  mCurrentFocus=Window{1122334 u0 pl.idreams.cotd/com.unity3d.player.UnityPlayerActivity}\n' | extract_fg_pkg)"
assert_eq "extract mCurrentFocus cotd" "pl.idreams.cotd" "$pkg"

pkg="$(printf '' | extract_fg_pkg)"
assert_eq "extract empty input" "" "$pkg"

pkg="$(printf '  mCurrentFocus=Window{abcdef0 u0 NotificationShade}\n' | extract_fg_pkg)"
assert_eq "extract non-package window" "" "$pkg"

# 2. is_game_pkg
GAMES_FILE="$TMPDIR/games.list"
cat << 'EOF' > "$GAMES_FILE"
# Default game packages
com.HoYoverse.Planet
  com.levelinfinite.sgameGlobal.midaspay   

# Trailing comment and spaces
pl.idreams.cotd   # Sky Force Reloaded
EOF

is_game_pkg "com.HoYoverse.Planet" "$GAMES_FILE"
assert_rc "is_game_pkg exact match" "0" "$?"

is_game_pkg "com.levelinfinite.sgameGlobal.midaspay" "$GAMES_FILE"
assert_rc "is_game_pkg trimmed match" "0" "$?"

is_game_pkg "pl.idreams.cotd" "$GAMES_FILE"
assert_rc "is_game_pkg inline comment match" "0" "$?"

is_game_pkg "com.HoYoverse" "$GAMES_FILE"
assert_rc "is_game_pkg substring non-match" "1" "$?"

is_game_pkg "com.HoYoverse.Planet.extra" "$GAMES_FILE"
assert_rc "is_game_pkg superstring non-match" "1" "$?"

is_game_pkg "" "$GAMES_FILE"
assert_rc "is_game_pkg empty pkg" "1" "$?"

is_game_pkg "com.HoYoverse.Planet" "$TMPDIR/missing_games.list"
assert_rc "is_game_pkg missing file" "1" "$?"

# 3. read_mode
MODE_FILE="$TMPDIR/mode"
assert_eq "read_mode missing->auto" "auto" "$(read_mode "$MODE_FILE")"

printf 'game\n' > "$MODE_FILE"
assert_eq "read_mode game" "game" "$(read_mode "$MODE_FILE")"

printf '  daily  \n' > "$MODE_FILE"
assert_eq "read_mode daily trimmed" "daily" "$(read_mode "$MODE_FILE")"

printf 'auto\n' > "$MODE_FILE"
assert_eq "read_mode auto" "auto" "$(read_mode "$MODE_FILE")"

printf 'bogus\n' > "$MODE_FILE"
assert_eq "read_mode invalid->auto" "auto" "$(read_mode "$MODE_FILE")"

# 4. write_state
STATE_FILE="$TMPDIR/state"
write_state "$STATE_FILE" "GAME" "1" "com.HoYoverse.Planet" "43500"
expected_state='PROFILE=GAME
THROTTLED=1
PKG=com.HoYoverse.Planet
TEMP=43500
FG=
FG_TS=0
SCREEN=unknown
THERMAL=unavailable
THERMAL_NODE='
actual_state="$(cat "$STATE_FILE")"
assert_eq "write_state defaults" "$expected_state" "$actual_state"

# 5. resolve_screen, boot_marker_path, extended write_state
assert_eq "resolve_screen unknown becomes on" "on" "$(resolve_screen "" "")"
assert_eq "resolve_screen off stays off" "off" "$(resolve_screen 1 500)"
assert_eq "resolve_screen on stays on" "on" "$(resolve_screen 2 "")"

assert_eq "boot marker path" "/data/adb/oriole_tuner/.applied.abc" "$(boot_marker_path /data/adb/oriole_tuner abc)"
assert_eq "boot marker empty boot id" "" "$(boot_marker_path /data/adb/oriole_tuner "")"

STATE_FILE="$TMPDIR/state2"
write_state "$STATE_FILE" "GAME" "1" "com.HoYoverse.Planet" "43500" "com.HoYoverse.Planet" "1700000000" "on" "quiet_therm" "/sys/class/thermal/thermal_zone1"
expected_state='PROFILE=GAME
THROTTLED=1
PKG=com.HoYoverse.Planet
TEMP=43500
FG=com.HoYoverse.Planet
FG_TS=1700000000
SCREEN=on
THERMAL=quiet_therm
THERMAL_NODE=/sys/class/thermal/thermal_zone1'
assert_eq "write_state extended lines" "$expected_state" "$(cat "$STATE_FILE")"

# 6. state always carries a THERMAL_NODE line
STATE_FILE="$TMPDIR/state3"
write_state "$STATE_FILE" "DAILY" "0" "boot" "0" "" "0" "on" "unavailable" ""
assert_contains "state has THERMAL_NODE" "$(cat "$STATE_FILE")" "THERMAL_NODE="

if [ "$FAIL" -ne 0 ]; then
  printf 'FAILED: %d passed, %d failed\n' "$PASS" "$FAIL" >&2
  exit 1
fi

printf 'PASS: %d assertions\n' "$PASS"
exit 0
