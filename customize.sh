#!/system/bin/sh
# Installer script for Oriole Dynamic Game & Battery Tuner

DEVICE="$(getprop ro.product.device)"
if [ "$DEVICE" != "oriole" ]; then
  abort "! Unsupported device: $DEVICE (expected oriole)"
fi

ui_print "- Installing Oriole Dynamic Game & Battery Tuner"

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
set_perm "$MODPATH/common/tunables.sh" 0 0 0755
set_perm "$MODPATH/common/watchdog.sh" 0 0 0755

CONFIG_DIR="/data/adb/oriole_tuner"
mkdir -p "$CONFIG_DIR"
chmod 0755 "$CONFIG_DIR"

# Snapshot the nodes before this module ever writes, so uninstall can restore the
# values the device actually shipped with. On a fresh install nothing has been
# tuned yet; on an upgrade the old values are already gone, so an existing
# backup.conf is never overwritten.
if [ ! -s "$CONFIG_DIR/backup.conf" ]; then
  BACKUP_FILE="$CONFIG_DIR/backup.conf" . "$MODPATH/common/backup.sh"
  for n in \
    /dev/cpuctl/top-app/cpu.uclamp.latency_sensitive \
    /dev/cpuctl/top-app/cpu.uclamp.min \
    /dev/cpuctl/background/cpu.uclamp.max \
    /sys/devices/system/cpu/cpufreq/policy0/sched_pixel/down_rate_limit_us \
    /sys/devices/system/cpu/cpufreq/policy0/sched_pixel/limit_frequency \
    /sys/devices/system/cpu/cpufreq/policy4/sched_pixel/down_rate_limit_us \
    /sys/devices/system/cpu/cpufreq/policy4/sched_pixel/limit_frequency \
    /sys/devices/system/cpu/cpufreq/policy6/sched_pixel/down_rate_limit_us \
    /sys/devices/system/cpu/cpufreq/policy6/sched_pixel/limit_frequency \
    /sys/devices/platform/1c500000.mali/scaling_min_freq \
    /sys/devices/platform/1c500000.mali/scaling_max_freq \
    /sys/devices/platform/1c500000.mali/dvfs_period \
    /sys/devices/platform/1c500000.mali/power_policy \
    /sys/block/sda/queue/scheduler \
    /proc/sys/vm/swappiness ; do
    bk_save "$n"
  done
  chmod 0644 "$CONFIG_DIR/backup.conf"
  ui_print "- Snapshot stock sysfs values for uninstall restore"
else
  ui_print "- Preserved existing sysfs backup"
fi

if [ ! -f "$CONFIG_DIR/games.list" ]; then
  cat << 'EOF' > "$CONFIG_DIR/games.list"
com.HoYoverse.Planet
com.levelinfinite.sgameGlobal.midaspay
com.lightcore.endlessgradespixelsaga
pl.idreams.cotd
EOF
  chmod 0644 "$CONFIG_DIR/games.list"
  ui_print "- Seeded default games.list"
else
  ui_print "- Preserved existing games.list"
fi

if [ ! -f "$CONFIG_DIR/mode" ]; then
  printf 'auto\n' > "$CONFIG_DIR/mode"
  chmod 0644 "$CONFIG_DIR/mode"
  ui_print "- Seeded default mode (auto)"
else
  ui_print "- Preserved existing mode"
fi
