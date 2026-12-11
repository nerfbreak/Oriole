#!/system/bin/sh
# Keeps one module daemon alive. Started by service.sh, stopped by uninstall.
#
# Usage: watchdog.sh <service_script> <pidfile> <logfile> <stopfile>
# Exits when the stop file appears. Restarts the service when its pid is gone.
# POSIX / BusyBox ash compatible.

_wd_service="${1:-}"
_wd_pidfile="${2:-}"
_wd_log="${3:-}"
_wd_stop="${4:-}"

[ -n "$_wd_service" ] || exit 1

_wd_dir="${_wd_log%/*}"
[ "$_wd_dir" != "$_wd_log" ] && mkdir -p "$_wd_dir" 2>/dev/null

while [ ! -f "$_wd_stop" ]; do
  if ! pid_alive "$_wd_pidfile"; then
    log_append "$_wd_log" "watchdog: restarting $_wd_service"
    # A daemon that cannot start must not be hammered; one restart per interval.
    sh "$_wd_service" >/dev/null 2>&1 &
  fi
  sleep 30
done
