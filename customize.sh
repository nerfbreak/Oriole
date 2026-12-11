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
