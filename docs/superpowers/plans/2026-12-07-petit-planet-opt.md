# Petit Planet Optimizer (`petit_planet_opt`) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build and deploy `petit_planet_opt`, a zero-conflict companion KernelSU Next module for Pixel 6 (`oriole`, Android 17) that eliminates Petit Planet (`com.HoYoverse.Planet`) GPU overload, heat buildup, and compilation stutter.

**Architecture:** Self-contained module in `petit_planet_opt/` with a shared POSIX/BusyBox `ash` helper (`common/presets.sh`) used by `customize.sh`, one-shot `service.sh` (with boot retry because Android 17 resets `cmd game` mode to `standard` on reboot), `action.sh`, and `webroot/index.html` (KSU WebUI). Packaged independently via `scripts/build-petit-zip.ps1` into `dist/petit_planet_opt-v1.0.0.zip`.

**Tech Stack:** POSIX / BusyBox `ash`, Android `cmd game` / `cmd package compile` / `dumpsys package`, KernelSU Next WebUI (`ksu.exec` + HTML/CSS/JS), PowerShell (`System.IO.Compression.ZipFile`).

**Spec:** `docs/superpowers/specs/2026-12-07-petit-planet-opt-design.md`

## Global Constraints
- Target device: Google Pixel 6 (`ro.product.device == oriole`), Android 17, KernelSU Next (`ksud`).
- Target package: `com.HoYoverse.Planet`.
- Presets: `cool` (`--downscale 0.75 --fps 60`), `balanced` (`--downscale 0.85 --fps 60`, default), `sharp` (`--downscale 0.90 --fps 60`), `native` (`cmd game reset`).
- Zero conflict with `oriole_tuner`: MUST NOT touch `/sys/devices/system/cpu/cpufreq/policy*`, `/dev/cpuctl/*`, `/sys/devices/platform/1c500000.mali/*`, `/sys/block/sda/queue/scheduler`, `/proc/sys/vm/swappiness`, `/vendor/etc/thermal_info_config.json`, or `cmd power set-fixed-performance-mode-enabled`.
- Zero background polling daemon: `service.sh` runs once after `sys.boot_completed=1` and exits.
- All shell scripts must be POSIX / BusyBox `ash` compatible and stored with LF (`\n`) line endings.

## Review Focus
- **Reboot resets `cmd game` mode to `standard`**: Verified live on `1C181FDF600C3Q` — `service.sh` MUST retry `apply_preset` after `sys.boot_completed=1` until `cmd game` succeeds or max retries expire.
- **Invalid/corrupted `/data/adb/petit_planet_opt/preset` file**: Whitespace, `\r\n`, or unknown strings must safely fall back to `balanced` without failing `service.sh` or `action.sh`.
- **Petit Planet uninstalled or missing**: `ensure_aot_speed` and `apply_preset` must detect missing `com.HoYoverse.Planet` and return cleanly (`0`) without errors or hanging.
- **Repeated boot / already `speed` compiled**: `ensure_aot_speed` must skip `cmd package compile -m speed -f` when `versionCode` matches cached state AND `dumpsys package` already reports `status=speed`.
- **Concurrent/partial state writes**: Writing `preset` and `compiled_version` must use atomic temp-file + `mv -f` (with fallback write) so power loss never leaves half-written files.

---

### Task 1: Preset & AOT Helper (`common/presets.sh`) + Unit Tests (`tests/test_presets.sh`)

**Files:**
- Create: `petit_planet_opt/common/presets.sh`
- Create: `petit_planet_opt/tests/test_presets.sh`

