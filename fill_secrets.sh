#!/bin/sh
# 在路由器上运行：把模板里的双花括号占位符换成真实值，密钥不经过电脑。
#   订阅链接 ← uci openclash.@config_subscribe[].address（按订阅名）
#   dmit 参数 ← /etc/openclash/overwrite/01_residential_chain
#   防环路 IP、机场 DoH ← /root/oc_fill_secrets.env（DMIT_IP、ATT_EXIT_IP、AIRPORT_DOH_1/2），也可用同名环境变量
#     DMIT_IP 没给时，如果 01 模块里的 server 是 IPv4，就直接用它
# 用法: sh fill_secrets.sh <模板> <输出文件>（配置模板和 02 DNS 模块都用它生成）
# 只读取 uci 和 01 模块，不改任何 OpenClash 设置，也不重启。

IN="$1"
OUT="$2"
M=/etc/openclash/overwrite/01_residential_chain
ENVF=${OC_FILL_ENV:-/root/oc_fill_secrets.env}

[ -f "$IN" ] && [ -n "$OUT" ] || { echo "用法: $0 <模板> <输出文件>"; exit 1; }
[ -f "$M" ] || { echo "找不到 $M（dmit 参数来源）"; exit 1; }

sub_url() {
  i=0
  while uci -q get "openclash.@config_subscribe[$i]" >/dev/null; do
    if [ "$(uci -q get "openclash.@config_subscribe[$i].name")" = "$1" ]; then
      uci -q get "openclash.@config_subscribe[$i].address"
      return 0
    fi
    i=$((i + 1))
  done
  return 1
}

# 取 01 模块里第一处 "key: value"，去掉引号和行尾空白
field() {
  awk -v k="$1" '
    $1 == k":" {
      sub(/^[^:]*:[ \t]*/, "")
      sub(/[ \t\r]+$/, "")
      gsub(/^["\047]|["\047]$/, "")
      print
      exit
    }' "$M"
}

WEINI_URL=$(sub_url weini)
IKUUU_URL=$(sub_url ikuuu)
MESL_URL=$(sub_url mesl)
DMIT_SERVER=$(field server)
DMIT_UUID=$(field uuid)
DMIT_PBK=$(field public-key)
DMIT_SID=$(field short-id)

# 防环路 IP 和机场 DoH（不写进模板，公开仓库里只有占位符）
[ -f "$ENVF" ] && . "$ENVF"
if [ -z "$DMIT_IP" ] && echo "$DMIT_SERVER" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$'; then
  DMIT_IP=$DMIT_SERVER
fi
export WEINI_URL IKUUU_URL MESL_URL DMIT_SERVER DMIT_UUID DMIT_PBK DMIT_SID DMIT_IP ATT_EXIT_IP AIRPORT_DOH_1 AIRPORT_DOH_2

KEYS="WEINI_URL IKUUU_URL MESL_URL DMIT_SERVER DMIT_UUID DMIT_PBK DMIT_SID DMIT_IP ATT_EXIT_IP AIRPORT_DOH_1 AIRPORT_DOH_2"
for k in $KEYS; do
  eval "v=\$$k"
  [ -n "$v" ] || { echo "缺少 $k，未生成文件"; exit 1; }
done

umask 077
awk -v keys="$KEYS" '
  # 字面替换（不把 & 或 \ 当特殊字符），订阅链接里的 & 不会出问题
  function rep(s, k, v,   out, i) {
    out = ""
    while ((i = index(s, k)) > 0) {
      out = out substr(s, 1, i - 1) v
      s = substr(s, i + length(k))
    }
    return out s
  }
  BEGIN { n = split(keys, ks, " ") }
  {
    line = $0
    for (j = 1; j <= n; j++) line = rep(line, "{{" ks[j] "}}", ENVIRON[ks[j]])
    print line
  }' "$IN" > "$OUT" || exit 1

if grep -q '{{' "$OUT"; then
  echo "仍有未填的占位符："
  grep -n '{{' "$OUT" | sed -E 's/(:[^:]*:).*/\1 .../'
  rm -f "$OUT"
  exit 1
fi

echo "已生成 $OUT（权限 600）"
