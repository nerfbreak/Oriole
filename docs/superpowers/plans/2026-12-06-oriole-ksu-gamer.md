# Oriole Dynamic Game & Battery Tuner Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a KernelSU Next module (`oriole_tuner`) for Google Pixel 6 (`oriole`) that dynamically switches between battery-saving `DAILY` and low-stutter `GAME` profiles with thermal guard, `action.sh`, and KSU WebUI.

**Architecture:** A BusyBox `ash` daemon (`service.sh`) monitors screen state via `/sys/class/backlight/panel0-backlight/brightness`, sleeps when screen is off, and switches sysfs/cgroup profiles via `common/tunables.sh` only on state transitions. Users manage modes (`auto`/`game`/`daily`) and `games.list` via `action.sh` or `webroot/index.html`.

**Tech Stack:** KernelSU Next (`ksud 3.4.2`), BusyBox `ash` (`1.36.1.1`), Android sysfs/cpuctl, Vanilla HTML/JS (KSU WebUI), PowerShell zip packager, ADB (`1C181FDF600C3Q`) for live verification.

**Spec:** `docs/superpowers/specs/2026-12-06-oriole-ksu-gamer-design.md`

## Global Constraints
- Target device: `ro.product.device == oriole`, Kernel `6.1.162`, `ksud 3.4.2`.
- Shell compatibility: POSIX/BusyBox `ash` only (no bashisms like `[[` or arrays).
- Idempotent sysfs writes: write only on profile/thermal state change; guard every write with `[ -w "$path" ]`.
- Persistent user config lives in `/data/adb/oriole_tuner/` (`games.list`, `mode`, `state`) and survives module upgrades.
- Never disable hardware thermal shutoff (`>=52°C`).

## Review Focus
- Missing or read-only sysfs node on a different kernel build: `w()` helper must skip gracefully without exiting the daemon.
- Screen-off transitions during an active game: daemon must revert to `DAILY` before sleeping 10s.
- User upgrades module with custom `games.list` or `mode`: `customize.sh` must preserve existing `/data/adb/oriole_tuner/*` files.
- `dumpsys` output format variations on Android 17: foreground package parser must extract exact package name cleanly without trailing `/` or `}`.
- Thermal hysteresis oscillation around 43°C: guard activates at `>=43000` and only releases at `<40000`.

---

### Task 1: Module Metadata & Installer (`module.prop`, `customize.sh`)

**Files:**
- Create: `module.prop`
- Create: `customize.sh`

**Interfaces:**
- Produces: KSU Next module skeleton (`id=oriole_tuner`) and `/data/adb/oriole_tuner/{games.list,mode}` seeded on first install.

- [ ] **Step 1: Create `module.prop`**
  Include `id=oriole_tuner`, `name=Oriole Dynamic Game & Battery Tuner`, `version=v1.0.0`, `versionCode=1`, `author=Oriole`, `description=Dynamic GAME/DAILY sysfs & thermal tuner for Pixel 6 (oriole)`.

- [ ] **Step 2: Create `customize.sh`**
  Check `getprop ro.product.device` == `oriole` (abort if not), `set_perm_recursive "$MODPATH" 0 0 0755 0644`, `set_perm "$MODPATH/service.sh" 0 0 0755`, `set_perm "$MODPATH/action.sh" 0 0 0755`, `set_perm "$MODPATH/common/tunables.sh" 0 0 0755`. Create `/data/adb/oriole_tuner`; seed `games.list` (4 detected games) and `mode` (`auto`) only if missing (`[ ! -f ... ]`).

- [ ] **Step 3: Verify shell syntax**
  Run: `adb -s 1C181FDF600C3Q shell "/data/adb/ksu/bin/busybox ash -n"` on pushed/piped `customize.sh` (or local `sh -n`).
  Expected: Exit 0, no syntax errors.

- [ ] **Step 4: Commit**
  ```bash
  git add module.prop customize.sh
  git commit -m "feat: add module.prop and customize.sh for oriole_tuner"
  ```

---

### Task 2: Sysfs & Thermal Tuning Engine (`common/tunables.sh`)

**Files:**
- Create: `common/tunables.sh`
- Test: `tests/test_tunables.sh`

**Interfaces:**
- Consumes: `SYSFS_ROOT` env var (defaults to empty `""` on device, overridden to temp dir in unit tests).
- Produces:
  - `w <path> <value>` — safe sysfs writer.
  - `apply_daily_profile` — sets `DAILY` CPU/GPU/uclamp/I/O/VM values.
  - `apply_game_profile` — sets `GAME` CPU/GPU/uclamp/I/O/VM values.
  - `apply_thermal_guard <temp_mc> <current_throttled>` — echoes `1` or `0` and applies `2188000`/`701000` cap at `>=43000`, restores `2401000`/`848000` at `<40000`.

- [ ] **Step 1: Write failing unit test `tests/test_tunables.sh`**
  Create mock `$TMPDIR/sys/...` and `$TMPDIR/dev/cpuctl/...` and `$TMPDIR/proc/sys/vm/...` files, source `common/tunables.sh` with `SYSFS_ROOT="$TMPDIR"`, call `apply_game_profile`, `apply_thermal_guard 43500 0`, `apply_thermal_guard 39500 1`, `apply_daily_profile`, and assert exact file contents plus missing-file resilience.

- [ ] **Step 2: Run test to verify it fails**
  Run via ADB BusyBox `ash`: `adb -s 1C181FDF600C3Q shell "/data/adb/ksu/bin/busybox ash -s" < tests/test_tunables.sh`
  Expected: FAIL (`common/tunables.sh` not found).

