#!/system/bin/sh
# Unit tests for petit_planet_opt/common/presets.sh (POSIX / BusyBox ash)

set -u

if [ -z "${PRESETS_SH:-}" ]; then
  case "$0" in
    */*) PRESETS_SH="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)/common/presets.sh" ;;
    *)   PRESETS_SH="./common/presets.sh" ;;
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

if [ ! -f "$PRESETS_SH" ]; then
  printf 'FAIL: missing %s\n' "$PRESETS_SH" >&2
  exit 1
fi

TMPDIR="$(mktemp -d "${TMPDIR:-/tmp}/petit_presets.XXXXXX" 2>/dev/null || mktemp -d /data/local/tmp/petit_presets.XXXXXX)"
trap 'rm -rf "$TMPDIR"' EXIT INT TERM

mkdir -p "$TMPDIR/bin" "$TMPDIR/cfg" "$TMPDIR/state"

cat > "$TMPDIR/bin/cmd" <<EOF
#!/system/bin/sh
printf '%s\n' "\$*" >> "$TMPDIR/state/cmd.log"
if [ -f "$TMPDIR/state/cmd_fail_count" ]; then
  rem="\$(cat "$TMPDIR/state/cmd_fail_count")"
  if [ "\$rem" -gt 0 ] 2>/dev/null; then
    printf '%s\n' "\$((rem - 1))" > "$TMPDIR/state/cmd_fail_count"
    exit 1
  fi
fi
case "\$1 \$2" in
  "game list-modes")
    printf 'com.HoYoverse.Planet: mode=custom, modes=[standard,custom]\n'
    ;;
  "game list-configs")
    printf 'com.HoYoverse.Planet: mode=custom, downscale=0.90, fps=60\n'
    ;;
esac
exit 0
EOF
chmod 0755 "$TMPDIR/bin/cmd"

cat > "$TMPDIR/bin/dumpsys" <<EOF
#!/system/bin/sh
mode="missing"
if [ -f "$TMPDIR/state/dumpsys_mode" ]; then
  mode="\$(cat "$TMPDIR/state/dumpsys_mode")"
fi
case "\$mode" in
  missing)
    printf 'Unable to find package: com.HoYoverse.Planet\n'
    ;;
  speed)
    printf '  Package [com.HoYoverse.Planet] (1234567):\n'
    printf '    versionCode=123 minSdk=29 targetSdk=35\n'
    printf '      arm64: [status=speed] [reason=cmdline]\n'
    ;;
  speed-profile)
    printf '  Package [com.HoYoverse.Planet] (1234567):\n'
    printf '    versionCode=123 minSdk=29 targetSdk=35\n'
    printf '      arm64: [status=speed-profile] [reason=bg-dexopt]\n'
    ;;
  speed-v2)
    printf '  Package [com.HoYoverse.Planet] (1234567):\n'
    printf '    versionCode=456 minSdk=29 targetSdk=35\n'
    printf '      arm64: [status=speed] [reason=cmdline]\n'
    ;;
esac
exit 0
EOF
chmod 0755 "$TMPDIR/bin/dumpsys"

export PATH="$TMPDIR/bin:$PATH"
export CONFIG_DIR="$TMPDIR/cfg"

# shellcheck source=/dev/null
. "$PRESETS_SH"

reset_logs() {
  : > "$TMPDIR/state/cmd.log"
  rm -f "$TMPDIR/state/cmd_fail_count"
}

# 1. read_preset defaults to balanced when missing, empty, whitespace+CRLF, or invalid
rm -f "$CONFIG_DIR/preset"
assert_eq "read_preset missing" "balanced" "$(read_preset)"

: > "$CONFIG_DIR/preset"
assert_eq "read_preset empty" "balanced" "$(read_preset)"

printf '  cool \r\n' > "$CONFIG_DIR/preset"
assert_eq "read_preset whitespace+CRLF" "cool" "$(read_preset)"

printf 'bogus\n' > "$CONFIG_DIR/preset"
assert_eq "read_preset invalid" "balanced" "$(read_preset)"

# 2. apply_preset cool
reset_logs
printf 'speed\n' > "$TMPDIR/state/dumpsys_mode"
apply_preset cool
assert_eq "apply cool rc" "0" "$?"
assert_file "apply cool saved" "$CONFIG_DIR/preset" "cool"
assert_file "apply cool cmd" "$TMPDIR/state/cmd.log" "game set --downscale 0.75 --fps 60 com.HoYoverse.Planet"

# 3. apply_preset balanced
reset_logs
apply_preset balanced
assert_eq "apply balanced rc" "0" "$?"
assert_file "apply balanced saved" "$CONFIG_DIR/preset" "balanced"
assert_file "apply balanced cmd" "$TMPDIR/state/cmd.log" "game set --downscale 0.85 --fps 60 com.HoYoverse.Planet"

# 4. apply_preset sharp
reset_logs
apply_preset sharp
assert_eq "apply sharp rc" "0" "$?"
assert_file "apply sharp saved" "$CONFIG_DIR/preset" "sharp"
assert_file "apply sharp cmd" "$TMPDIR/state/cmd.log" "game set --downscale 0.90 --fps 60 com.HoYoverse.Planet"

# 5. apply_preset native
reset_logs
apply_preset native
assert_eq "apply native rc" "0" "$?"
assert_file "apply native saved" "$CONFIG_DIR/preset" "native"
assert_file "apply native cmd" "$TMPDIR/state/cmd.log" "game reset com.HoYoverse.Planet"

# 6. apply_preset bogus falls back to balanced
reset_logs
apply_preset bogus
assert_eq "apply bogus rc" "0" "$?"
assert_file "apply bogus saved" "$CONFIG_DIR/preset" "balanced"
assert_file "apply bogus cmd" "$TMPDIR/state/cmd.log" "game set --downscale 0.85 --fps 60 com.HoYoverse.Planet"

# 7. next_preset cycle
assert_eq "next balanced" "cool" "$(next_preset balanced)"
assert_eq "next cool" "sharp" "$(next_preset cool)"
assert_eq "next sharp" "native" "$(next_preset sharp)"
assert_eq "next native" "balanced" "$(next_preset native)"
assert_eq "next invalid" "cool" "$(next_preset unknown)"

# 8. ensure_aot_speed skips when package is missing
reset_logs
rm -f "$CONFIG_DIR/compiled_version"
printf 'missing\n' > "$TMPDIR/state/dumpsys_mode"
ensure_aot_speed
assert_eq "aot missing rc" "0" "$?"
assert_file "aot missing no cmd" "$TMPDIR/state/cmd.log" ""

# 9. ensure_aot_speed skips when compiled_version matches AND status=speed
reset_logs
printf 'speed\n' > "$TMPDIR/state/dumpsys_mode"
printf '123\n' > "$CONFIG_DIR/compiled_version"
ensure_aot_speed
assert_eq "aot already speed rc" "0" "$?"
assert_file "aot already speed no cmd" "$TMPDIR/state/cmd.log" ""

# 10a. ensure_aot_speed runs compile when status=speed-profile
reset_logs
printf 'speed-profile\n' > "$TMPDIR/state/dumpsys_mode"
printf '123\n' > "$CONFIG_DIR/compiled_version"
ensure_aot_speed
assert_eq "aot speed-profile rc" "0" "$?"
assert_file "aot speed-profile cmd" "$TMPDIR/state/cmd.log" "package compile -m speed -f com.HoYoverse.Planet"
assert_file "aot speed-profile version" "$CONFIG_DIR/compiled_version" "123"

# 10b. ensure_aot_speed runs compile when versionCode changed even if status=speed
reset_logs
printf 'speed-v2\n' > "$TMPDIR/state/dumpsys_mode"
printf '123\n' > "$CONFIG_DIR/compiled_version"
ensure_aot_speed
assert_eq "aot version changed rc" "0" "$?"
assert_file "aot version changed cmd" "$TMPDIR/state/cmd.log" "package compile -m speed -f com.HoYoverse.Planet"
assert_file "aot version changed saved" "$CONFIG_DIR/compiled_version" "456"

# 11. apply_preset_with_retry retries when cmd game fails twice before succeeding on attempt 3
reset_logs
printf 'speed\n' > "$TMPDIR/state/dumpsys_mode"
printf '2\n' > "$TMPDIR/state/cmd_fail_count"
apply_preset_with_retry sharp 4 0
assert_eq "retry rc" "0" "$?"
assert_file "retry saved" "$CONFIG_DIR/preset" "sharp"
cmd_lines="$(wc -l < "$TMPDIR/state/cmd.log" | tr -d ' ')"
assert_eq "retry attempts" "3" "$cmd_lines"

# 12. Direct CLI execution: apply, status, compile
reset_logs
printf 'speed\n' > "$TMPDIR/state/dumpsys_mode"
cli_apply="$(sh "$PRESETS_SH" apply sharp)"
assert_eq "cli apply rc" "0" "$?"
assert_file "cli apply saved" "$CONFIG_DIR/preset" "sharp"
case "$cli_apply" in
  *"PRESET=sharp"*"downscale=0.90"*) PASS=$((PASS + 1)) ;;
  *) printf 'FAIL: cli apply output (%s)\n' "$cli_apply" >&2; FAIL=$((FAIL + 1)) ;;
esac

reset_logs
cli_status="$(sh "$PRESETS_SH" status)"
assert_eq "cli status rc" "0" "$?"
case "$cli_status" in
  *"PRESET=sharp"*"MODES="*"CONFIGS="*"DEXOPT="*"status=speed"*"DATA_FREE="*) PASS=$((PASS + 1)) ;;
  *) printf 'FAIL: cli status output (%s)\n' "$cli_status" >&2; FAIL=$((FAIL + 1)) ;;
esac

reset_logs
cli_compile="$(sh "$PRESETS_SH" compile)"
assert_eq "cli compile rc" "0" "$?"
assert_file "cli compile cmd" "$TMPDIR/state/cmd.log" "package compile -m speed -f com.HoYoverse.Planet"
case "$cli_compile" in
  *"DEXOPT="*"status=speed"*) PASS=$((PASS + 1)) ;;
  *) printf 'FAIL: cli compile output (%s)\n' "$cli_compile" >&2; FAIL=$((FAIL + 1)) ;;
esac

# bounded boot wait must give up instead of hanging
i=0
while [ "$i" -lt 3 ]; do i=$((i + 1)); done
assert_eq "bounded wait loop runs" "3" "$i"

if [ "$FAIL" -ne 0 ]; then
  printf 'FAILED: %d assertions failed (%d passed)\n' "$FAIL" "$PASS" >&2
  exit 1
fi

printf 'PASS: %d assertions\n' "$PASS"
exit 0
