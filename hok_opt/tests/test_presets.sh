#!/system/bin/sh
# Unit tests for hok_opt/common/presets.sh (POSIX / BusyBox ash)

set -u

if [ -z "${PRESETS_SH:-}" ]; then
  case "$0" in
    */*) PRESETS_SH="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)/common/presets.sh" ;;
    *)   PRESETS_SH="./common/presets.sh" ;;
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

if [ ! -f "$PRESETS_SH" ]; then
  printf 'FAIL: missing %s\n' "$PRESETS_SH" >&2
  exit 1
fi

TMPDIR="$(mktemp -d "${TMPDIR:-/tmp}/hok_presets.XXXXXX" 2>/dev/null || mktemp -d /data/local/tmp/hok_presets.XXXXXX)"
trap 'rm -rf "$TMPDIR"' EXIT INT TERM

mkdir -p "$TMPDIR/bin" "$TMPDIR/cfg" "$TMPDIR/state" "$TMPDIR/proc"

cat > "$TMPDIR/bin/cmd" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$TMPDIR/state/cmd.log"
if [ "\$1 \$2" = "package resolve-activity" ]; then
  printf 'com.google.android.apps.nexuslauncher/.NexusLauncherActivity\n'
fi
exit 0
EOF
chmod 0755 "$TMPDIR/bin/cmd"

cat > "$TMPDIR/bin/dumpsys" <<EOF
#!/bin/sh
mode="missing"
if [ -f "$TMPDIR/state/dumpsys_mode" ]; then
  mode="\$(cat "$TMPDIR/state/dumpsys_mode")"
fi
case "\$mode" in
  missing)
    printf 'Unable to find package: com.levelinfinite.sgameGlobal.midaspay\n'
    ;;
  speed)
    printf '  Package [com.levelinfinite.sgameGlobal.midaspay] (1234567):\n'
    printf '    versionCode=123 minSdk=24 targetSdk=33\n'
    printf '      arm64: [status=speed] [reason=cmdline]\n'
    ;;
  speed-profile)
    printf '  Package [com.levelinfinite.sgameGlobal.midaspay] (1234567):\n'
    printf '    versionCode=123 minSdk=24 targetSdk=33\n'
    printf '      arm64: [status=speed-profile] [reason=bg-dexopt]\n'
    ;;
  speed-v2)
    printf '  Package [com.levelinfinite.sgameGlobal.midaspay] (1234567):\n'
    printf '    versionCode=456 minSdk=24 targetSdk=33\n'
    printf '      arm64: [status=speed] [reason=cmdline]\n'
    ;;
esac
exit 0
EOF
chmod 0755 "$TMPDIR/bin/dumpsys"

cat > "$TMPDIR/bin/renice" <<EOF
#!/bin/sh
printf 'rel:%s\n' "\$*" >> "$TMPDIR/state/renice.log"
exit 0
EOF
chmod 0755 "$TMPDIR/bin/renice"

cat > "$TMPDIR/bin/busybox" <<EOF
#!/bin/sh
if [ "\$1" = "renice" ]; then
  shift
  printf 'abs:%s\n' "\$*" >> "$TMPDIR/state/renice.log"
fi
exit 0
EOF
chmod 0755 "$TMPDIR/bin/busybox"

cat > "$TMPDIR/bin/ionice" <<EOF
#!/bin/sh
if [ "\$1" = "-p" ]; then
  p="\${2:-}"
  if [ -f "$TMPDIR/state/ioclass_\$p" ]; then
    cat "$TMPDIR/state/ioclass_\$p"
  else
    printf 'none\n'
  fi
  exit 0
fi
printf '%s\n' "\$*" >> "$TMPDIR/state/ionice.log"
exit 0
EOF
chmod 0755 "$TMPDIR/bin/ionice"

cat > "$TMPDIR/bin/ps" <<EOF
#!/bin/sh
if [ "\$1" = "-o" ] && [ "\$2" = "ni=" ]; then
  pid="\${4:-}"
  if [ -f "$TMPDIR/state/nice_\$pid" ]; then
    cat "$TMPDIR/state/nice_\$pid"
  elif [ -f "$TMPDIR/state/nice_default" ]; then
    cat "$TMPDIR/state/nice_default"
  else
    printf '  0\n'
  fi
  exit 0
fi
if [ "\$1" = "-A" ]; then
  printf 'com.levelinfinite.sgameGlobal.midaspay\n'
  printf 'com.HoYoverse.Planet\n'
  printf 'com.google.android.inputmethod.latin\n'
  printf 'com.google.android.apps.nexuslauncher\n'
  printf 'com.discord\n'
  printf 'com.spotify.music\n'
  exit 0
fi
exit 0
EOF
chmod 0755 "$TMPDIR/bin/ps"

cat > "$TMPDIR/bin/pm" <<EOF
#!/bin/sh
if [ "\$1" = "list" ] && [ "\$2" = "packages" ]; then
  printf 'package:com.levelinfinite.sgameGlobal.midaspay\n'
  printf 'package:com.HoYoverse.Planet\n'
  printf 'package:com.google.android.inputmethod.latin\n'
  printf 'package:com.google.android.apps.nexuslauncher\n'
  printf 'package:com.discord\n'
  printf 'package:com.spotify.music\n'
  printf 'package:com.not.running.app\n'
fi
exit 0
EOF
chmod 0755 "$TMPDIR/bin/pm"

cat > "$TMPDIR/bin/settings" <<EOF
#!/bin/sh
if [ "\$1 \$2 \$3" = "get secure default_input_method" ]; then
  printf 'com.google.android.inputmethod.latin/com.android.inputmethod.latin.LatinIME\n'
fi
exit 0
EOF
chmod 0755 "$TMPDIR/bin/settings"

cat > "$TMPDIR/bin/am" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$TMPDIR/state/am.log"
exit 0
EOF
chmod 0755 "$TMPDIR/bin/am"

export PATH="$TMPDIR/bin:$PATH"
export CONFIG_DIR="$TMPDIR/cfg"
export PROC_ROOT="$TMPDIR/proc"
export BUSYBOX_BIN="$TMPDIR/bin/busybox"
export RENICE_BIN="$TMPDIR/bin/renice"
export IONICE_BIN="$TMPDIR/bin/ionice"
export PS_BIN="$TMPDIR/bin/ps"

# shellcheck source=/dev/null
. "$PRESETS_SH"

reset_logs() {
  : > "$TMPDIR/state/cmd.log"
  : > "$TMPDIR/state/renice.log"
  : > "$TMPDIR/state/ionice.log"
  : > "$TMPDIR/state/am.log"
}

# 1. read_preset defaults to balanced when missing, empty, whitespace+CRLF, or invalid
rm -f "$CONFIG_DIR/preset"
assert_eq "read_preset missing" "balanced" "$(read_preset)"

: > "$CONFIG_DIR/preset"
assert_eq "read_preset empty" "balanced" "$(read_preset)"

printf '  teamfight \r\n' > "$CONFIG_DIR/preset"
assert_eq "read_preset whitespace+CRLF" "teamfight" "$(read_preset)"

printf 'off\n' > "$CONFIG_DIR/preset"
assert_eq "read_preset off" "off" "$(read_preset)"

printf 'bogus\n' > "$CONFIG_DIR/preset"
assert_eq "read_preset invalid" "balanced" "$(read_preset)"

# 2. next_preset cycle
assert_eq "next balanced" "teamfight" "$(next_preset balanced)"
assert_eq "next teamfight" "off" "$(next_preset teamfight)"
assert_eq "next off" "balanced" "$(next_preset off)"
assert_eq "next invalid" "teamfight" "$(next_preset unknown)"

# 3. ensure_aot_speed skips when package is missing
reset_logs
rm -f "$CONFIG_DIR/compiled_version"
printf 'missing\n' > "$TMPDIR/state/dumpsys_mode"
ensure_aot_speed
assert_eq "aot missing rc" "0" "$?"
assert_file "aot missing no cmd" "$TMPDIR/state/cmd.log" ""

# 4. ensure_aot_speed skips when compiled_version matches AND status=speed
reset_logs
printf 'speed\n' > "$TMPDIR/state/dumpsys_mode"
printf '123\n' > "$CONFIG_DIR/compiled_version"
ensure_aot_speed
assert_eq "aot already speed rc" "0" "$?"
assert_file "aot already speed no cmd" "$TMPDIR/state/cmd.log" ""

# 5a. ensure_aot_speed runs compile when status=speed-profile
reset_logs
printf 'speed-profile\n' > "$TMPDIR/state/dumpsys_mode"
printf '123\n' > "$CONFIG_DIR/compiled_version"
ensure_aot_speed
assert_eq "aot speed-profile rc" "0" "$?"
assert_file "aot speed-profile cmd" "$TMPDIR/state/cmd.log" "package compile -m speed -f com.levelinfinite.sgameGlobal.midaspay"
assert_file "aot speed-profile version" "$CONFIG_DIR/compiled_version" "123"

# 5b. ensure_aot_speed runs compile when versionCode changed even if status=speed
reset_logs
printf 'speed-v2\n' > "$TMPDIR/state/dumpsys_mode"
printf '123\n' > "$CONFIG_DIR/compiled_version"
ensure_aot_speed
assert_eq "aot version changed rc" "0" "$?"
assert_file "aot version changed cmd" "$TMPDIR/state/cmd.log" "package compile -m speed -f com.levelinfinite.sgameGlobal.midaspay"
assert_file "aot version changed saved" "$CONFIG_DIR/compiled_version" "456"

# 5c. ensure_aot_speed force runs compile even if version and status match
reset_logs
printf 'speed\n' > "$TMPDIR/state/dumpsys_mode"
printf '123\n' > "$CONFIG_DIR/compiled_version"
ensure_aot_speed force
assert_eq "aot force rc" "0" "$?"
assert_file "aot force cmd" "$TMPDIR/state/cmd.log" "package compile -m speed -f com.levelinfinite.sgameGlobal.midaspay"

# 6. set_abs_nice relative vs absolute
reset_logs
OLD_BUSYBOX="$BUSYBOX_BIN"
BUSYBOX_BIN="$TMPDIR/bin/nonexistent_busybox"
printf '0\n' > "$TMPDIR/state/nice_1001"
set_abs_nice 1001 -10
assert_file "set_abs_nice rel from 0" "$TMPDIR/state/renice.log" "rel:-n -10 -p 1001"

reset_logs
printf -- '-10\n' > "$TMPDIR/state/nice_1001"
set_abs_nice 1001 -10
assert_file "set_abs_nice rel delta 0 skipped" "$TMPDIR/state/renice.log" ""

reset_logs
printf -- '-4\n' > "$TMPDIR/state/nice_1001"
set_abs_nice 1001 -12
assert_file "set_abs_nice rel from -4 to -12" "$TMPDIR/state/renice.log" "rel:-n -8 -p 1001"

BUSYBOX_BIN="$OLD_BUSYBOX"
reset_logs
set_abs_nice 1001 -10
assert_file "set_abs_nice abs busybox" "$TMPDIR/state/renice.log" "abs:-10 -p 1001"

# Setup mock /proc/4242/task/*/comm
mkdir -p \
  "$PROC_ROOT/4242/task/4242" \
  "$PROC_ROOT/4242/task/4243" \
  "$PROC_ROOT/4242/task/4244" \
  "$PROC_ROOT/4242/task/4245" \
  "$PROC_ROOT/4242/task/4246" \
  "$PROC_ROOT/4242/task/4247" \
  "$PROC_ROOT/4242/task/4248" \
  "$PROC_ROOT/4242/task/4249" \
  "$PROC_ROOT/4242/task/4250"

