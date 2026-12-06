# Honor of Kings Optimizer (`hok_opt`) Design

## Goal
Companion KernelSU Next module for Google Pixel 6 (`oriole`, Android 17) that reduces 5v5 teamfight framedrops, micro-stutter, and sudden lag in Honor of Kings (`com.levelinfinite.sgameGlobal.midaspay`) while maintaining **0% conflict** with `oriole_tuner`.

## Non-Goals & Anti-Goals
- Does **not** touch CPU (`policy0/4/6`, `uclamp`), Mali GPU sysfs, `kyber`, `swappiness`, or `oriole_tuner` thermal guard (`oriole_tuner` already includes `com.levelinfinite.sgameGlobal.midaspay` in `games.list`).
- Does **not** use `cmd game` (`GameManagerService` rejects `com.levelinfinite.sgameGlobal.midaspay` because its manifest omits `android:appCategory="game"`).
- Does **not** use `cmd power set-fixed-performance-mode-enabled` or modify `/vendor/etc/thermal_info_config.json` / LMK.
- **Anti-goal**: Do not touch HoK telemetry/tracker threads (`bd_tracker*`, `INTLreport*`, `APM-*`, `Firebase*`) or apply `SCHED_FIFO`/`SCHED_RR`, which risks lock inversion or ANRs.
- **Anti-goal**: Do not raise thermal throttle limits or hold high CPU floors continuously (causes Tensor GS101 thermal spiral in mid/late-game).

## Verified Device Constraints (`1C181FDF600C3Q`)
- `com.levelinfinite.sgameGlobal.midaspay` (`versionName=12.1.1.1`) defaults to `status=speed-profile` (`reason=bg-dexopt`), leaving unprofiled 5v5 skill/effect paths to JIT at runtime.
- `/data/adb/ksu/bin/busybox renice <PRIORITY> -p <ID>` (without `-n`) sets **absolute** nice value; `/system/bin/renice -n <INC> -p <ID>` is **relative** (`INCREMENT`).
- `/system/bin/ionice -c 2 -n 0 -p <PID>` sets best-effort I/O priority `0` (default observed on HoK was `unknown: prio 0`).
- Critical HoK threads (`UnityMain`, `UnityGfxDeviceW`, `RenderThread`, `mali-cmar-backe`, `AudioThread`) run on `SCHED_OTHER` (priority `0`), so `renice` directly controls their CFS weight.
- `cmd package compile` must never redirect stdout/stderr directly to a file under `/data/adb/` (`adb_data_file` Binder SELinux `Failed transaction (2147483646)`); capture via `$(...)` or pipe through `cat`.

## Approaches Considered
1. **Approach A (Selected) — Companion Runtime & AOT Booster (`hok_opt`)**:
   - Dedicated `hok_opt` module combining ART `speed` AOT compilation, selective thread/process `renice` + `ionice`, and optional background app `am send-trim-memory` on HoK foreground entry.
   - *Trade-off*: Zero sysfs conflict with `oriole_tuner` and no extra heat, though it cannot force lower render resolution (`cmd game` unsupported).
2. **Approach B — Aggressive `oriole_tuner` Override for HoK**:
   - Raise `uclamp.min` (`30-40%`) and relax the `43°C` thermal guard inside `oriole_tuner` for HoK.
   - *Trade-off*: Touches `oriole_tuner` and accelerates Tensor GS101 heat/throttling during long matches.
3. **Approach C — Hybrid (`hok_opt` + Temporary `uclamp` Boost)**:
   - Approach A plus temporary `uclamp.min` overrides from `hok_opt`.
   - *Trade-off*: Overlaps sysfs ownership with `oriole_tuner`.

**Why Approach A**: Most stable on Pixel 6 (`oriole`) because `oriole_tuner` already manages CPU/GPU/thermal cleanly, while 5v5 stutters stem from JIT misses (`speed-profile`) and thread/I/O contention when 10 heroes cast abilities.

## Architecture
Self-contained module under `hok_opt/` in the `Oriole` workspace, packaged independently into `dist/hok_opt-v1.0.0.zip`.

### Components
1. **`hok_opt/module.prop`**
   - `id=hok_opt`, `name=Honor of Kings Optimizer (Oriole)`, `version=v1.0.0`, `versionCode=1`.
