#!/system/bin/sh
# Original-value backup and restore for the sysfs nodes oriole_tuner writes.
# POSIX / BusyBox ash compatible.
#
# The module has no uninstall story without this: uclamp, sched_pixel limits,
# I/O scheduler, and swappiness all persist after the module is removed unless
# the pre-module value was recorded before the first write.

BACKUP_FILE="${BACKUP_FILE:-${CONFIG_DIR:-/data/adb/oriole_tuner}/backup.conf}"

# Record a node's current value before the module writes to it.
# Idempotent: a node is recorded once, at its first touch.
bk_save() {
  # A restore must not record the value being restored as the original.
  [ "${BK_RESTORING:-0}" = "1" ] && return 0
  [ -f "$1" ] || return 0

  _bk_dir="${BACKUP_FILE%/*}"
  if [ "$_bk_dir" != "$BACKUP_FILE" ] && [ -n "$_bk_dir" ]; then
    mkdir -p "$_bk_dir" 2>/dev/null
  fi
  grep -qF "$1|" "$BACKUP_FILE" 2>/dev/null && return 0

  _bk_v=""
  IFS= read -r _bk_v < "$1" 2>/dev/null
  [ -n "$_bk_v" ] || return 0
  printf '%s|%s\n' "$1" "$_bk_v" >> "$BACKUP_FILE" 2>/dev/null
  return 0
}

# Write every recorded value back, then empty the backup.
bk_restore_all() {
  [ -s "$BACKUP_FILE" ] || return 0
  BK_RESTORING=1
  while IFS='|' read -r _br_p _br_v; do
    [ -n "$_br_p" ] || continue
    [ -f "$_br_p" ] || continue
    printf '%s\n' "$_br_v" > "$_br_p" 2>/dev/null
  done < "$BACKUP_FILE"
  : > "$BACKUP_FILE" 2>/dev/null
  BK_RESTORING=0
  return 0
}