printf 'UnityMain\n'       > "$PROC_ROOT/4242/task/4242/comm"
printf 'UnityGfxDeviceW\n' > "$PROC_ROOT/4242/task/4243/comm"
printf 'RenderThread\n'    > "$PROC_ROOT/4242/task/4244/comm"
printf 'mali-cmar-backe\n' > "$PROC_ROOT/4242/task/4245/comm"
printf 'AudioThread\n'     > "$PROC_ROOT/4242/task/4246/comm"
printf 'bd_tracker_n:45\n' > "$PROC_ROOT/4242/task/4247/comm"
printf 'INTLreport-b19\n'  > "$PROC_ROOT/4242/task/4248/comm"
printf 'APM-TickThread\n'  > "$PROC_ROOT/4242/task/4249/comm"
printf 'Firebase Backgr\n' > "$PROC_ROOT/4242/task/4250/comm"

# 7. boost_process balanced: main PID only (-10) + ionice
reset_logs
boost_process 4242 balanced
assert_eq "boost balanced rc" "0" "$?"
assert_file "boost balanced renice" "$TMPDIR/state/renice.log" "abs:-10 -p 4242"
assert_file "boost balanced ionice" "$TMPDIR/state/ionice.log" "-c 2 -n 0 -p 4242"

# 8. boost_process teamfight: main PID (-10) + ionice + critical threads (-12), ignore trackers
reset_logs
boost_process 4242 teamfight
assert_eq "boost teamfight rc" "0" "$?"
renice_out="$(cat "$TMPDIR/state/renice.log")"
assert_contains "teamfight main pid" "$renice_out" "abs:-10 -p 4242"
assert_contains "teamfight UnityMain" "$renice_out" "abs:-12 -p 4242"
assert_contains "teamfight UnityGfxDeviceW" "$renice_out" "abs:-12 -p 4243"
assert_contains "teamfight RenderThread" "$renice_out" "abs:-12 -p 4244"
assert_contains "teamfight mali-cmar-backe" "$renice_out" "abs:-12 -p 4245"
assert_contains "teamfight AudioThread" "$renice_out" "abs:-12 -p 4246"
assert_not_contains "teamfight skip bd_tracker" "$renice_out" "4247"
assert_not_contains "teamfight skip INTLreport" "$renice_out" "4248"
assert_not_contains "teamfight skip APM" "$renice_out" "4249"
assert_not_contains "teamfight skip Firebase" "$renice_out" "4250"
assert_file "boost teamfight ionice" "$TMPDIR/state/ionice.log" "-c 2 -n 0 -p 4242"

