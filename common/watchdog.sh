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

# Runs in a fresh shell with nothing sourced, so the shared helpers must be
# loaded here. Without them pid_alive fails 127 and the loop restarts forever.
case "$0" in
  */*) _wd_dir="${0%/*}" ;;
  *)   _wd_dir="." ;;
esac
for _wd_c in "$_wd_dir/lib.sh" "$_wd_dir/common/lib.sh"; do
  if [ -f "$_wd_c" ]; then . "$_wd_c"; break; fi
done
command -v pid_alive >/dev/null 2>&1 || exit 1

_wd_dir="${_wd_log%/*}"
[ "$_wd_dir" != "$_wd_log" ] && mkdir -p "$_wd_dir" 2>/dev/null

# Record the watchdog's own pid so uninstall can stop it before restoring.
printf '%s\n' "$$" > "$_wd_stop.wdpid" 2>/dev/null

while [ ! -f "$_wd_stop" ]; do
  if ! pid_alive "$_wd_pidfile"; then
    log_append "$_wd_log" "watchdog: restarting $_wd_service"
    # A daemon that cannot start must not be hammered; one restart per interval.
    # ORIOLE_NO_WATCHDOG stops the restarted daemon from spawning a second
    # watchdog, which would otherwise multiply on every restart.
    ORIOLE_NO_WATCHDOG=1 sh "$_wd_service" >/dev/null 2>&1 &
  fi
  sleep 30
done
rm -f "$_wd_stop.wdpid" 2>/dev/null
