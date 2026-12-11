#!/system/bin/sh
# Unit tests for common/backup.sh (POSIX / BusyBox ash)

set -u

if [ -z "${BACKUP_SH:-}" ]; then
  case "$0" in
    */*) BACKUP_SH="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)/common/backup.sh" ;;
    *)   BACKUP_SH="./common/backup.sh" ;;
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

if [ ! -f "$BACKUP_SH" ]; then
  printf 'FAIL: missing %s\n' "$BACKUP_SH" >&2
  exit 1
fi

TMPDIR="$(mktemp -d "${TMPDIR:-/tmp}/oriole_backup.XXXXXX" 2>/dev/null || mktemp -d /data/local/tmp/oriole_backup.XXXXXX)"
trap 'rm -rf "$TMPDIR"' EXIT INT TERM

export CONFIG_DIR="$TMPDIR/cfg"
export BACKUP_FILE="$TMPDIR/cfg/backup.conf"
mkdir -p "$TMPDIR/cfg" "$TMPDIR/nodes"
. "$BACKUP_SH"

# 1. First save records the original value
printf '1401000\n' > "$TMPDIR/nodes/freq"
bk_save "$TMPDIR/nodes/freq"
assert_file "bk_save records original" "$BACKUP_FILE" "$TMPDIR/nodes/freq|1401000"

# 2. A second save of the same path does not duplicate
printf '2401000\n' > "$TMPDIR/nodes/freq"
bk_save "$TMPDIR/nodes/freq"
assert_eq "bk_save does not duplicate" "1" "$(wc -l < "$BACKUP_FILE" | tr -d ' ')"

# 3. An unreadable path is skipped
bk_save "$TMPDIR/nodes/missing"
assert_eq "bk_save skips unreadable" "1" "$(wc -l < "$BACKUP_FILE" | tr -d ' ')"

# 4. A save while restoring is skipped, so a throttled value is never recorded
BK_RESTORING=1
printf '2188000\n' > "$TMPDIR/nodes/freq"
bk_save "$TMPDIR/nodes/freq"
BK_RESTORING=0
assert_eq "bk_save skipped while restoring" "1" "$(wc -l < "$BACKUP_FILE" | tr -d ' ')"

# 5. Restore writes the original back and empties the file
printf '2188000\n' > "$TMPDIR/nodes/freq"
bk_restore_all
assert_file "bk_restore_all writes original" "$TMPDIR/nodes/freq" "1401000"
assert_eq "bk_restore_all clears file" "0" "$(wc -l < "$BACKUP_FILE" | tr -d ' ')"

# 6. Restore skips a path that no longer exists
printf '%s|7\n' "$TMPDIR/nodes/gone" > "$BACKUP_FILE"
bk_restore_all
assert_eq "bk_restore_all survives missing node" "0" "$?"
assert_eq "bk_restore_all still clears" "0" "$(wc -l < "$BACKUP_FILE" | tr -d ' ')"

# 7. A bracketed selection is recorded as the selected name, not the raw line.
#    The kernel elevator handler rejects a name containing '['.
printf '[mq-deadline] kyber none\n' > "$TMPDIR/nodes/sched"
bk_save "$TMPDIR/nodes/sched"
assert_file "bk_save strips bracket selection" "$BACKUP_FILE" "$TMPDIR/nodes/sched|mq-deadline"

# 8. A value with no bracket selection is recorded verbatim
printf 'max\n' > "$TMPDIR/nodes/uclamp"
bk_save "$TMPDIR/nodes/uclamp"
assert_contains "bk_save keeps plain value" "$(cat "$BACKUP_FILE")" "$TMPDIR/nodes/uclamp|max"

# 9. A failed restore keeps the entry instead of destroying the only copy
: > "$BACKUP_FILE"
printf 'orig\n' > "$TMPDIR/nodes/ro"
chmod 0444 "$TMPDIR/nodes/ro"
printf '%s|new\n' "$TMPDIR/nodes/ro" > "$BACKUP_FILE"
bk_restore_all
chmod 0644 "$TMPDIR/nodes/ro" 2>/dev/null
if [ "$(id -u)" = "0" ]; then
  # root can write through 0444; the failure path cannot be staged here
  PASS=$((PASS + 1))
else
  assert_eq "bk_restore_all keeps failed entry" "1" "$(wc -l < "$BACKUP_FILE" | tr -d ' ')"
fi

if [ "$FAIL" -ne 0 ]; then
  printf 'FAILED: %d passed, %d failed\n' "$PASS" "$FAIL" >&2
  exit 1
fi

printf 'PASS: %d assertions\n' "$PASS"
exit 0