- [ ] **Step 3: Implement `common/tunables.sh`**
  Implement `w()`, `apply_daily_profile()`, `apply_game_profile()`, and `apply_thermal_guard()` with `SYSFS_ROOT` prefixing and exact Oriole spec values.

- [ ] **Step 4: Run test to verify it passes**
  Run `tests/test_tunables.sh` via BusyBox `ash` on device.
  Expected: PASS (all assertions green, exit 0).

- [ ] **Step 5: Commit**
  ```bash
  git add common/tunables.sh tests/test_tunables.sh
  git commit -m "feat: implement sysfs and thermal tuning engine with unit tests"
  ```

---

### Task 3: Dynamic Background Watcher (`service.sh`)

**Files:**
- Create: `service.sh`
- Test: `tests/test_watcher.sh`

**Interfaces:**
- Consumes: `common/tunables.sh` (`apply_daily_profile`, `apply_game_profile`, `apply_thermal_guard`).
- Reads: `/sys/class/backlight/panel0-backlight/brightness`, `/data/adb/oriole_tuner/mode`, `/data/adb/oriole_tuner/games.list`, `/sys/class/thermal/thermal_zone17/temp`.
- Writes: `/data/adb/oriole_tuner/state` (`PROFILE=<DAILY|GAME>`, `THROTTLED=<0|1>`, `PKG=<pkg>`, `TEMP=<mc>`).

- [ ] **Step 1: Write failing test `tests/test_watcher.sh`**
  Test `extract_fg_pkg()` against sample Android 17 `dumpsys activity activities` / `mResumedActivity` lines, and `is_game_pkg()` against `games.list` (matching + non-matching + comments/blank lines).

- [ ] **Step 2: Run test to verify it fails**
  Run `tests/test_watcher.sh` via BusyBox `ash`.
  Expected: FAIL (`service.sh` functions not defined).

- [ ] **Step 3: Implement `service.sh`**
  Source `common/tunables.sh` (guarded by `if [ "${ORIOLE_TEST:-0}" = "1" ]` so unit tests can source functions without starting the daemon loop). Implement `extract_fg_pkg`, `is_game_pkg`, `read_mode`, `write_state`, and the main loop (wait for `sys.boot_completed=1`, apply `DAILY`, poll every 3s screen-on / 10s screen-off, transition only on change).

- [ ] **Step 4: Run test to verify it passes**
  Run `tests/test_watcher.sh` via BusyBox `ash`.
  Expected: PASS (exit 0).

- [ ] **Step 5: Commit**
  ```bash
  git add service.sh tests/test_watcher.sh
  git commit -m "feat: add dynamic foreground watcher service.sh"
  ```

---

### Task 4: KSU Action Button & WebUI (`action.sh`, `webroot/index.html`)

**Files:**
- Create: `action.sh`
- Create: `webroot/index.html`

**Interfaces:**
- Consumes: `/data/adb/oriole_tuner/{mode,state,games.list}`, `/sys/class/thermal/thermal_zone{9,17}/temp`.

- [ ] **Step 1: Implement `action.sh`**
  Cycle `/data/adb/oriole_tuner/mode` (`auto` -> `game` -> `daily` -> `auto`) and print current mode, active profile, `quiet_therm`, and `BIG` temp.

- [ ] **Step 2: Implement `webroot/index.html`**
  Minimal dark-themed KSU WebUI using `ksu.exec` (with safe fallback message if opened outside KSU) showing: current profile & temps (`quiet_therm`, `BIG`, GPU `cur_freq`), mode selector buttons (`Auto`, `Game`, `Daily`), and `games.list` editor (add/remove package names).

- [ ] **Step 3: Verify `action.sh` syntax**
  Run `busybox ash -n` on `action.sh` via ADB.
  Expected: Exit 0.

- [ ] **Step 4: Commit**
  ```bash
  git add action.sh webroot/index.html
  git commit -m "feat: add KSU action.sh and WebUI"
  ```

---

### Task 5: Packager & Live Device Verification (`scripts/build-zip.ps1`)

**Files:**
- Create: `scripts/build-zip.ps1`

- [ ] **Step 1: Implement `scripts/build-zip.ps1`**
  Package `module.prop`, `customize.sh`, `service.sh`, `action.sh`, `common/`, `webroot/` into `dist/oriole_tuner-v1.0.0.zip` using .NET `System.IO.Compression.ZipFile` with forward-slash entries (`/`).

- [ ] **Step 2: Build zip and install on Pixel 6 (`1C181FDF600C3Q`) via `ksud module install`**
  Run: `powershell -ExecutionPolicy Bypass -File scripts/build-zip.ps1`
  Push zip to `/data/local/tmp/oriole_tuner.zip` and run `adb -s 1C181FDF600C3Q shell "su -c 'ksud module install /data/local/tmp/oriole_tuner.zip'"`.
  Expected: `ksud` installs module cleanly without errors.

- [ ] **Step 3: Live smoke test (post-reboot or direct script verification)**
  Verify `/data/adb/oriole_tuner/games.list` exists, run `tunables.sh` dry/live switch check via ADB, confirm `sched_pixel`, `mali`, and `cpuctl` values match spec.

- [ ] **Step 4: Commit**
  ```bash
  git add scripts/build-zip.ps1
  git commit -m "chore: add KSU zip packager script"
  ```