- [ ] **Step 1: Write failing unit tests in `petit_planet_opt/tests/test_presets.sh`**
  Test cases (using mocked `cmd` and `dumpsys` scripts in `$TMPDIR/bin` prepended to `PATH`, and `CONFIG_DIR="$TMPDIR/cfg"`):
  1. `read_preset` defaults to `balanced` when `preset` file is missing, empty, or invalid (`bogus`), and strips `\r\n` + spaces.
  2. `apply_preset cool` runs `cmd game set --downscale 0.75 --fps 60 com.HoYoverse.Planet` and saves `cool`.
  3. `apply_preset balanced` runs `cmd game set --downscale 0.85 --fps 60 com.HoYoverse.Planet`.
  4. `apply_preset sharp` runs `cmd game set --downscale 0.90 --fps 60 com.HoYoverse.Planet`.
  5. `apply_preset native` runs `cmd game reset com.HoYoverse.Planet` and saves `native`.
  6. `apply_preset bogus` falls back to `balanced` (`0.85 / 60`).
  7. `next_preset` cycles `balanced -> cool -> sharp -> native -> balanced`.
  8. `ensure_aot_speed` skips compile when package is not installed (`dumpsys package` has no `versionCode`).
  9. `ensure_aot_speed` skips compile when `compiled_version` matches `versionCode` AND `dumpsys package` reports `status=speed`.
  10. `ensure_aot_speed` runs `cmd package compile -m speed -f com.HoYoverse.Planet` and writes `compiled_version` when `status=speed-profile` OR `versionCode` changed.
  11. `apply_preset_with_retry` retries when `cmd game` fails twice before succeeding on attempt 3.

- [ ] **Step 2: Run `test_presets.sh` on `1C181FDF600C3Q` to verify it fails (missing `common/presets.sh`)**
  Run: `adb -s 1C181FDF600C3Q push petit_planet_opt/tests/test_presets.sh /data/local/tmp/test_presets.sh` and execute with `sh /data/local/tmp/test_presets.sh`.

- [ ] **Step 3: Implement `petit_planet_opt/common/presets.sh`**
  Exported functions (all POSIX/BusyBox `ash` compatible):
  - `PKG="com.HoYoverse.Planet"`, `CONFIG_DIR="${CONFIG_DIR:-/data/adb/petit_planet_opt}"`
  - `atomic_write <path> <value>`
  - `normalize_preset <raw>` -> `cool|balanced|sharp|native` (default `balanced`)
  - `read_preset` / `write_preset <preset>`
  - `next_preset <preset>`
  - `apply_preset <preset>`
  - `apply_preset_with_retry <preset> [max_tries] [delay_sec]`
  - `get_pkg_version_code` / `is_pkg_speed_compiled`
  - `ensure_aot_speed [force]`

- [ ] **Step 4: Run `test_presets.sh` on `1C181FDF600C3Q` and verify 100% pass**
  Expected: `PASS: <N> assertions`, exit code `0`.

- [ ] **Step 5: Commit Task 1**
  `git add petit_planet_opt/common/presets.sh petit_planet_opt/tests/test_presets.sh && git commit -m "feat(petit_planet_opt): add preset & AOT helper with unit tests"`

---

### Task 2: Module Metadata, Installer, Boot Service & Action Script

**Files:**
- Create: `petit_planet_opt/module.prop`
- Create: `petit_planet_opt/customize.sh`
- Create: `petit_planet_opt/service.sh`
- Create: `petit_planet_opt/action.sh`

- [ ] **Step 1: Create `petit_planet_opt/module.prop`**
  `id=petit_planet_opt`, `name=Petit Planet Optimizer (Oriole)`, `version=v1.0.0`, `versionCode=1`, `author=Oriole`, `description=Zero-conflict GameManager downscale/FPS & AOT speed optimizer for Petit Planet on Pixel 6`.

- [ ] **Step 2: Create `petit_planet_opt/customize.sh`**
  - Verify `getprop ro.product.device` == `oriole` (abort otherwise).
  - Set `0755` on `service.sh`, `action.sh`, `common/presets.sh`; `0644` on other files.
  - Seed `/data/adb/petit_planet_opt/preset` to `balanced` if absent (preserve existing on upgrade).
  - Source `$MODPATH/common/presets.sh`, call `apply_preset "$(read_preset)"`, and launch `ensure_aot_speed` (printing clear status via `ui_print`).

- [ ] **Step 3: Create `petit_planet_opt/service.sh`**
  - Wait for `sys.boot_completed` == `1` (sleep 2 loop, bounded max 60s).
  - Source `${0%/*}/common/presets.sh`.
  - Call `apply_preset_with_retry "$(read_preset)" 10 2` (ensures Android 17 switches back from `standard` to `custom` after every reboot).
  - Run `ensure_aot_speed &` in background so APK updates re-compile to `speed` without blocking boot, then exit `0` (no polling loop).