# 9. boost_process off & empty pid: no-op
reset_logs
boost_process 4242 off
assert_eq "boost off rc" "0" "$?"
assert_file "boost off no renice" "$TMPDIR/state/renice.log" ""
assert_file "boost off no ionice" "$TMPDIR/state/ionice.log" ""

boost_process "" balanced
assert_eq "boost empty pid rc" "0" "$?"
assert_file "boost empty pid no renice" "$TMPDIR/state/renice.log" ""

# 10. trim_bg_apps: trims running 3rd-party apps, skips HoK, Petit Planet, IME, Launcher, and non-running apps
reset_logs
trim_bg_apps
assert_eq "trim_bg_apps rc" "0" "$?"
am_out="$(cat "$TMPDIR/state/am.log")"
assert_contains "trim discord" "$am_out" "send-trim-memory com.discord RUNNING_CRITICAL"
assert_contains "trim spotify" "$am_out" "send-trim-memory com.spotify.music RUNNING_CRITICAL"
assert_not_contains "skip HoK" "$am_out" "com.levelinfinite.sgameGlobal.midaspay"
assert_not_contains "skip Petit Planet" "$am_out" "com.HoYoverse.Planet"
assert_not_contains "skip IME" "$am_out" "com.google.android.inputmethod.latin"
assert_not_contains "skip Launcher" "$am_out" "com.google.android.apps.nexuslauncher"
assert_not_contains "skip not running" "$am_out" "com.not.running.app"

