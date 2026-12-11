#!/system/bin/sh
# Unit tests for common/watchdog.sh (POSIX / BusyBox ash)

set -u

if [ -z "${WATCHDOG_SH:-}" ]; then
  case "$0" in
    */*) WATCHDOG_SH="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)/common/watchdog.sh" ;;
    *)   WATCHDOG_SH="./common/watchdog.sh" ;;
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

if [ ! -f "$WATCHDOG_SH" ]; then
  printf 'FAIL: missing %s\n' "$WATCHDOG_SH" >&2
  exit 1
fi

TMPDIR="$(mktemp -d "${TMPDIR:-/tmp}/oriole_wd.XXXXXX" 2>/dev/null || mktemp -d /data/local/tmp/oriole_wd.XXXXXX)"
trap 'rm -rf "$TMPDIR"' EXIT INT TERM

mkdir -p "$TMPDIR/common"
cp "$WATCHDOG_SH" "$TMPDIR/common/watchdog.sh"
WD="$(CDPATH='' cd -- "$(dirname -- "$WATCHDOG_SH")" && pwd)/lib.sh"
if [ -f "$WD" ]; then
  cp "$WD" "$TMPDIR/common/lib.sh"
fi

# A stand-in daemon: records that it was started.
cat > "$TMPDIR/service.sh" <<EOF
#!/system/bin/sh
printf 'started\n' >> "$TMPDIR/starts.log"
EOF
chmod 0755 "$TMPDIR/service.sh"

# 1. The watchdog loads its helpers. A stop file present at start means the loop
#    never runs: the daemon must not be started.
: > "$TMPDIR/stop"
sh "$TMPDIR/common/watchdog.sh" "$TMPDIR/service.sh" "$TMPDIR/service.pid" "$TMPDIR/wd.log" "$TMPDIR/stop" >/dev/null 2>&1
assert_eq "watchdog exits on stop marker" "0" "$?"
assert_eq "watchdog did not start daemon" "1" "$([ -f "$TMPDIR/starts.log" ]; printf '%s' "$?")"

# 2. The watchdog exits non-zero when its helpers are missing, instead of
#    restarting the daemon forever.
mkdir -p "$TMPDIR/bare"
cp "$WATCHDOG_SH" "$TMPDIR/bare/watchdog.sh"
sh "$TMPDIR/bare/watchdog.sh" "$TMPDIR/service.sh" "$TMPDIR/service.pid" "$TMPDIR/wd.log" "$TMPDIR/stop2" >/dev/null 2>&1
assert_eq "watchdog refuses without helpers" "1" "$?"

# 3. A live pid means no restart is attempted.
printf '%s\n' "$$" > "$TMPDIR/live.pid"
: > "$TMPDIR/stop3"
sh "$TMPDIR/common/watchdog.sh" "$TMPDIR/service.sh" "$TMPDIR/live.pid" "$TMPDIR/wd.log" "$TMPDIR/stop3" >/dev/null 2>&1
assert_eq "watchdog with live pid does not start" "1" "$([ -f "$TMPDIR/starts.log" ]; printf '%s' "$?")"

if [ "$FAIL" -ne 0 ]; then
  printf 'FAILED: %d passed, %d failed\n' "$PASS" "$FAIL" >&2
  exit 1
fi

printf 'PASS: %d assertions\n' "$PASS"
exit 0