- [ ] **Step 4: Create `petit_planet_opt/action.sh`**
  - Source `${0%/*}/common/presets.sh`.
  - Cycle `cur="$(read_preset)"` -> `next="$(next_preset "$cur")"`.
  - Call `apply_preset "$next"`.
  - Print active preset, `cmd game list-modes com.HoYoverse.Planet`, `cmd game list-configs com.HoYoverse.Planet`, and `dexopt` compile status.

- [ ] **Step 5: Smoke-test `service.sh` and `action.sh` with mocked `cmd` / `getprop` / `dumpsys` on `1C181FDF600C3Q` and commit**
  `git add petit_planet_opt/module.prop petit_planet_opt/customize.sh petit_planet_opt/service.sh petit_planet_opt/action.sh && git commit -m "feat(petit_planet_opt): add module.prop, customize, one-shot service, and action"`

---

### Task 3: KernelSU WebUI (`webroot/index.html`)

**Files:**
- Create: `petit_planet_opt/webroot/index.html`

- [ ] **Step 1: Create `petit_planet_opt/webroot/index.html`**
  Clean dark mobile UI matching `oriole_tuner` style using `ksu.exec`:
  - Header: `Petit Planet Optimizer` + subtitle `Pixel 6 (oriole) · Companion for oriole_tuner`.
  - Live status card: Active Preset, Game Mode (`standard`/`custom`), Scaling & FPS (`cmd game list-configs`), Compile Status (`speed` / `speed-profile`), `/data` Free Space.
  - 4 Preset buttons (`Cool 0.75 / 60fps`, `Balanced 0.85 / 60fps`, `Sharp 0.90 / 60fps`, `Native Reset`) calling `sh /data/adb/modules/petit_planet_opt/common/presets.sh apply <preset>` (add small CLI dispatcher at bottom of `common/presets.sh` if invoked directly!).
  - Action button: `Compile Speed (Anti-Stutter)` calling `sh /data/adb/modules/petit_planet_opt/common/presets.sh compile` + `Refresh`.

- [ ] **Step 2: Add CLI entrypoint (`case "${1:-}" in apply|compile|status)`) at bottom of `petit_planet_opt/common/presets.sh` (only when executed directly, guarded so `source`/`.` doesn't trigger it!) and verify in `test_presets.sh`**

- [ ] **Step 3: Re-run `test_presets.sh` on `1C181FDF600C3Q` and commit**
  `git add petit_planet_opt/webroot/index.html petit_planet_opt/common/presets.sh petit_planet_opt/tests/test_presets.sh && git commit -m "feat(petit_planet_opt): add KSU WebUI and CLI entrypoint"`

---

### Task 4: Packaging (`scripts/build-petit-zip.ps1`) & Live Device Verification

**Files:**
- Create: `scripts/build-petit-zip.ps1`

- [ ] **Step 1: Create `scripts/build-petit-zip.ps1`**
  Packages `petit_planet_opt/` files (`module.prop`, `customize.sh`, `service.sh`, `action.sh`, `common/presets.sh`, `webroot/index.html`) with LF normalization into `dist/petit_planet_opt-v1.0.0.zip` and verifies no backslashes exist in zip entries.

- [ ] **Step 2: Build zip and run all unit tests on `1C181FDF600C3Q`**
  - Run `powershell -ExecutionPolicy Bypass -File scripts/build-petit-zip.ps1`.
  - Push and run `petit_planet_opt/tests/test_presets.sh` on `1C181FDF600C3Q`.

- [ ] **Step 3: Install `dist/petit_planet_opt-v1.0.0.zip` via `/data/adb/ksud module install` and verify live**
  - Verify module installed at `/data/adb/modules/petit_planet_opt/` (or `modules_update` + user-approved reboot if needed, OR test `action.sh` & `service.sh` directly!).
  - Verify `cmd game list-modes` = `custom`, `Scaling:0.85, Fps:60`, `status=speed`.
  - Verify `oriole_tuner` is still running untouched (`PID` alive, `games.list` / `state` intact).
  - Verify `action.sh` cycles presets cleanly and restore `balanced`.

- [ ] **Step 4: Commit `scripts/build-petit-zip.ps1` and verify clean git status**
  `git add scripts/build-petit-zip.ps1 && git commit -m "build(petit_planet_opt): add zip packager script"`
