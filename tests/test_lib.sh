#!/system/bin/sh
# Unit tests for common/lib.sh (POSIX / BusyBox ash)

set -u

if [ -z "${LIB_SH:-}" ]; then
  case "$0" in
    */*) LIB_SH="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)/common/lib.sh" ;;
    *)   LIB_SH="./common/lib.sh" ;;
  esac
fi

# Root on Android cannot create FIFOs under the shell-owned sticky /data/local/tmp,
# and the st_size test needs one. Use the test root when it is writable.
TEST_ROOT="${TEST_ROOT:-}"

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

assert_file() {
  label="$1"
  full_path="$2"
  expected="$3"
  if [ ! -f "$full_path" ]; then
    printf 'FAIL: %s (missing file %s)\n' "$label" "$full_path" >&2
    FAIL=$((FAIL + 1))
    return
  fi
  actual="$(cat "$full_path")"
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

assert_not_contains() {
  label="$1"
  haystack="$2"
  needle="$3"
  case "$haystack" in
    *"$needle"*)
      printf 'FAIL: %s (unexpected "%s" in "%s")\n' "$label" "$needle" "$haystack" >&2
      FAIL=$((FAIL + 1))
      ;;
    *) PASS=$((PASS + 1)) ;;
  esac
}

if [ ! -f "$LIB_SH" ]; then
  printf 'FAIL: missing %s\n' "$LIB_SH" >&2
  exit 1
fi

TMPDIR="$(mktemp -d "${TEST_ROOT:-${TMPDIR:-/tmp}}/oriole_lib.XXXXXX" 2>/dev/null || mktemp -d /data/local/tmp/oriole_lib.XXXXXX)"
trap 'rm -rf "$TMPDIR"' EXIT INT TERM

export SYSFS_ROOT="$TMPDIR"
. "$LIB_SH"

# 1. extract_fg_pkg
pkg="$(printf '  mCurrentFocus=Window{7654321 u0 com.levelinfinite.sgameGlobal.midaspay/com.epicgames.ue4.GameActivity}\n' | extract_fg_pkg)"
assert_eq "extract mCurrentFocus" "com.levelinfinite.sgameGlobal.midaspay" "$pkg"

pkg="$(printf '  mCurrentFocus=Window{abcdef0 u0 NotificationShade}\n' | extract_fg_pkg)"
assert_eq "extract non-package window" "" "$pkg"

# 2. read_sys_val
mkdir -p "$TMPDIR/nodes"
printf '42\n' > "$TMPDIR/nodes/value"
assert_eq "read_sys_val present" "42" "$(read_sys_val "$TMPDIR/nodes/value" "0")"
assert_eq "read_sys_val missing default" "0" "$(read_sys_val "$TMPDIR/nodes/nope" "0")"
assert_eq "read_sys_val missing no default" "" "$(read_sys_val "$TMPDIR/nodes/nope")"

# 3. atomic_write
assert_eq "atomic_write rc" "0" "$(atomic_write "$TMPDIR/nodes/out" "hello"; printf '%s' "$?")"
assert_eq "atomic_write content" "hello" "$(cat "$TMPDIR/nodes/out")"

# 4. log_append trims to 200 lines
LOG="$TMPDIR/log.txt"
i=1
while [ "$i" -le 205 ]; do
  log_append "$LOG" "line$i"
  i=$((i + 1))
done
assert_eq "log_append trims to 200" "200" "$(wc -l < "$LOG" | tr -d ' ')"
assert_contains "log_append keeps newest" "$(tail -n 1 "$LOG")" "line205"

# 5. pid_alive
printf '%s\n' "$$" > "$TMPDIR/alive.pid"
pid_alive "$TMPDIR/alive.pid"
assert_eq "pid_alive running" "0" "$?"
printf '999999\n' > "$TMPDIR/dead.pid"
pid_alive "$TMPDIR/dead.pid"
assert_eq "pid_alive dead" "1" "$?"
pid_alive "$TMPDIR/missing.pid"
assert_eq "pid_alive missing file" "1" "$?"

# 6. screen_state_from
assert_eq "screen prop 2 on" "on" "$(screen_state_from 2 "")"
assert_eq "screen prop 5 on" "on" "$(screen_state_from 5 "")"
assert_eq "screen prop 6 on" "on" "$(screen_state_from 6 "")"
assert_eq "screen prop 1 off" "off" "$(screen_state_from 1 500)"
assert_eq "screen prop 3 off" "off" "$(screen_state_from 3 500)"
assert_eq "screen prop 4 off" "off" "$(screen_state_from 4 500)"
assert_eq "screen prop 0 falls to brightness" "off" "$(screen_state_from 0 0)"
assert_eq "screen prop 0 brightness on" "on" "$(screen_state_from 0 120)"
assert_eq "screen empty brightness on" "on" "$(screen_state_from "" 120)"
assert_eq "screen empty brightness 0" "off" "$(screen_state_from "" 0)"
assert_eq "screen both empty unknown" "unknown" "$(screen_state_from "" "")"
assert_eq "screen prop garbage brightness on" "on" "$(screen_state_from bogus 120)"

# 7. poll_interval
assert_eq "poll off" "20" "$(poll_interval off auto 0)"
assert_eq "poll off ignores game" "20" "$(poll_interval off auto 1)"
assert_eq "poll game mode manual" "5" "$(poll_interval on game 0)"
assert_eq "poll daily mode manual" "20" "$(poll_interval on daily 0)"
assert_eq "poll auto game" "5" "$(poll_interval on auto 1)"
assert_eq "poll auto non-game" "10" "$(poll_interval on auto 0)"
assert_eq "poll unknown screen treated on" "10" "$(poll_interval unknown auto 0)"
assert_eq "poll unknown mode falls to auto" "10" "$(poll_interval on bogus 0)"

# 8. normalize_temp
assert_eq "temp millidegrees unchanged" "43500" "$(normalize_temp 43500)"
assert_eq "temp celsius scaled" "43000" "$(normalize_temp 43)"
assert_eq "temp 199 scaled" "199000" "$(normalize_temp 199)"
assert_eq "temp 200 not scaled" "200" "$(normalize_temp 200)"
assert_eq "temp zero unchanged" "0" "$(normalize_temp 0)"
assert_eq "temp negative unchanged" "-5000" "$(normalize_temp -5000)"
assert_eq "temp empty unchanged" "" "$(normalize_temp "")"
assert_eq "temp garbage unchanged" "abc" "$(normalize_temp abc)"

# 9. find_thermal_zone
mk_zone() {
  mkdir -p "$TMPDIR/sys/class/thermal/thermal_zone$1"
  printf '%s\n' "$2" > "$TMPDIR/sys/class/thermal/thermal_zone$1/type"
  printf '30000\n' > "$TMPDIR/sys/class/thermal/thermal_zone$1/temp"
}
reset_zones() { rm -rf "$TMPDIR/sys/class/thermal"; mkdir -p "$TMPDIR/sys/class/thermal"; }

reset_zones
mk_zone 0 "soc_therm"
mk_zone 1 "quiet_therm"
assert_eq "zone exact quiet_therm" "$TMPDIR/sys/class/thermal/thermal_zone1" "$(find_thermal_zone "$TMPDIR")"

reset_zones
mk_zone 0 "soc_therm"
mk_zone 2 "quiet_therm_adc"
assert_eq "zone substring quiet" "$TMPDIR/sys/class/thermal/thermal_zone2" "$(find_thermal_zone "$TMPDIR")"

reset_zones
mk_zone 3 "skin_therm"
assert_eq "zone substring skin" "$TMPDIR/sys/class/thermal/thermal_zone3" "$(find_thermal_zone "$TMPDIR")"

reset_zones
mk_zone 17 "unknown_therm"
assert_eq "zone index 17 fallback" "$TMPDIR/sys/class/thermal/thermal_zone17" "$(find_thermal_zone "$TMPDIR")"

reset_zones
mk_zone 0 "soc_therm"
assert_eq "zone none found" "" "$(find_thermal_zone "$TMPDIR")"

# 10. watchdog pidfile and stop marker
printf '%s\n' "$$" > "$TMPDIR/wd.pid"
pid_alive "$TMPDIR/wd.pid"
assert_eq "watchdog target alive" "0" "$?"
: > "$TMPDIR/wd.stop"
assert_eq "watchdog stop marker detected" "0" "$([ -f "$TMPDIR/wd.stop" ]; printf '%s' "$?")"

# 10. mksh sizes its read buffer from st_size. A node reporting st_size=0 would
#     truncate to one character, so the helper must use head, not read.
#     procfs cannot be read as the shell user under SELinux, so simulate it with
#     a FIFO: st_size is 0 and reading still works.
if mkfifo "$TMPDIR/size0" 2>/dev/null; then
  ( printf '60\n' > "$TMPDIR/size0" & ) 2>/dev/null
  assert_eq "read_sys_val st_size=0 full value" "60" "$(read_sys_val "$TMPDIR/size0" "")"
fi

# 11. A st_size=0 node must not be recorded truncated
if [ -p "$TMPDIR/size0" ] || mkfifo "$TMPDIR/size0b" 2>/dev/null; then
  _fifo="$TMPDIR/size0"
  [ -p "$_fifo" ] || _fifo="$TMPDIR/size0b"
  export BACKUP_FILE="$TMPDIR/cfg/proc_backup.conf"
  mkdir -p "$TMPDIR/cfg"
  : > "$BACKUP_FILE"
  . "$(CDPATH='' cd -- "$(dirname -- "$LIB_SH")" && pwd)/backup.sh"
  ( printf '20\n' > "$_fifo" & ) 2>/dev/null
  bk_save "$_fifo"
  assert_contains "bk_save st_size=0 full value" "$(cat "$BACKUP_FILE")" "$_fifo|20"
fi

if [ "$FAIL" -ne 0 ]; then
  printf 'FAILED: %d passed, %d failed\n' "$PASS" "$FAIL" >&2
  exit 1
fi

printf 'PASS: %d assertions\n' "$PASS"
exit 0
