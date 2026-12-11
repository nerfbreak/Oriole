#!/system/bin/sh
# Unit tests for hok_opt/service.sh (POSIX / BusyBox ash)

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

if [ ! -f "$SERVICE_SH" ]; then
  printf 'FAIL: missing %s\n' "$SERVICE_SH" >&2
  exit 1
fi

TMPDIR="$(mktemp -d "${TMPDIR:-/tmp}/hok_watcher.XXXXXX" 2>/dev/null || mktemp -d /data/local/tmp/hok_watcher.XXXXXX)"
trap 'rm -rf "$TMPDIR"' EXIT INT TERM

export HOK_TEST=1
export CONFIG_DIR="$TMPDIR/config"
. "$SERVICE_SH"

# 1. extract_fg_pkg
pkg="$(printf '  topResumedActivity=ActivityRecord{9f8e7d6 u0 com.levelinfinite.sgameGlobal.midaspay/.SGameRealActivity t456}\n' | extract_fg_pkg)"
assert_eq "extract topResumedActivity hok" "com.levelinfinite.sgameGlobal.midaspay" "$pkg"

pkg="$(printf '    mResumedActivity: ActivityRecord{a1b2c3d u0 com.HoYoverse.Planet/.MainActivity t123}\n' | extract_fg_pkg)"
assert_eq "extract mResumedActivity" "com.HoYoverse.Planet" "$pkg"

pkg="$(printf '  mCurrentFocus=Window{7654321 u0 com.levelinfinite.sgameGlobal.midaspay/com.epicgames.ue4.GameActivity}\n' | extract_fg_pkg)"
assert_eq "extract mCurrentFocus hok" "com.levelinfinite.sgameGlobal.midaspay" "$pkg"

pkg="$(printf '' | extract_fg_pkg)"
assert_eq "extract empty input" "" "$pkg"

pkg="$(printf '  mCurrentFocus=Window{abcdef0 u0 NotificationShade}\n' | extract_fg_pkg)"
assert_eq "extract non-package window" "" "$pkg"

# 2. should_apply_boost <prev_active> <prev_pid> <prev_preset> <cur_active> <cur_pid> <cur_preset>
should_apply_boost 0 "" "balanced" 1 "1234" "balanced"
assert_rc "should_apply_boost fg entry 0->1" "0" "$?"

should_apply_boost 1 "100" "balanced" 1 "200" "balanced"
assert_rc "should_apply_boost pid change" "0" "$?"

should_apply_boost 1 "100" "balanced" 1 "100" "teamfight"
assert_rc "should_apply_boost preset change" "0" "$?"

should_apply_boost 1 "100" "off" 1 "100" "balanced"
assert_rc "should_apply_boost off->balanced" "0" "$?"

should_apply_boost 1 "100" "balanced" 1 "100" "balanced"
assert_rc "should_apply_boost steady state" "1" "$?"

should_apply_boost 1 "100" "balanced" 0 "" "balanced"
assert_rc "should_apply_boost cur_active=0" "1" "$?"

should_apply_boost 0 "" "balanced" 0 "" "balanced"
assert_rc "should_apply_boost inactive steady" "1" "$?"

should_apply_boost 0 "" "balanced" 1 "100" "off"
assert_rc "should_apply_boost cur_preset=off on entry" "1" "$?"

should_apply_boost 1 "100" "balanced" 1 "100" "off"
assert_rc "should_apply_boost cur_preset=off on change" "1" "$?"

should_apply_boost 0 "" "balanced" 1 "" "balanced"
assert_rc "should_apply_boost empty pid" "1" "$?"

# 3. write_state
STATE_FILE="$TMPDIR/state"
write_state "$STATE_FILE" "teamfight" "1" "4321" "16"
expected_state='PRESET=teamfight
ACTIVE=1
PID=4321
THREADS=16'
actual_state="$(cat "$STATE_FILE")"
assert_eq "write_state 4 lines" "$expected_state" "$actual_state"

# 4. read_shared_fg and hok_poll_interval
SHARED="$TMPDIR/shared_state"
printf 'PROFILE=GAME\nFG=com.levelinfinite.sgameGlobal.midaspay\nFG_TS=1700000000\n' > "$SHARED"
assert_eq "shared fg fresh" "com.levelinfinite.sgameGlobal.midaspay" "$(read_shared_fg "$SHARED" 1700000010 30)"
assert_eq "shared fg stale" "" "$(read_shared_fg "$SHARED" 1700000100 30)"
assert_eq "shared fg missing file" "" "$(read_shared_fg "$TMPDIR/nope" 1700000010 30)"
printf 'FG=\nFG_TS=1700000000\n' > "$SHARED"
assert_eq "shared fg empty package" "" "$(read_shared_fg "$SHARED" 1700000010 30)"
printf 'FG=com.levelinfinite.sgameGlobal.midaspay\nFG_TS=bogus\n' > "$SHARED"
assert_eq "shared fg bad timestamp" "" "$(read_shared_fg "$SHARED" 1700000010 30)"

# 5. A preset change must release the previous boost. Without this,
#    teamfight -> off leaves the threads at -12 and balanced leaves them there.
assert_eq "release on preset change to off" "0" "$(should_release_boost '100:teamfight' ''; printf '%s' "$?")"
assert_eq "release on preset change to balanced" "0" "$(should_release_boost '100:teamfight' '100:balanced'; printf '%s' "$?")"
assert_eq "release on pid change" "0" "$(should_release_boost '100:balanced' '200:balanced'; printf '%s' "$?")"
assert_eq "no release when steady" "1" "$(should_release_boost '100:teamfight' '100:teamfight'; printf '%s' "$?")"
assert_eq "no release without a recorded boost" "1" "$(should_release_boost '' '100:balanced'; printf '%s' "$?")"

# 6. boost_sig
assert_eq "sig pid and preset" "100:teamfight" "$(boost_sig 100 teamfight)"
assert_eq "sig empty pid" "" "$(boost_sig "" teamfight)"

assert_eq "hok poll off preset" "30" "$(hok_poll_interval on off 1 0)"
assert_eq "hok poll not installed" "60" "$(hok_poll_interval on balanced 0 0)"
assert_eq "hok poll screen off" "20" "$(hok_poll_interval off balanced 1 0)"
assert_eq "hok poll not target" "10" "$(hok_poll_interval on balanced 1 0)"
assert_eq "hok poll target" "5" "$(hok_poll_interval on balanced 1 1)"

if [ "$FAIL" -ne 0 ]; then
  printf 'FAILED: %d passed, %d failed\n' "$PASS" "$FAIL" >&2
  exit 1
fi

printf 'PASS: %d assertions\n' "$PASS"
exit 0
