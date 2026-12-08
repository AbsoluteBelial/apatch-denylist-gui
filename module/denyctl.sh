#!/system/bin/sh
# denylist 后端：list | add PKG [force] | del PKG | scan | status
CFG=/data/adb/ap/package_config
LOCK=/data/adb/ap/package_config.lock
TMP=$CFG.gui.tmp
BAKDIR=/data/adb/denylist_gui_bak
HEADER="pkg,exclude,allow,uid,to_uid,sctx"
BB=/data/adb/ap/bin/busybox

valid_pkg() {
  case "$1" in
    ""|*[!A-Za-z0-9._]*) return 1 ;;
    *.*) return 0 ;;
    *) return 1 ;;
  esac
}

lock_cfg() {
  mkdir -p /data/adb/ap
  [ -f "$LOCK" ] || touch "$LOCK" 2>/dev/null
  if [ -x "$BB" ]; then
    exec 9>>"$LOCK" 2>/dev/null || return 0
    "$BB" flock -x 9 2>/dev/null || true
  elif command -v flock >/dev/null 2>&1; then
    exec 9>>"$LOCK" 2>/dev/null || return 0
    flock -x 9 2>/dev/null || true
  fi
}

ensure_cfg() {
  mkdir -p /data/adb/ap
  if [ ! -f "$CFG" ]; then
    printf '%s\n' "$HEADER" > "$CFG"
    chmod 600 "$CFG" 2>/dev/null
  elif [ ! -s "$CFG" ]; then
    printf '%s\n' "$HEADER" > "$CFG"
  fi
}

# $1=pkg $2=exclude(0/1) $3=optional allow(0/1, empty=keep)
rewrite() {
  awk -F, -v P="$1" -v E="$2" -v A="$3" \
    'BEGIN{OFS=","} NR==1{print;next} $1==P{$2=E; if(A!="")$3=A} {print}' "$CFG" > "$TMP" \
    && cat "$TMP" > "$CFG" && rm -f "$TMP"   # cat 覆盖写，保留原文件权限与 SELinux 上下文
}

backup_once() { # 每次开机首改前备份一次
  [ -f "$CFG" ] || return 0
  mkdir -p "$BAKDIR"
  mark="$BAKDIR/.boot_$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
  [ -f "$mark" ] && return 0
  cp "$CFG" "$BAKDIR/package_config.$(date +%Y%m%d_%H%M%S)" && touch "$mark"
  ls -t "$BAKDIR"/package_config.* 2>/dev/null | tail -n +11 | xargs rm -f 2>/dev/null  # 只留 10 份
}

pm_pkgs() {
  out=$(pm list packages "$1" --user 0 2>/dev/null)
  [ -z "$out" ] && out=$(pm list packages "$1" 2>/dev/null)
  printf '%s\n' "$out" | sed 's/^package://' | sort -u
}

get_uid() {
  u=$(pm list packages -U --user 0 "$1" 2>/dev/null | awk -v P="package:$1" '$1==P{sub(/^uid:/,"",$2); print $2; exit}')
  [ -z "$u" ] && u=$(pm list packages -U 2>/dev/null | awk -v P="package:$1" '$1==P{sub(/^uid:/,"",$2); print $2; exit}')
  case "$u" in
    ""|*[!0-9]*) echo 0 ;;
    *) echo "$u" ;;
  esac
}

