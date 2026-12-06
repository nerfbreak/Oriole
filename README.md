# Oriole — Pixel 6 (`oriole`) KernelSU Next Gaming Modules

Zero-conflict KernelSU Next modules built and verified for **Google Pixel 6 (`oriole`, Android 17)**.

Download pre-built flashable `.zip` modules from [Releases (`v1.0.0`)](https://github.com/nerfbreak/Oriole/releases/tag/v1.0.0).

---

## Modules

| Module | Target | Focus | Zip |
| :--- | :--- | :--- | :--- |
| **`oriole_tuner`** | System-wide + `games.list` | Dynamic `GAME` / `DAILY` CPU, GPU, I/O, `uclamp`, and `43°C` thermal guard | `oriole_tuner-v1.0.0.zip` |
| **`petit_planet_opt`** | Petit Planet (`com.HoYoverse.Planet`) | GameManager downscale/FPS presets + ART `speed` AOT | `petit_planet_opt-v1.0.0.zip` |
| **`hok_opt`** | Honor of Kings (`com.levelinfinite.sgameGlobal.midaspay`) | ART `speed` AOT + `ionice` + selective critical thread `renice` + background trim | `hok_opt-v1.0.0.zip` |

All three modules are designed for **0% conflict**: `oriole_tuner` exclusively owns CPU/GPU/scheduler/thermal sysfs, while `petit_planet_opt` and `hok_opt` never write sysfs nodes.

### 1. `oriole_tuner`
- **Dynamic Watcher (`service.sh`)**: Sleeps when screen is off, polls foreground package when screen is on, switches between `DAILY` and `GAME` profiles via `games.list` (`com.HoYoverse.Planet`, `com.levelinfinite.sgameGlobal.midaspay`, `com.lightcore.endlessgradespixelsaga`, `pl.idreams.cotd`).
- **Tunables (`common/tunables.sh`)**: Tensor GS101 `policy0`/`policy4`/`policy6` `sched_pixel`, `top-app`/`background` `uclamp`, `1c500000.mali` GPU, `kyber`/`mq-deadline` I/O, `vm.swappiness`, and `43°C` hysteresis thermal guard (`quiet_therm`).
- **Controls**: KSU WebUI (`Auto` / `Game` / `Daily` + `games.list` editor) and `action.sh`.

### 2. `petit_planet_opt`
- **GameManager Presets (`petit_planet_opt/common/presets.sh`)**:
  - `cool`: `0.75` downscale / `60fps`
  - `balanced` (default): `0.85` downscale / `60fps`
  - `sharp`: `0.90` downscale / `60fps`
  - `native`: `cmd game reset`
- **AOT & Boot Persistence**: Runs `cmd package compile -m speed` automatically and re-applies the active mode on boot (`service.sh` waits for `GameManagerService` readiness on Android 17).
- **Controls**: KSU WebUI and `action.sh`.

### 3. `hok_opt`
- **Presets (`hok_opt/common/presets.sh`)**:
  - `balanced` (default): ART `speed` AOT + main process `renice -10` + `ionice -c 2 -n 0`
  - `teamfight`: `balanced` + selective `renice -12` on critical engine/render/GPU/audio/network threads (`UnityMain`, `UnityGfxDeviceW`, `RenderThread`, `Job.worker*`, `ShaderCompileWo`, `Loading.AsyncRe`, `mali-cmar-backe`, `mali-utility-wo`, `hwuiTask*`, `Network Thread*`, `AudioThread`, `AK::IOThread`) + one-shot `am send-trim-memory RUNNING_CRITICAL` on non-critical third-party background processes
  - `off`: disables runtime boosting and boot AOT trigger
- **Transition-Only Watcher (`hok_opt/service.sh`)**: Sleeps `10s` when screen is off, polls every `3s` when screen is on, and applies boost only on foreground entry, PID change, or preset change.
- **Controls**: KSU WebUI and `action.sh`.

---

## Installation
1. Download the module `.zip`(s) from [Releases](https://github.com/nerfbreak/Oriole/releases/tag/v1.0.0).
2. Open **KernelSU Next Manager** → **Modules** → **Install**, flash the zip(s), and **reboot once**.
3. User configs persist across upgrades under `/data/adb/oriole_tuner/`, `/data/adb/petit_planet_opt/`, and `/data/adb/hok_opt/`.

---

## Building from Source (Windows PowerShell)

```powershell
powershell -ExecutionPolicy Bypass -File scripts/build-zip.ps1
powershell -ExecutionPolicy Bypass -File scripts/build-petit-zip.ps1
powershell -ExecutionPolicy Bypass -File scripts/build-hok-zip.ps1
```

Outputs are written to `dist/` with normalized LF (`\n`) line endings.

## Verification
All shell unit tests run on-device under `ASH_STANDALONE=1` BusyBox `ash`:
- `tests/test_tunables.sh` (48 assertions)
- `tests/test_watcher.sh` (20 assertions)
- `petit_planet_opt/tests/test_presets.sh` (45 assertions)
- `hok_opt/tests/test_presets.sh` (53 assertions)
- `hok_opt/tests/test_watcher.sh` (16 assertions)
