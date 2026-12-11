# Oriole — Pixel 6 (`oriole`) KernelSU Next Gaming Modules

Zero-conflict KernelSU Next modules built and verified for **Google Pixel 6 (`oriole`, Android 17)**.

Download pre-built flashable `.zip` modules from [Releases (`v1.1.0`)](https://github.com/nerfbreak/Oriole/releases/tag/v1.1.0).

---

## Modules

| Module | Target | Focus | Zip |
| :--- | :--- | :--- | :--- |
| **`oriole_tuner`** | System-wide + `games.list` | Dynamic `GAME` / `DAILY` CPU, GPU, I/O, `uclamp`, and `43°C` thermal guard | `oriole_tuner-v1.1.0.zip` |
| **`petit_planet_opt`** | Petit Planet (`com.HoYoverse.Planet`) | GameManager downscale/FPS presets + ART `speed` AOT | `petit_planet_opt-v1.1.0.zip` |
| **`hok_opt`** | Honor of Kings (`com.levelinfinite.sgameGlobal.midaspay`) | ART `speed` AOT + `ionice` + selective critical thread `renice` + background trim | `hok_opt-v1.1.0.zip` |

All three modules are designed for **0% conflict**: `oriole_tuner` exclusively owns CPU/GPU/scheduler/thermal sysfs, while `petit_planet_opt` and `hok_opt` never write sysfs nodes.

### 1. `oriole_tuner`
- **Dynamic Watcher (`service.sh`)**: Sleeps when screen is off, polls foreground package when screen is on, switches between `DAILY` and `GAME` profiles via `games.list` (`com.HoYoverse.Planet`, `com.levelinfinite.sgameGlobal.midaspay`, `com.lightcore.endlessgradespixelsaga`, `pl.idreams.cotd`).
- **Tunables (`common/tunables.sh`)**: Tensor GS101 `policy0`/`policy4`/`policy6` `sched_pixel`, `top-app`/`background` `uclamp`, `1c500000.mali` GPU, `kyber`/`mq-deadline` I/O, `vm.swappiness`, and `43°C` hysteresis thermal guard (`quiet_therm`).
- **Controls**: KSU WebUI (`Auto` / `Game` / `Daily` + `games.list` editor) and `action.sh`.
- **Safe removal (`uninstall.sh`)**: every sysfs node is snapshotted at install time, before the module first writes, and restored on uninstall. The stock values are recorded once and never overwritten by an upgrade.

### 2. `petit_planet_opt`
- **GameManager Presets (`petit_planet_opt/common/presets.sh`)**:
  - `cool`: `0.75` downscale / `60fps`
  - `balanced` (default): `0.85` downscale / `60fps`
  - `sharp`: `0.90` downscale / `60fps`
  - `native`: `cmd game reset`
- **AOT & Boot Persistence**: Runs `cmd package compile -m speed` automatically and re-applies the active mode on boot (`service.sh` waits for `GameManagerService` readiness on Android 17).
- **Uninstall**: `uninstall.sh` runs `cmd game reset` before removal, so GameManager returns to stock.
- **Controls**: KSU WebUI and `action.sh`.

### 3. `hok_opt`
- **Presets (`hok_opt/common/presets.sh`)**:
  - `balanced` (default): ART `speed` AOT + main process `renice -10` + `ionice -c 2 -n 0`
  - `teamfight`: `balanced` + selective `renice -12` on critical engine/render/GPU/audio/network threads (`UnityMain`, `UnityGfxDeviceW`, `RenderThread`, `Job.worker*`, `ShaderCompileWo`, `Loading.AsyncRe`, `mali-cmar-backe`, `mali-utility-wo`, `hwuiTask*`, `Network Thread*`, `AudioThread`, `AK::IOThread`) + one-shot `am send-trim-memory RUNNING_CRITICAL` on non-critical third-party background processes
  - `off`: disables runtime boosting and boot AOT trigger
- **Transition-Only Watcher (`hok_opt/service.sh`)**: Adaptive polling — `30s` preset `off`, `60s` game not installed, `20s` screen off, `10s` game not foreground, `5s` game active. Boosts on foreground entry, PID change, or preset change, and releases the previous boost when either changes. Reads the tuner's cached foreground package when fresh, else falls back to its own `dumpsys`.
- **Uninstall**: `uninstall.sh` stops the daemon and removes the config directory.
- **Controls**: KSU WebUI and `action.sh`.

---

## Installation
1. Download the module `.zip`(s) from [Releases](https://github.com/nerfbreak/Oriole/releases/tag/v1.1.0).
2. Open **KernelSU Next Manager** → **Modules** → **Install**, flash the zip(s), and **reboot once**.
3. User configs persist across upgrades under `/data/adb/oriole_tuner/`, `/data/adb/petit_planet_opt/`, and `/data/adb/hok_opt/`.

---

## Building from Source (Windows PowerShell)

```powershell
powershell -ExecutionPolicy Bypass -File scripts/build.ps1
```

Builds all three modules. The version is read from each `module.prop`, so a
version bump needs no script edit. Outputs are written to `dist/` with
normalized LF (`\n`) line endings.

## Verification
All shell unit tests run on-device under `ASH_STANDALONE=1` BusyBox `ash`, and in
CI under BusyBox static on Linux. 289 assertions across 8 suites:
- `tests/test_lib.sh` (49 assertions)
- `tests/test_backup.sh` (11 assertions)
- `tests/test_watchdog.sh` (5 assertions)
- `tests/test_tunables.sh` (54 assertions)
- `tests/test_watcher.sh` (27 assertions)
- `petit_planet_opt/tests/test_presets.sh` (46 assertions)
- `hok_opt/tests/test_presets.sh` (64 assertions)
- `hok_opt/tests/test_watcher.sh` (33 assertions)