case "$1" in
  status)
    ap_ver=$(cat /data/adb/ap/version 2>/dev/null | tr -d '\r\n')
    [ -z "$ap_ver" ] && ap_ver=unknown
    zyg=none
    enf=unknown
    if [ -d /data/adb/zygisksu ] || [ -f /data/adb/zygisksu/denylist_enforce ]; then
      zyg=zygisknext
      if [ -f /data/adb/zygisksu/denylist_enforce ]; then
        enf=$(cat /data/adb/zygisksu/denylist_enforce 2>/dev/null | tr -d ' \r\n')
      fi
    elif [ -d /data/adb/rezygisk ]; then
      zyg=rezygisk
      enf=rezygisk
    fi
    ex=0; al=0
    if [ -f "$CFG" ]; then
      eval "$(awk -F, 'NR>1{if($2==1)e++; if($3==1)a++} END{printf "ex=%d al=%d",e+0,a+0}' "$CFG" 2>/dev/null)"
    fi
    echo "apatch=$ap_ver"
    echo "zygisk=$zyg"
    echo "enforce=$enf"
    echo "excluded=$ex"
    echo "allowed=$al"
    ;;
  list)
    # 输出 包名|是否隐藏(0/1)|类型(u=第三方 s=系统)|是否已授Root(0/1)
    T="/data/local/tmp/.dg_$$"
    awk -F, 'NR>1 && ($2==1 || $3==1){print $1"|"$2"|"$3}' "$CFG" 2>/dev/null > "${T}_c"
    pm_pkgs -3 > "${T}_u"
    pm_pkgs -s > "${T}_s"
    awk -F'|' '
      FILENAME==ARGV[1] { if($2==1) e[$1]=1; if($3==1) a[$1]=1; next }
      FILENAME==ARGV[2] { print $0"|"(($0 in e)?1:0)"|u|"(($0 in a)?1:0); next }
      { print $0"|"(($0 in e)?1:0)"|s|"(($0 in a)?1:0) }
    ' "${T}_c" "${T}_u" "${T}_s"
    rm -f "${T}_c" "${T}_u" "${T}_s"
    ;;
  add)
    p="$2"; force="$3"
    valid_pkg "$p" || { echo "ERR badpkg"; exit 1; }
    lock_cfg
    ensure_cfg
    is_allow=$(awk -F, -v P="$p" 'NR>1 && $1==P && $3==1{print 1; exit}' "$CFG" 2>/dev/null)
    if [ "$is_allow" = "1" ] && [ "$force" != "force" ]; then
      echo "ERR root-granted"
      exit 2
    fi
    backup_once
    if awk -F, -v P="$p" 'NR>1 && $1==P{f=1;exit} END{exit !f}' "$CFG"; then
      if [ "$is_allow" = "1" ]; then
        rewrite "$p" 1 0
      else
        rewrite "$p" 1 ""
      fi
    else
      uid=$(get_uid "$p")
      printf '%s,1,0,%s,0,u:r:untrusted_app:s0\n' "$p" "$uid" >> "$CFG"
    fi
    echo OK
    ;;
  del)
    p="$2"
    valid_pkg "$p" || { echo "ERR badpkg"; exit 1; }
    lock_cfg
    ensure_cfg
    backup_once
    rewrite "$p" 0 ""
    echo OK
    ;;
  scan)
    # 本次开机以来崩溃过的 App 包名，合并 logcat crash 与 dropbox 持久化崩溃记录
    T="/data/local/tmp/.dg_crash_$$"
    logcat -b crash -d 2>/dev/null > "$T"
    now_s=$(date +%s 2>/dev/null)
    up_s=$(cut -d. -f1 /proc/uptime 2>/dev/null)
    boot_ms=0
    case "$now_s:$up_s" in
      *[!0-9:]*) boot_ms=0 ;;
      *:*) [ -n "$now_s" ] && [ -n "$up_s" ] && boot_ms=$(( (now_s - up_s) * 1000 )) ;;
    esac
    if [ -d /data/system/dropbox ] && [ "$boot_ms" -gt 0 ]; then
      ls -t /data/system/dropbox/data_app_native_crash@* /data/system/dropbox/data_app_crash@* 2>/dev/null | head -n 40 | while read -r f; do
        ts=${f##*@}; ts=${ts%%.*}
        case "$ts" in ""|*[!0-9]*) continue ;; esac
        [ "$ts" -ge "$boot_ms" ] || continue
        printf '\n--- DROPBOX %s ---\n' "$f" >> "$T"
        case "$f" in
          *.gz)
            if [ -x "$BB" ]; then "$BB" zcat "$f" 2>/dev/null | head -n 80 >> "$T"
            else gzip -dc "$f" 2>/dev/null | head -n 80 >> "$T"; fi
            ;;
          *) head -n 80 "$f" 2>/dev/null >> "$T" ;;
        esac
      done
    fi
    grep -oE ">>> [A-Za-z0-9._]+(:[A-Za-z0-9._-]+)? <<<|Process: [A-Za-z0-9._]+(:[A-Za-z0-9._-]+)?" "$T" \
      | sed -E 's/>>> //; s/ <<<//; s/Process: //; s/:.*//' | grep '\.' | sort -u | while read -r p; do
        valid_pkg "$p" || continue
        pm path --user 0 "$p" >/dev/null 2>&1 || pm path "$p" >/dev/null 2>&1 || continue
        t=$(awk -v P="$p" '
          index($0, ">>> " P " <<<") || index($0, ">>> " P ":") || $0 == ("Process: " P) || index($0, "Process: " P ":") || index($0, "Process: " P " ") || index($0, "Process: " P ",") { win=50; next }
          index($0, "--- DROPBOX ") || index($0, "*** *** ***") || index($0, ">>> ") || index($0, "Process: ") { win=0 }
          win>0 {
            if (index($0, "libpairipcore")) pairip=1
            if (index($0, "SEGV_ACCERR") || index($0, "trying to execute non-executable memory")) rasp=1
            if (index($0, "TerminateException")) root=1
            win--
          }
          END {
            if (pairip) print "pairip"
            else if (rasp) print "rasp"
            else if (root) print "rootcheck"
            else print "other"
          }
        ' "$T")
        echo "$p|$t"
      done
    rm -f "$T"
    ;;
  *) echo "usage: list|add PKG [force]|del PKG|scan|status" ;;
esac