2. **`hok_opt/common/presets.sh`**
   - POSIX / BusyBox `ash` helper defining 3 presets (`balanced` default, `teamfight`, `off`) persisted in `/data/adb/hok_opt/preset`:
     - `balanced`: `ensure_aot_speed()` + main process `renice -10` (absolute via KSU BusyBox `renice`, fallback relative delta via `/system/bin/renice`) + `ionice -c 2 -n 0`.
     - `teamfight`: everything in `balanced` + selective thread `renice -12` on critical HoK threads (`UnityMain`, `UnityGfxDeviceW`, `RenderThread`, `Job.worker 0`, `Job.worker 1`, `ShaderCompileWo`, `Loading.AsyncRe`, `mali-cmar-backe`, `mali-utility-wo`, `hwuiTask0`, `hwuiTask1`, `Network Thread0`, `Network Thread1`, `Network Thread2`, `AudioThread`, `AK::IOThread`) + one-shot `am send-trim-memory <pkg> RUNNING_CRITICAL` on non-critical third-party background processes on HoK foreground entry.
     - `off`: disables runtime boosting and skips AOT triggers.
   - `ensure_aot_speed()` checks `dumpsys package com.levelinfinite.sgameGlobal.midaspay` (`versionCode` + `status=speed`) and runs `cmd package compile -m speed -f com.levelinfinite.sgameGlobal.midaspay` via pipe/subshell only when needed.
3. **`hok_opt/customize.sh`**
   - Installs module files (`0755` on scripts), initializes `/data/adb/hok_opt/preset` (`balanced` if missing, preserved on upgrade), and runs `ensure_aot_speed` (pipe-safe) if HoK is installed.
4. **`hok_opt/service.sh`**
   - Waits for `sys.boot_completed=1`, runs `ensure_aot_speed` once in background, and runs a low-overhead event/state-transition watcher:
     - Sleeps (`10s`) when screen is off (`/sys/class/backlight/panel0-backlight/brightness` == `0`).
     - Polls foreground package (`dumpsys activity activities`) every `3s` when screen is on.
     - Applies preset boost **only on transition** (HoK enters foreground or PID changes, or preset changes) — never re-applies `renice`/`trim-memory` every tick.
     - Writes current state (`PRESET`, `ACTIVE`, `PID`, `THREADS_BOOSTED`) atomically to `/data/adb/hok_opt/state`.
5. **`hok_opt/action.sh`**
   - Cycles `balanced -> teamfight -> off -> balanced`, updates `/data/adb/hok_opt/preset`, and prints current state + `dexopt` status.
6. **`hok_opt/webroot/index.html`**
   - Dark-themed KSU WebUI (`ksu.exec`) displaying active preset, live HoK PID & boost state, `dexopt` status, one-tap preset buttons (`Balanced`, `Teamfight`, `Off`), and `Compile Speed (Anti-Stutter)` button.
7. **`hok_opt/tests/test_presets.sh`** & **`scripts/build-hok-zip.ps1`**
   - Unit tests with mocked `cmd`, `dumpsys`, `renice`, `ionice`, `am`, and `/proc/<pid>/task/*/comm` fixtures verifying:
     - Preset persistence & invalid preset fallback
     - `ensure_aot_speed` skip/trigger logic & pipe-safe output handling
     - Selective thread matching (boosts `UnityMain`/`RenderThread`/`mali-cmar-backe`, ignores `bd_tracker*`/`INTLreport*`)
     - Transition-only boost behavior (no repeated work on steady state)
   - PowerShell build script producing `dist/hok_opt-v1.0.0.zip` with LF line endings.

## Verification Plan
- Run `hok_opt/tests/test_presets.sh` (plus existing `tests/test_tunables.sh`, `tests/test_watcher.sh`, `petit_planet_opt/tests/test_presets.sh`) on `1C181FDF600C3Q`.
- Build `dist/hok_opt-v1.0.0.zip`, install via `/data/adb/ksud module install`, reboot/start service, and verify live HoK (`com.levelinfinite.sgameGlobal.midaspay`) `dexopt=speed`, thread nice values, `ionice`, `action.sh`, and coexistence with `oriole_tuner` and `petit_planet_opt`.
