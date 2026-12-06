# Oriole Dynamic Game & Battery Tuner — Design Spec

## Intent & Why
Build a KernelSU Next module (`oriole_tuner`) for **Google Pixel 6 (Oriole, Tensor GS101)** running **Android 17 (`CP3A.261005.002.A2`)** and **kernel `6.1.162-android14-11-g9a0ea87-ab20261204`** with **`ksud 3.4.2`** and **`magic_mount_rs`**.
Goal: keep gaming FPS stable with zero lag/stutter while preserving daily battery life, replacing FKM and GCBoost completely.

## Goals, Non-Goals, Anti-Goals
- **Goals**:
  - Auto-switch between `DAILY` (battery-friendly, stock-balanced) and `GAME` (low-latency `uclamp`, GPU min-freq floor, thermal-aware CPU cap) based on foreground package.
  - Sleep with zero tuning overhead when screen is off (`/sys/class/backlight/panel0-backlight/brightness == 0`).
  - Smooth thermal guard before Oriole's `/vendor/etc/thermal_info_config.json` PID cliffs (`VIRTUAL-SKIN-CPU` at 41.0°C, `VIRTUAL-SKIN-CPU-GPU` at 45.0°C).
  - Manageable via KSU Next `action.sh` and `webroot/index.html` WebUI, plus `games.list` config.
- **Non-Goals**:
  - Overclocking or disabling hardware thermal safety shutoffs (`>=52°C`).
  - Modifying `/vendor` files via `magic_mount` (`powerhint.json` / `thermal_info_config.json`).
- **Anti-Goals**:
  - Polling `dumpsys` while screen is off.
  - Re-writing sysfs nodes on every poll tick when profile has not changed.

## Constraints (Observed on `1C181FDF600C3Q`)
- **Shell**: `/data/adb/ksu/bin/busybox` (`BusyBox v1.36.1.1`, `ash`).
- **CPU (`sched_pixel`)**: `policy0` (300–1803 MHz), `policy4` (400–2253 MHz), `policy6` (500–2802 MHz); `pmu_limit_enable=true`.
- **GPU (`1c500000.mali`)**: `151000..848000` kHz, governor `quickstep`, `dvfs_period`, `power_policy=adaptive`.
- **cgroups**: `/dev/cpuctl/{top-app,foreground,background}/cpu.uclamp.{min,max,latency_sensitive}`.
- **Thermal**: `thermal_zone17` (`quiet_therm`), `thermal_zone9` (`BIG`).
- **Existing modules**: `TA_utl` is Tricky Addon (no conflict). FKM & GCBoost will be replaced by this module.

## Approaches Considered
- **Approach A (Selected) — Shell Watcher (`service.sh`) + `games.list` + KSU WebUI/Action**: Uses KSU BusyBox `ash`, zero external compiler needed, zero `/vendor` mount risk, easy live ADB tuning.
- **Approach B — Native C/ARM64 Daemon**: Lowest polling overhead, but requires cross-compilation toolchain and adds build complexity.
- **Approach C — Magic Mount `/vendor/etc/powerhint.json` + `thermal_info_config.json`**: Zero daemon, but rigid and breaks on vendor updates.

## Architecture & Profiles
- **`DAILY` Profile**:
  - `top-app`: `uclamp.latency_sensitive=0`, `uclamp.min=0.00`; `background`: `uclamp.max=max`.
  - `sched_pixel`: `policy0` (`down=5000`, `limit=1401000`), `policy4` (`down=20000`, `limit=1836000`), `policy6` (`down=20000`, `limit=2507000`).
  - Mali GPU: `scaling_min_freq=151000`, `scaling_max_freq=848000`, `dvfs_period=20`.
  - I/O & VM: `mq-deadline`, `vm.swappiness=60`.
- **`GAME` Profile**:
  - `top-app`: `uclamp.latency_sensitive=1`, `uclamp.min=15.00`; `background`: `uclamp.max=50.00`.
  - `sched_pixel`: `policy0` (`down=5000`, `limit=1598000`), `policy4` (`down=10000`, `limit=1999000`), `policy6` (`down=10000`, `limit=2401000`).
  - Mali GPU: `scaling_min_freq=302000`, `scaling_max_freq=848000`, `dvfs_period=10`.
  - I/O & VM: `kyber` (fallback `mq-deadline`), `vm.swappiness=40`.
- **Thermal Guard (`GAME` only)**:
  - `quiet_therm >= 43000`: step down `policy6` `limit_frequency=2188000`, Mali `scaling_max_freq=701000`.
  - `quiet_therm < 40000`: restore `GAME` caps (`2401000` / `848000`).
- **Default `games.list`**: `com.HoYoverse.Planet`, `com.levelinfinite.sgameGlobal.midaspay`, `com.lightcore.endlessgradespixelsaga`, `pl.idreams.cotd`.
