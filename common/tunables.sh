#!/system/bin/sh
# Sysfs and thermal tuning helpers for Oriole (Tensor GS101).
# POSIX / BusyBox ash compatible. Set SYSFS_ROOT for test mocking.

# Resolve this file's directory so the shared helpers load whether the module
# sources us by absolute path, by relative path, or from MODDIR.
case "$0" in
  */*) _tu_dir="${0%/*}" ;;
  *)   _tu_dir="." ;;
esac
_tu_dir="${TUNABLES_DIR:-${MODDIR:-$_tu_dir}}"
# A test harness sources us as tests/../common/tunables.sh, so $0 points at the
# test directory. Step up one level when the helpers are not beside us.
if [ ! -f "$_tu_dir/common/lib.sh" ] && [ -f "$_tu_dir/../common/lib.sh" ]; then
  _tu_dir="$_tu_dir/.."
fi
if [ -f "$_tu_dir/common/lib.sh" ]; then
  . "$_tu_dir/common/lib.sh"
elif [ -f "$_tu_dir/lib.sh" ]; then
  . "$_tu_dir/lib.sh"
fi
if [ -f "$_tu_dir/common/backup.sh" ]; then
  . "$_tu_dir/common/backup.sh"
elif [ -f "$_tu_dir/backup.sh" ]; then
  . "$_tu_dir/backup.sh"
fi

# Write a node. Silent when the node is absent or read-only: not every kernel
# exposes every tunable, and a missing node must not abort the profile.
w() {
  [ -w "$1" ] || return 0
  bk_save "$1"
  printf '%s\n' "$2" > "$1" 2>/dev/null || return 0
}

_tune_uclamp() {
  _r="${SYSFS_ROOT:-}"
  _r="${_r%/}"
  w "$_r/dev/cpuctl/top-app/cpu.uclamp.latency_sensitive" "$1"
  w "$_r/dev/cpuctl/top-app/cpu.uclamp.min" "$2"
  w "$_r/dev/cpuctl/background/cpu.uclamp.max" "$3"
}

_tune_policy() {
  _r="${SYSFS_ROOT:-}"
  _p="${_r%/}/sys/devices/system/cpu/cpufreq/policy$1/sched_pixel"
  w "$_p/down_rate_limit_us" "$2"
  w "$_p/limit_frequency" "$3"
}

_tune_mali() {
  _r="${SYSFS_ROOT:-}"
  _m="${_r%/}/sys/devices/platform/1c500000.mali"
  w "$_m/scaling_min_freq" "$1"
  w "$_m/scaling_max_freq" "$2"
  w "$_m/dvfs_period" "$3"
  w "$_m/power_policy" "adaptive"
}

apply_daily_profile() {
  _r="${SYSFS_ROOT:-}"
  _r="${_r%/}"
  _tune_uclamp 0 0.00 max
  _tune_policy 0 5000 1401000
  _tune_policy 4 20000 1836000
  _tune_policy 6 20000 2507000
  _tune_mali 151000 848000 20
  w "$_r/sys/block/sda/queue/scheduler" mq-deadline
  w "$_r/proc/sys/vm/swappiness" 60
}

apply_game_profile() {
  _r="${SYSFS_ROOT:-}"
  _r="${_r%/}"
  _tune_uclamp 1 15.00 50.00
  _tune_policy 0 5000 1598000
  _tune_policy 4 10000 1999000
  _tune_policy 6 10000 2401000
  _tune_mali 302000 848000 10
  w "$_r/sys/block/sda/queue/scheduler" kyber
  w "$_r/proc/sys/vm/swappiness" 40
}

# Engage below 43 C, release below 40 C, hold between. Returns the throttled
# state so the caller can persist it across iterations.
apply_thermal_guard() {
  _temp="$(normalize_temp "${1:-}")"
  _throttled="${2:-0}"
  _r="${SYSFS_ROOT:-}"
  _r="${_r%/}"

  if ! [ "$_temp" -eq "$_temp" ] 2>/dev/null; then
    printf '%s\n' "$_throttled"
    return 0
  fi

  # Resolve the sensor once; an empty result means the guard cannot run and
  # the state file records THERMAL=unavailable rather than a stale number.
  if [ -z "${THERMAL_NODE:-}" ]; then
    THERMAL_NODE="$(find_thermal_zone "$_r" 2>/dev/null)"
  fi
  if [ -z "${THERMAL_NODE:-}" ]; then
    printf '%s\n' "$_throttled"
    return 0
  fi

  if [ "$_temp" -ge 43000 ]; then
    if [ "$_throttled" != "1" ]; then
      w "$_r/sys/devices/system/cpu/cpufreq/policy6/sched_pixel/limit_frequency" 2188000
      w "$_r/sys/devices/platform/1c500000.mali/scaling_max_freq" 701000
    fi
    printf '1\n'
  elif [ "$_temp" -lt 40000 ]; then
    if [ "$_throttled" = "1" ]; then
      w "$_r/sys/devices/system/cpu/cpufreq/policy6/sched_pixel/limit_frequency" 2401000
      w "$_r/sys/devices/platform/1c500000.mali/scaling_max_freq" 848000
    fi
    printf '0\n'
  else
    printf '%s\n' "$_throttled"
  fi
}
