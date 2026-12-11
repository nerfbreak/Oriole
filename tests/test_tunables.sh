#!/system/bin/sh
# Unit tests for common/tunables.sh (POSIX / BusyBox ash)

set -u

if [ -z "${TUNABLES_SH:-}" ]; then
  case "$0" in
    */*) TUNABLES_SH="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)/common/tunables.sh" ;;
    *)   TUNABLES_SH="./common/tunables.sh" ;;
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
  rel_path="$2"
  expected="$3"
  full_path="$TMPDIR/$rel_path"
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

if [ ! -f "$TUNABLES_SH" ]; then
  printf 'FAIL: missing %s\n' "$TUNABLES_SH" >&2
  exit 1
fi

TMPDIR="$(mktemp -d "${TMPDIR:-/tmp}/oriole_tunables.XXXXXX" 2>/dev/null || mktemp -d /data/local/tmp/oriole_tunables.XXXXXX)"
trap 'rm -rf "$TMPDIR"' EXIT INT TERM

ALL_NODES="
dev/cpuctl/top-app/cpu.uclamp.latency_sensitive
dev/cpuctl/top-app/cpu.uclamp.min
dev/cpuctl/background/cpu.uclamp.max
sys/devices/system/cpu/cpufreq/policy0/sched_pixel/down_rate_limit_us
sys/devices/system/cpu/cpufreq/policy0/sched_pixel/limit_frequency
sys/devices/system/cpu/cpufreq/policy4/sched_pixel/down_rate_limit_us
sys/devices/system/cpu/cpufreq/policy4/sched_pixel/limit_frequency
sys/devices/system/cpu/cpufreq/policy6/sched_pixel/down_rate_limit_us
sys/devices/system/cpu/cpufreq/policy6/sched_pixel/limit_frequency
sys/devices/platform/1c500000.mali/scaling_min_freq
sys/devices/platform/1c500000.mali/scaling_max_freq
sys/devices/platform/1c500000.mali/dvfs_period
sys/devices/platform/1c500000.mali/power_policy
sys/block/sda/queue/scheduler
proc/sys/vm/swappiness
"

for rel in $ALL_NODES; do
  mkdir -p "$TMPDIR/$(dirname "$rel")"
  : > "$TMPDIR/$rel"
done

export SYSFS_ROOT="$TMPDIR"
export CONFIG_DIR="$TMPDIR/cfg"
export BACKUP_FILE="$TMPDIR/cfg/backup.conf"
mkdir -p "$TMPDIR/cfg"
mkdir -p "$TMPDIR/sys/class/thermal/thermal_zone1"
printf 'quiet_therm\n' > "$TMPDIR/sys/class/thermal/thermal_zone1/type"
printf '30000\n' > "$TMPDIR/sys/class/thermal/thermal_zone1/temp"
. "$TUNABLES_SH"

# 1. GAME profile
apply_game_profile
assert_file "game top-app latency_sensitive" "dev/cpuctl/top-app/cpu.uclamp.latency_sensitive" "1"
assert_file "game top-app uclamp.min" "dev/cpuctl/top-app/cpu.uclamp.min" "15.00"
assert_file "game background uclamp.max" "dev/cpuctl/background/cpu.uclamp.max" "50.00"
assert_file "game policy0 down_rate_limit_us" "sys/devices/system/cpu/cpufreq/policy0/sched_pixel/down_rate_limit_us" "5000"
assert_file "game policy0 limit_frequency" "sys/devices/system/cpu/cpufreq/policy0/sched_pixel/limit_frequency" "1598000"
assert_file "game policy4 down_rate_limit_us" "sys/devices/system/cpu/cpufreq/policy4/sched_pixel/down_rate_limit_us" "10000"
assert_file "game policy4 limit_frequency" "sys/devices/system/cpu/cpufreq/policy4/sched_pixel/limit_frequency" "1999000"
assert_file "game policy6 down_rate_limit_us" "sys/devices/system/cpu/cpufreq/policy6/sched_pixel/down_rate_limit_us" "10000"
assert_file "game policy6 limit_frequency" "sys/devices/system/cpu/cpufreq/policy6/sched_pixel/limit_frequency" "2401000"
assert_file "game mali scaling_min_freq" "sys/devices/platform/1c500000.mali/scaling_min_freq" "302000"
assert_file "game mali scaling_max_freq" "sys/devices/platform/1c500000.mali/scaling_max_freq" "848000"
assert_file "game mali dvfs_period" "sys/devices/platform/1c500000.mali/dvfs_period" "10"
assert_file "game mali power_policy" "sys/devices/platform/1c500000.mali/power_policy" "adaptive"
assert_file "game io scheduler" "sys/block/sda/queue/scheduler" "kyber"
assert_file "game vm swappiness" "proc/sys/vm/swappiness" "40"

# 2. Thermal guard engage (>= 43000)
res="$(apply_thermal_guard 43500 0)"
assert_eq "thermal 43500->1" "1" "$res"
assert_file "thermal engage policy6" "sys/devices/system/cpu/cpufreq/policy6/sched_pixel/limit_frequency" "2188000"
assert_file "thermal engage mali" "sys/devices/platform/1c500000.mali/scaling_max_freq" "701000"

# 3. Thermal guard hysteresis (40000..42999 keeps throttled state)
res="$(apply_thermal_guard 41500 1)"
assert_eq "thermal 41500 hysteresis->1" "1" "$res"
assert_file "thermal hysteresis policy6" "sys/devices/system/cpu/cpufreq/policy6/sched_pixel/limit_frequency" "2188000"
assert_file "thermal hysteresis mali" "sys/devices/platform/1c500000.mali/scaling_max_freq" "701000"

res="$(apply_thermal_guard 40000 1)"
assert_eq "thermal 40000 boundary->1" "1" "$res"

# 4. Thermal guard release (< 40000)
res="$(apply_thermal_guard 39500 1)"
assert_eq "thermal 39500->0" "0" "$res"
assert_file "thermal release policy6" "sys/devices/system/cpu/cpufreq/policy6/sched_pixel/limit_frequency" "2401000"
assert_file "thermal release mali" "sys/devices/platform/1c500000.mali/scaling_max_freq" "848000"

# 5. Thermal guard boundary engage at exact 43000 and idempotency when already throttled
res="$(apply_thermal_guard 43000 0)"
assert_eq "thermal 43000 boundary->1" "1" "$res"
assert_file "thermal 43000 policy6" "sys/devices/system/cpu/cpufreq/policy6/sched_pixel/limit_frequency" "2188000"

printf 'sentinel\n' > "$TMPDIR/sys/devices/system/cpu/cpufreq/policy6/sched_pixel/limit_frequency"
res="$(apply_thermal_guard 44000 1)"
assert_eq "thermal already throttled->1" "1" "$res"
assert_file "thermal already throttled skips write" "sys/devices/system/cpu/cpufreq/policy6/sched_pixel/limit_frequency" "sentinel"

# 6. DAILY profile
apply_daily_profile
assert_file "daily top-app latency_sensitive" "dev/cpuctl/top-app/cpu.uclamp.latency_sensitive" "0"
assert_file "daily top-app uclamp.min" "dev/cpuctl/top-app/cpu.uclamp.min" "0.00"
assert_file "daily background uclamp.max" "dev/cpuctl/background/cpu.uclamp.max" "max"
assert_file "daily policy0 down_rate_limit_us" "sys/devices/system/cpu/cpufreq/policy0/sched_pixel/down_rate_limit_us" "5000"
assert_file "daily policy0 limit_frequency" "sys/devices/system/cpu/cpufreq/policy0/sched_pixel/limit_frequency" "1401000"
assert_file "daily policy4 down_rate_limit_us" "sys/devices/system/cpu/cpufreq/policy4/sched_pixel/down_rate_limit_us" "20000"
assert_file "daily policy4 limit_frequency" "sys/devices/system/cpu/cpufreq/policy4/sched_pixel/limit_frequency" "1836000"
assert_file "daily policy6 down_rate_limit_us" "sys/devices/system/cpu/cpufreq/policy6/sched_pixel/down_rate_limit_us" "20000"
assert_file "daily policy6 limit_frequency" "sys/devices/system/cpu/cpufreq/policy6/sched_pixel/limit_frequency" "2507000"
assert_file "daily mali scaling_min_freq" "sys/devices/platform/1c500000.mali/scaling_min_freq" "151000"
assert_file "daily mali scaling_max_freq" "sys/devices/platform/1c500000.mali/scaling_max_freq" "848000"
assert_file "daily mali dvfs_period" "sys/devices/platform/1c500000.mali/dvfs_period" "20"
assert_file "daily mali power_policy" "sys/devices/platform/1c500000.mali/power_policy" "adaptive"
assert_file "daily io scheduler" "sys/block/sda/queue/scheduler" "mq-deadline"
assert_file "daily vm swappiness" "proc/sys/vm/swappiness" "60"

# 7. Missing node resilience
w "$TMPDIR/does/not/exist" "999"
assert_eq "w missing node exit 0" "0" "$?"
if [ -e "$TMPDIR/does/not/exist" ]; then
  printf 'FAIL: w created nonexistent file\n' >&2
  FAIL=$((FAIL + 1))
else
  PASS=$((PASS + 1))
fi

rm -f "$TMPDIR/sys/block/sda/queue/scheduler"
apply_game_profile
assert_eq "apply_game_profile with missing scheduler exit 0" "0" "$?"
assert_file "apply_game_profile still writes remaining nodes" "proc/sys/vm/swappiness" "40"

# 8. Backup records originals before the first write
: > "$TMPDIR/cfg/backup.conf"
apply_game_profile
assert_contains "backup records uclamp.min" "$(cat "$TMPDIR/cfg/backup.conf")" "dev/cpuctl/top-app/cpu.uclamp.min|"
assert_contains "backup records policy6 freq" "$(cat "$TMPDIR/cfg/backup.conf")" "sys/devices/system/cpu/cpufreq/policy6/sched_pixel/limit_frequency|"

# 9. Celsius input is normalised
res="$(apply_thermal_guard 43 0)"
assert_eq "thermal celsius 43->1" "1" "$res"
assert_file "thermal celsius engages" "sys/devices/system/cpu/cpufreq/policy6/sched_pixel/limit_frequency" "2188000"
res="$(apply_thermal_guard 39 1)"
assert_eq "thermal celsius 39->0" "0" "$res"

# 10. Guard is inert when no thermal zone exists
THERMAL_NODE=""
mv "$TMPDIR/sys/class/thermal" "$TMPDIR/sys/class/thermal.off"
res="$(apply_thermal_guard 44000 0)"
assert_eq "thermal no zone returns throttled unchanged" "0" "$res"
mv "$TMPDIR/sys/class/thermal.off" "$TMPDIR/sys/class/thermal"

if [ "$FAIL" -ne 0 ]; then
  printf 'FAILED: %d passed, %d failed\n' "$PASS" "$FAIL" >&2
  exit 1
fi

printf 'PASS: %d assertions\n' "$PASS"
exit 0
