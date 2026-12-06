# Petit Planet Optimizer (`petit_planet_opt`) Design

## Goal
Companion KernelSU Next module for Google Pixel 6 (`oriole`, Android 17) that eliminates Petit Planet (`com.HoYoverse.Planet`) GPU overload, heat buildup, and compilation stutter while maintaining **0% conflict** with `oriole_tuner`.

## Non-Goals
- Does **not** touch CPU (`policy0/4/6`, `uclamp`), Mali GPU sysfs, `kyber`, `swappiness`, or `oriole_tuner` thermal guard.
- Does **not** use `cmd power set-fixed-performance-mode-enabled` (verified in `/vendor/etc/powerhint.json` to lock all CPU clusters to `9999999`, conflicting with `oriole_tuner`).
- Does **not** run a background polling daemon (0% CPU/battery overhead).
- Does **not** modify `/vendor/etc/thermal_info_config.json` or LMK/memory killer settings.

## Architecture
Self-contained module under `petit_planet_opt/` in the `Oriole` workspace, packaged independently into `dist/petit_planet_opt-v1.0.0.zip`.

### Components
1. **`petit_planet_opt/module.prop`**
   - `id=petit_planet_opt`, `name=Petit Planet Optimizer (Oriole)`, `version=v1.0.0`, `versionCode=1`.
2. **`petit_planet_opt/common/presets.sh`**
   - POSIX / BusyBox `ash` helper defining 4 presets for `com.HoYoverse.Planet`:
     - `cool`: `--downscale 0.75 --fps 60`
     - `balanced` (default): `--downscale 0.85 --fps 60`
     - `sharp`: `--downscale 0.90 --fps 60`
     - `native`: `reset` (`disable` / `0`)
   - Persists active preset to `/data/adb/petit_planet_opt/preset`.
   - Applies via `cmd game set` (or `cmd game reset` for `native`).
   - Provides `ensure_aot_speed()` which checks `dumpsys package com.HoYoverse.Planet` (`versionCode` + `status=speed`) and runs `cmd package compile -m speed -f com.HoYoverse.Planet` only when needed (skipping if APK is missing or already `speed` for current `versionCode`).
3. **`petit_planet_opt/customize.sh`**
   - Installs `common/presets.sh`, initializes `/data/adb/petit_planet_opt/preset` (`balanced` if unset), applies `balanced` preset, and runs `ensure_aot_speed` (non-blocking or cleanly logged) if `com.HoYoverse.Planet` is installed.
4. **`petit_planet_opt/service.sh`**
   - One-shot `late_start service` script (exits cleanly after running, no loop):
     - Waits for `sys.boot_completed=1`.
     - Re-applies saved preset from `/data/adb/petit_planet_opt/preset`.
     - Checks `ensure_aot_speed()` in background so APK updates automatically re-compile to `speed` without delaying boot.
5. **`petit_planet_opt/action.sh`**
   - Cycles through `balanced -> cool -> sharp -> native -> balanced` when triggered from KSU Manager, prints current `cmd game list-configs` and `dexopt` status.
6. **`petit_planet_opt/webroot/index.html`**
   - Lightweight KSU WebUI (using `ksu.exec`) showing:
     - Active preset, `cmd game list-configs com.HoYoverse.Planet`, `dexopt` compile status, and `/data` free space.
     - One-tap preset buttons (`Cool 0.75`, `Balanced 0.85`, `Sharp 0.90`, `Native`).
     - One-tap `Compile Speed (Anti-Stutter)` button.
7. **`petit_planet_opt/tests/test_presets.sh`** & **`scripts/build-petit-zip.ps1`**
   - Unit tests with mocked `cmd` / `dumpsys` binaries verifying preset application, `native` reset, invalid preset fallback, and `ensure_aot_speed` skip/trigger logic.
   - Build script producing `dist/petit_planet_opt-v1.0.0.zip` with LF line endings.

## Verification Plan
- Run `petit_planet_opt/tests/test_presets.sh` on `1C181FDF600C3Q` (`sh` / BusyBox `ash`).
- Build `dist/petit_planet_opt-v1.0.0.zip`, install via `/data/adb/ksud module install`, and verify live `cmd game list-configs`, `action.sh` preset switching, and coexistence with `oriole_tuner`.