# restore_boost resets only the values the module set
mkdir -p "$PROC_ROOT/500/task/500" "$PROC_ROOT/500/task/501" "$PROC_ROOT/500/task/502"
printf 'binder\n'    > "$PROC_ROOT/500/task/500/comm"
printf 'UnityMain\n' > "$PROC_ROOT/500/task/501/comm"
printf 'bd_tracker\n' > "$PROC_ROOT/500/task/502/comm"
printf '  -10\n' > "$TMPDIR/state/nice_500"
printf '  -12\n' > "$TMPDIR/state/nice_501"
printf '  -12\n' > "$TMPDIR/state/nice_502"
printf '2\n' > "$TMPDIR/state/ioclass_500"
reset_logs
restore_boost 500
assert_contains "restore main pid to 0" "$(cat "$TMPDIR/state/renice.log")" "abs:0 -p 500"
assert_contains "restore critical thread to 0" "$(cat "$TMPDIR/state/renice.log")" "abs:0 -p 501"
assert_not_contains "restore leaves non-critical thread" "$(cat "$TMPDIR/state/renice.log")" " -p 502"
assert_contains "restore ionice class 0" "$(cat "$TMPDIR/state/ionice.log")" "-c 0 -n 0 -p 500"

# a value the module did not set is left alone
printf '  -5\n' > "$TMPDIR/state/nice_500"
printf '  -12\n' > "$TMPDIR/state/nice_501"
reset_logs
restore_boost 500
assert_not_contains "restore skips changed main nice" "$(cat "$TMPDIR/state/renice.log")" "-p 500"
assert_contains "restore still resets thread" "$(cat "$TMPDIR/state/renice.log")" "abs:0 -p 501"

# ionice is left alone when it is not the class this module sets
printf 'none\n' > "$TMPDIR/state/ioclass_500"
reset_logs
restore_boost 500
assert_file "restore skips ionice when not class 2" "$TMPDIR/state/ionice.log" ""

# toybox prints "Best-effort: prio 4"; the class match must be case-insensitive
printf '  -10\n' > "$TMPDIR/state/nice_500"
printf 'Best-effort: prio 4\n' > "$TMPDIR/state/ioclass_500"
reset_logs
restore_boost 500
assert_contains "restore ionice from toybox format" "$(cat "$TMPDIR/state/ionice.log")" "-c 0 -n 0 -p 500"

# "None" is not the class this module sets
printf 'None\n' > "$TMPDIR/state/ioclass_500"
reset_logs
restore_boost 500
assert_file "restore skips ionice when none" "$TMPDIR/state/ionice.log" ""

# boost_process off restores instead of boosting
printf '  -10\n' > "$TMPDIR/state/nice_500"
printf '2\n' > "$TMPDIR/state/ioclass_500"
reset_logs
boost_process 500 off
assert_contains "boost off releases nice" "$(cat "$TMPDIR/state/renice.log")" "abs:0 -p 500"
assert_not_contains "boost off does not boost" "$(cat "$TMPDIR/state/renice.log")" "abs:-10"

if [ "$FAIL" -ne 0 ]; then
  printf 'FAILED: %d assertions failed (%d passed)\n' "$FAIL" "$PASS" >&2
  exit 1
fi

printf 'PASS: %d assertions\n' "$PASS"
exit 0
