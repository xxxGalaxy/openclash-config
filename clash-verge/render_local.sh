#!/bin/sh
# 在本机运行：把 dns_secure_cloudflare.js 里的 {{AIRPORT_DOH_1}} / {{AIRPORT_DOH_2}}
# 换成 secrets.local 里的真实值，生成 dns_secure_cloudflare.local.js（已在 .gitignore 里，不会提交）。
# 用法: sh clash-verge/render_local.sh [secrets 文件]
# 生成后复制到剪贴板（macOS）: pbcopy < clash-verge/dns_secure_cloudflare.local.js

DIR=$(cd "$(dirname "$0")" && pwd)
SECRETS=${1:-$DIR/../secrets.local}
IN=$DIR/dns_secure_cloudflare.js
OUT=$DIR/dns_secure_cloudflare.local.js

[ -f "$SECRETS" ] || { echo "找不到 $SECRETS"; exit 1; }

# 只按 KEY=value 逐行读取，不 source（订阅链接里有 & 等字符）
get() { sed -n "s/^$1=//p" "$SECRETS" | head -n 1; }

AIRPORT_DOH_1=$(get AIRPORT_DOH_1)
AIRPORT_DOH_2=$(get AIRPORT_DOH_2)
[ -n "$AIRPORT_DOH_1" ] && [ -n "$AIRPORT_DOH_2" ] || { echo "secrets.local 里缺少 AIRPORT_DOH_1 或 AIRPORT_DOH_2"; exit 1; }
export AIRPORT_DOH_1 AIRPORT_DOH_2

umask 077
awk '
  function rep(s, k, v,   out, i) {
    out = ""
    while ((i = index(s, k)) > 0) {
      out = out substr(s, 1, i - 1) v
      s = substr(s, i + length(k))
    }
    return out s
  }
  {
    line = rep($0, "{{AIRPORT_DOH_1}}", ENVIRON["AIRPORT_DOH_1"])
    print rep(line, "{{AIRPORT_DOH_2}}", ENVIRON["AIRPORT_DOH_2"])
  }' "$IN" > "$OUT" || exit 1

# 判断条件里本来就写着 "{{"，所以只检查占位符名字
if grep -q '{{AIRPORT_DOH_' "$OUT"; then
  echo "仍有未填的占位符"; rm -f "$OUT"; exit 1
fi
echo "已生成 $OUT"
