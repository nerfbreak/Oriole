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

if [ "$FAIL" -ne 0 ]; then
  printf 'FAILED: %d passed, %d failed\n' "$PASS" "$FAIL" >&2
  exit 1
fi

printf 'PASS: %d assertions\n' "$PASS"
exit 0
