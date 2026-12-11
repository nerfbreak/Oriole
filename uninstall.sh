#!/system/bin/sh
# Uninstall hook for oriole_tuner.
# The module writes uclamp, sched_pixel limits, the I/O scheduler, and
# swappiness. None of that reverts on its own: without this the device stays in
# tuned state after removal with no documented way back.
# POSIX / BusyBox ash compatible.

case "$0" in
  */*) MODDIR="${0%/*}" ;;
  *)   MODDIR="." ;;
esac

CONFIG_DIR="${CONFIG_DIR:-/data/adb/oriole_tuner}"

# Stop the watcher and its watchdog before touching anything they write.
: > "$CONFIG_DIR/service.stop" 2>/dev/null
if [ -f "$CONFIG_DIR/service.stop.wdpid" ]; then
  _wdpid="$(head -n 1 "$CONFIG_DIR/service.stop.wdpid" 2>/dev/null | tr -d ' \t\r\n')"
  case "$_wdpid" in
    ''|*[!0-9]*) ;;
    *) kill "$_wdpid" 2>/dev/null ;;
  esac
fi
if [ -f "$CONFIG_DIR/service.pid" ]; then
  _pid="$(head -n 1 "$CONFIG_DIR/service.pid" 2>/dev/null | tr -d ' \t\r\n')"
  case "$_pid" in
    ''|*[!0-9]*) ;;
    *) kill "$_pid" 2>/dev/null ;;
  esac
fi
# The watchdog polls every 30s; wait past one interval so neither can restart
# the daemon after the restore below.
sleep 2

if [ -f "$MODDIR/common/backup.sh" ]; then
  CONFIG_DIR="$CONFIG_DIR" . "$MODDIR/common/backup.sh"
  bk_restore_all
fi

rm -rf "$CONFIG_DIR" 2>/dev/null
exit 0
