#!/system/bin/sh
# Uninstall hook for hok_opt.
# Nothing here writes sysfs or persists across a reboot: renice and ionice die
# with the process, and ART compilation is system-managed. Only the daemon and
# the config directory need cleaning.
# POSIX / BusyBox ash compatible.

case "$0" in
  */*) MODDIR="${0%/*}" ;;
  *)   MODDIR="." ;;
esac

CONFIG_DIR="${CONFIG_DIR:-/data/adb/hok_opt}"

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
    *) kill "$_pid" 2>/dev/null; sleep 1 ;;
  esac
fi

rm -rf "$CONFIG_DIR" 2>/dev/null
exit 0
