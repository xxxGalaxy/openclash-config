#!/bin/sh
# 切换到 home.yaml 时的自动回滚看门狗（在路由器上后台运行）
#  - 任何时刻 API 里出现 "now":"COMPATIBLE"（组内无节点 → 等同直连）：立即回滚
#  - 内核连续 90 秒不在运行：立即回滚（正常 restart 会短暂停掉内核，单次看不到不算）
#  - 900 秒时 /tmp/oc_home_rollback_cancel 不存在：回滚
# 回滚 = 恢复 /etc/config/openclash 与 overwrite 目录，再整体 restart（不单独 stop）
B="$1"
FLAG=/tmp/oc_home_rollback_cancel
[ -d "$B" ] && [ -f "$B/openclash" ] && [ -d "$B/overwrite" ] || { logger -t oc-home "bad backup dir $B"; exit 1; }

rollback() {
  logger -t oc-home "AUTO ROLLBACK ($1) from $B"
  cp -a "$B/openclash" /etc/config/openclash
  rm -rf /etc/openclash/overwrite && cp -a "$B/overwrite" /etc/openclash/overwrite
  /etc/init.d/openclash restart >/tmp/oc_home_rollback_restart.log 2>&1
  logger -t oc-home "rollback done"
  exit 0
}

compatible_seen() {
  S=$(uci -q get openclash.config.dashboard_password)
  curl -s -m 5 -H "Authorization: Bearer $S" http://127.0.0.1:9090/proxies 2>/dev/null \
    | grep -q '"now":"COMPATIBLE"'
}

logger -t oc-home "watchdog armed, backup $B"
t=0
miss=0
while [ $t -lt 900 ]; do
  sleep 10
  t=$((t + 10))
  [ -f "$FLAG" ] && { logger -t oc-home "cancelled at ${t}s, keeping new config"; exit 0; }
  if pidof clash_meta >/dev/null; then
    miss=0
    compatible_seen && rollback "COMPATIBLE group detected at ${t}s"
  else
    miss=$((miss + 1))
    [ $miss -ge 9 ] && rollback "core not running for 90s (at ${t}s)"
  fi
done
[ -f "$FLAG" ] && { logger -t oc-home "cancelled, keeping new config"; exit 0; }
rollback "no cancel flag after 900s"
