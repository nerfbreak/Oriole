# Oriole

KernelSU Next modules for the **Google Pixel 6** — dynamic CPU/GPU/thermal tuning and per-game optimisation, built to be removed as cleanly as they are installed.

[![CI](https://github.com/nerfbreak/Oriole/actions/workflows/ci.yml/badge.svg)](https://github.com/nerfbreak/Oriole/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/nerfbreak/Oriole?label=release)](https://github.com/nerfbreak/Oriole/releases/latest)
[![Platform](https://img.shields.io/badge/platform-oriole%20%C2%B7%20Android%2017-informational)](#compatibility)
[![License](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

---

## Why this exists

Most tuning modules write kernel tunables and never put them back. Pull the module and the device is left with capped clocks, a non-default I/O scheduler and a swappiness value nobody remembers choosing. These three modules are built around the opposite rule: **every value written is recorded first, and every value is restored on removal.**

They are also built to coexist. `oriole_tuner` alone owns CPU, GPU, scheduler and thermal sysfs. The two game modules never write sysfs at all — they use `cmd game`, `renice`, `ionice` and ART compilation, which are process- and system-scoped.

---

## Compatibility

| | |
| :--- | :--- |
| Device | Google Pixel 6 — `oriole` |
| SoC | Google Tensor GS101 |
| Android | 17 (SDK 37) |
| Root | KernelSU Next |
| Architecture | `arm64-v8a` |
| Shell | POSIX `ash` / `mksh`, no bashisms |

The modules refuse to install on any device whose `ro.product.device` is not `oriole`.

---

## Modules

| Module | Scope | What it does | Download |
| :--- | :--- | :--- | :--- |
| **`oriole_tuner`** | System-wide | Switches CPU/GPU/I/O/VM between `GAME` and `DAILY` based on the foreground app, with a thermal guard | [`oriole_tuner`](https://github.com/nerfbreak/Oriole/releases/latest) |
| **`petit_planet_opt`** | Petit Planet | GameManager resolution/FPS presets plus ART `speed` compilation | [`petit_planet_opt`](https://github.com/nerfbreak/Oriole/releases/latest) |
| **`hok_opt`** | Honor of Kings | ART `speed` compilation and selective thread/I/O priority boosting | [`hok_opt`](https://github.com/nerfbreak/Oriole/releases/latest) |

Install any subset. Each module is self-contained; nothing reaches across module directories at runtime.

---

## `oriole_tuner`

### Profiles

`GAME` applies while a package from `games.list` is in the foreground; `DAILY` applies otherwise. Both write the same node set.

| Node | `DAILY` (kernel default) | `GAME` |
| :--- | :--- | :--- |
| `top-app/cpu.uclamp.min` | `0.00` | `15.00` |
| `top-app/cpu.uclamp.latency_sensitive` | `0` | `1` |
| `background/cpu.uclamp.max` | `max` | `50.00` |
| `policy0/sched_pixel/limit_frequency` | `1401000` | `1598000` |
| `policy4/sched_pixel/limit_frequency` | `1836000` | `1999000` |
| `policy6/sched_pixel/limit_frequency` | `2507000` | `2401000` |
| `policy4`, `policy6 down_rate_limit_us` | `20000` | `10000` |
| `mali/scaling_min_freq` | `151000` | `302000` |
| `mali/dvfs_period` | `20` | `10` |
| `sda/queue/scheduler` | `mq-deadline` | `kyber` |
| `vm/swappiness` | `60` | `40` |

`DAILY` is not an arbitrary profile — it is the kernel's own default state on this device, confirmed by disabling the module and rebooting. That is what makes removal safe: the module restores what the device shipped with.

Every value is read directly from sysfs on a Pixel 6 after switching profiles, not transcribed from an earlier version.

### Watcher

`service.sh` runs once at boot and adapts its own polling rate:

| Condition | Poll interval |
| :--- | :--- |
| Screen off | `20s` |
| Manual `game` mode | `5s` |
| Manual `daily` mode | `20s` |
| `auto`, game foreground | `5s` |
| `auto`, anything else | `10s` |

No path polls faster than 5 seconds. Foreground detection uses `dumpsys window displays` with `grep -m1`, which exits on the first match and terminates the dump early. Measured on device: **28 ms → 17 ms per detection**, **1200 → 360 polls/hour**, **33.6 s → 6.1 s CPU/hour** compared with the original 3-second `dumpsys activity activities` loop.

Screen state comes from `debug.tracing.screen_state`, falling back to the backlight node. An undiscovered state is treated as *on*: a game that starts while the property is missing still receives its boost.

### Thermal guard

Engages when the skin sensor reaches `43 °C` and releases below `40 °C`, with hysteresis so it cannot oscillate at the threshold. While throttled, `policy6` is limited to `2188000` and Mali to `701000`.

The sensor is found by `type` (`quiet_therm`), not by a fixed index. **The index moves between boots** — observed at `thermal_zone16`, then `17`, then `19` on the same device. If no zone matches, the guard stays inactive and the state file records `THERMAL=unavailable` rather than reading a misleading number.

Celsius and millidegree readings are both normalised; this device reports some zones in each.

### Controls

- **KSU WebUI** — `Auto` / `Game` / `Daily`, live telemetry, and a `games.list` editor.
- **Action button** — cycles `auto → game → daily` and prints profile, temperature and foreground package.
- **CLI** — read `/data/adb/oriole_tuner/state` for `PROFILE`, `THROTTLED`, `PKG`, `TEMP`, `FG`, `SCREEN`, `THERMAL`, `THERMAL_NODE`.

---

## `hok_opt`

Target: `com.levelinfinite.sgameGlobal.midaspay`.

### Presets

| Preset | Behaviour |
| :--- | :--- |
| `balanced` *(default)* | ART `speed` AOT, main process `renice -10`, `ionice -c 2 -n 0` |
| `teamfight` | `balanced` plus `renice -12` on critical threads, and a one-shot `am send-trim-memory RUNNING_CRITICAL` on non-critical third-party background apps |
| `off` | Releases any active boost; disables the boot AOT trigger |

Critical threads: `UnityMain`, `UnityGfxDeviceW`, `RenderThread`, `Job.worker*`, `ShaderCompileWo`, `Loading.AsyncRe`, `mali-cmar-backe`, `mali-utility-wo`, `hwuiTask*`, `Network Thread*`, `AudioThread`, `AK::IOThread`.

### Boost lifecycle

A boost is identified by `pid:preset` and persisted in `/data/adb/hok_opt/boosted`. Each poll compares the recorded signature with the wanted one and releases whenever they differ.

This matters in practice. The game restarts its main process during launch, and a release triggered only by an observed transition can be missed — leaving the process at `-10` with nothing left to lower it. Persisting the signature makes release survive a missed iteration and a daemon restart.

Priority is only lowered where this module raised it: a value the system or another module changed is left alone. Toybox's `Best-effort: prio 4` output and its `-c 0` + `-n 0` requirement are both handled.

### Watcher

| Condition | Poll interval |
| :--- | :--- |
| Preset `off` | `30s` |
| Game not installed | `60s` |
| Screen off | `20s` |
| Foreground is not the game | `10s` |
| Game active | `5s` |

The watcher reads the tuner's cached foreground package when it is fresh, and falls back to its own `dumpsys` when it is not — so `hok_opt` works with or without `oriole_tuner` installed.

Note: while the preset is `off` the daemon sleeps 30 s, so switching back to `balanced` can take up to that long to re-apply.

---

## `petit_planet_opt`

Target: `com.HoYoverse.Planet`.

| Preset | GameManager result |
| :--- | :--- |
| `cool` | downscale `0.75`, `60 fps` |
| `balanced` *(default)* | downscale `0.85`, `60 fps` |
| `sharp` | downscale `0.90`, `60 fps` |
| `native` | `cmd game reset` — intervention removed, mode returns to `standard` |

ART `speed` compilation is applied automatically, tracked by package version code so it is not repeated on every boot. The daemon waits for `GameManagerService` readiness on Android 17 and re-applies the saved preset after boot, with a bounded retry.

All four presets were verified against real GameManager state via `cmd game list-configs`, not only against the saved preset file.

---

## Installation

1. Download the module `.zip`(s) from [Releases](https://github.com/nerfbreak/Oriole/releases/latest).
2. Open **KernelSU Next Manager** → **Modules** → **Install**, flash the zip(s).
3. **Reboot once.**

Configuration lives outside the module directory and survives upgrades:

```
/data/adb/oriole_tuner/        games.list, mode, state, backup.conf, service.log
/data/adb/petit_planet_opt/    preset, compiled_version, service.log
/data/adb/hok_opt/             preset, state, boosted, compiled_version, service.log
```

Upgrading from **v1.0.0** is supported. v1.0.0's watchdog spawned a new daemon every 30 seconds until RAM ran out; that is fixed here and is the only reason a v1.0.0 install should not be kept.

---

## Uninstall and safety

Each module ships an `uninstall.sh` that KernelSU runs on removal.

`oriole_tuner` records every node it touches in `backup.conf`, **at install time, before the first write**, and restores all of them on removal. The snapshot is taken once and never overwritten by an upgrade, so an upgrade cannot record already-tuned values as the original.

Verified end to end on device: with sysfs forced into `GAME`, running `uninstall.sh` returned every node — including the two selection-list nodes, `queue/scheduler` and `mali/power_policy` — to the recorded stock value, removed the config directory, and left no daemon behind.

`petit_planet_opt` runs `cmd game reset` before removal so GameManager returns to stock. `hok_opt` stops its daemon and removes its config; its boosts are process-scoped and die with the process.

A watchdog keeps each daemon alive. Exactly one instance runs: a restarted daemon is told not to spawn a second watchdog. Verified by killing the daemons twice and confirming the process count stays at one service and one watchdog per module.

---

## Verification

**289 assertions across 8 suites**, green on device, on Linux host, and in CI:

| Suite | Assertions |
| :--- | ---: |
| `tests/test_lib.sh` | 49 |
| `tests/test_backup.sh` | 11 |
| `tests/test_watchdog.sh` | 5 |
| `tests/test_tunables.sh` | 54 |
| `tests/test_watcher.sh` | 27 |
| `petit_planet_opt/tests/test_presets.sh` | 46 |
| `hok_opt/tests/test_presets.sh` | 64 |
| `hok_opt/tests/test_watcher.sh` | 33 |

Suites run under `ASH_STANDALONE=1` on device and under BusyBox static in CI. CI also runs `busybox ash -n` over every script and builds all three zips.

### Verified on hardware

| Check | Result |
| :--- | :--- |
| `GAME` ↔ `DAILY` sysfs switch | Values move to the `GAME` column on game foreground and return exactly on exit |
| Screen state source | `debug.tracing.screen_state` = `2` when on; backlight fallback present |
| Thermal sensor discovery | `quiet_therm` found by type; index observed at 16, 17 and 19 across boots |
| Foreground detection | `dumpsys window displays \| grep -m1` returns the focused package |
| `dumpsys activity --local` | No focus line on this build — deliberately not used |
| Sysfs restore on uninstall | 15/15 nodes returned to the recorded stock value |
| Backup baseline | 15/15 match a snapshot taken with the module disabled |
| Priority release | Live process: nice `0 → -10 → 0`; ionice class back to NONE |
| Game end-to-end | Honor of Kings foreground → `nice=-10`, preset `off` → `nice=0` |
| Petit Planet presets | All four confirmed in GameManager (`Scaling` / `Fps` / `native` reset) |
| ART compilation | `arm64: [status=speed]` |
| Watchdog restart | Two kills, two restarts, still one service and one watchdog |
| Procfs reads | `swappiness`, `dirty_ratio`, `rmem_max` read in full under mksh |

### Not yet proven

Stated so nothing here reads stronger than it is:

- **Thermal guard engagement.** The device idled at 35–40 °C; the 43 °C threshold was never crossed, so the throttle writes are unit-tested only. `THROTTLED=0` in every reading.
- **Long soak.** Runtime during testing stayed under an hour.
- **Battery drain in mAh.** The polling change removes about 27.5 s of CPU per hour, which is roughly 0.1 % of this device's pack — below what an idle A/B can resolve. No drain figure is claimed.
- **WebUI `ksu.exec` bridge.** Only the shell side is exercised.

---

## Troubleshooting

**Daemon not running.** Check the pidfile and log:

```sh
su -c 'cat /data/adb/oriole_tuner/service.pid; tail -n 20 /data/adb/oriole_tuner/service.log'
```

**State looks stale or wrong.** Read the state file — it is written atomically and is the daemon's own view:

```sh
su -c 'cat /data/adb/oriole_tuner/state'
```

`THERMAL=unavailable` means no thermal zone matched on this boot; the guard is inactive and the temperature shown is not a guard reading.

**A game is not switching profiles.** Confirm the package is listed, then check the detected foreground:

```sh
su -c 'cat /data/adb/oriole_tuner/games.list'
su -c 'grep ^FG= /data/adb/oriole_tuner/state'
```

**Removing a module did not restore values.** `backup.conf` holds what was recorded; compare it against the live nodes:

```sh
su -c 'cat /data/adb/oriole_tuner/backup.conf'
```

---

## Building from source

Requires Windows PowerShell (5.1 or later) or `pwsh` on Linux/macOS.

```powershell
powershell -ExecutionPolicy Bypass -File scripts/build.ps1
```

Builds all three modules into `dist/`. The version is read from each `module.prop`, so a version bump needs no script edit. Output is written with normalised LF endings and each zip entry path is checked for backslashes.

`common/lib.sh`, `common/backup.sh` and `common/watchdog.sh` live once at the repository root; the build copies them into each zip so every module stays self-contained.

---

## Repository layout

```
module.prop            module metadata
service.sh             boot daemon: profile switching and thermal guard
action.sh              KernelSU action button
customize.sh           installer: device check, perms, stock sysfs snapshot
uninstall.sh           stop daemons, restore sysfs, remove config
common/                shared helpers, copied into every zip
  lib.sh               screen state, polling, thermal discovery, logging
  backup.sh            record and restore sysfs originals
  tunables.sh          profile definitions
  watchdog.sh          single-instance daemon supervisor
webroot/index.html     KSU WebUI
tests/                 shell test suites
scripts/build.ps1      build all three modules
petit_planet_opt/      Petit Planet module
hok_opt/               Honor of Kings module
```

---

## License

[MIT](LICENSE).
