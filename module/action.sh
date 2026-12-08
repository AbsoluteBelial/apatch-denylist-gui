#!/system/bin/sh
# APatch 模块快捷操作：输出运行状态并扫描本次开机以来未隐藏的崩溃 App
MODDIR="${0%/*}"
CTL="$MODDIR/denyctl.sh"

echo "=== Denylist GUI (APatch) ==="
eval "$(sh "$CTL" status 2>/dev/null)"
echo "APatch: ${apatch:-unknown}"
echo "Zygisk: ${zygisk:-unknown} (denylist_enforce=${enforce:-unknown})"
echo "Denylist: ${excluded:-0} excluded | ${allowed:-0} root-granted"

if [ "$zygisk" = "zygisknext" ] && [ "$enforce" != "1" ]; then
  echo ""
  echo "[!] WARNING: Zygisk Next denylist_enforce=$enforce (expected 1 = Enforced)."
  echo "    Unmount-only / disabled mode still injects into excluded apps and may crash RASP/banking apps."
fi

echo ""
echo "--- Crash scan (since boot, not yet excluded) ---"
CFG=/data/adb/ap/package_config
hits=$(sh "$CTL" scan 2>/dev/null | while IFS='|' read -r pkg tag; do
  [ -z "$pkg" ] && continue
  if [ -f "$CFG" ] && awk -F, -v P="$pkg" 'NR>1 && $1==P && $2==1{f=1;exit} END{exit !f}' "$CFG"; then
    continue
  fi
  echo "  [$tag] $pkg"
done)
if [ -n "$hits" ]; then
  printf '%s\n' "$hits"
else
  echo "  (none)"
fi
echo ""
echo "Open WebUI (Modules -> Denylist GUI -> Open) to toggle switches."
