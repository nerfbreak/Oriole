#!/system/bin/sh
# Sysfs and thermal tuning helpers for Oriole (Tensor GS101).
# POSIX / BusyBox ash compatible. Set SYSFS_ROOT for test mocking.

w() {
  [ -w "$1" ] || return 0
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

apply_thermal_guard() {
  _temp="${1:-}"
  _throttled="${2:-0}"
  _r="${SYSFS_ROOT:-}"
  _r="${_r%/}"

  if ! [ "$_temp" -eq "$_temp" ] 2>/dev/null; then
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
