#!/system/bin/sh
# Installer script for Petit Planet Optimizer (Oriole)

DEVICE="$(getprop ro.product.device)"
if [ "$DEVICE" != "oriole" ]; then
  abort "! Unsupported device: $DEVICE (expected oriole)"
fi

ui_print "- Installing Petit Planet Optimizer (Oriole)"

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
set_perm "$MODPATH/common/presets.sh" 0 0 0755

CONFIG_DIR="/data/adb/petit_planet_opt"
mkdir -p "$CONFIG_DIR"
chmod 0755 "$CONFIG_DIR"

if [ ! -f "$CONFIG_DIR/preset" ]; then
  printf 'balanced\n' > "$CONFIG_DIR/preset"
  chmod 0644 "$CONFIG_DIR/preset"
  ui_print "- Seeded default preset (balanced)"
else
  ui_print "- Preserved existing preset"
fi

. "$MODPATH/common/presets.sh"

ACTIVE_PRESET="$(read_preset)"
if apply_preset "$ACTIVE_PRESET"; then
  ui_print "- Applied GameManager preset: $ACTIVE_PRESET"
else
  ui_print "! Warning: could not apply preset ($ACTIVE_PRESET) during install; service.sh will retry on boot"
fi

if get_pkg_version_code >/dev/null 2>&1; then
  ui_print "- Launching AOT speed compile check in background (log: $CONFIG_DIR/compile.log)"
  ensure_aot_speed 2>&1 | cat > "$CONFIG_DIR/compile.log" &
else
  ui_print "- $PKG not installed yet; skipping AOT compile"
fi
