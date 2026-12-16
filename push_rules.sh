#!/bin/sh
# 改完 rules/ 下的规则文件后，在本机运行：
#   sh push_rules.sh "加了某某域名"
# 依次：检查格式 → 提交并推送到 GitHub → 等 GitHub 缓存更新 → 让路由器立即重新下载 → 核对路由器上的文件。
# 不改路由器配置，不重启 OpenClash。路由器本来也会每小时自动更新一次，这个脚本只是让它马上生效。

set -e
cd "$(dirname "$0")"

MSG=${1:-"Update rules"}
ROUTER=${ROUTER:-home-router}          # ~/.ssh/config 里路由器的别名
PROVIDERS="ai-home"                    # 规则集名 = rules/<名字>.txt
RAW=https://raw.githubusercontent.com/xxxGalaxy/openclash-config/main/rules

# 1. 检查格式：每行只能是注释、空行、example.com 或 +.example.com
for p in $PROVIDERS; do
  bad=$(grep -nvE '^[[:space:]]*(#.*)?$|^(\+\.)?[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*$' "rules/$p.txt" || true)
  if [ -n "$bad" ]; then
    echo "rules/$p.txt 有格式不对的行（只能写 example.com 或 +.example.com）："
    echo "$bad"
    exit 1
  fi
done

# 2. 提交并推送
if [ -n "$(git status --porcelain rules/)" ]; then
  git add rules/
  git commit -q -m "$MSG"
  echo "已提交：$MSG"
fi
git push -q origin main
echo "已推送到 GitHub"

# 3. raw.githubusercontent.com 有几分钟缓存，等它返回新内容（最多约 6 分钟）
for p in $PROVIDERS; do
  want=$(shasum -a 256 < "rules/$p.txt" | cut -c1-64)
  i=0
  while :; do
    got=$(curl -s -m 20 "$RAW/$p.txt" | shasum -a 256 | cut -c1-64)
    [ "$got" = "$want" ] && break
    i=$((i + 1))
    [ $i -ge 24 ] && { echo "GitHub 6 分钟内还没更新 $p，稍后再运行一次"; exit 1; }
    [ $i = 1 ] && echo "等待 GitHub 缓存更新 $p ..."
    sleep 15
  done
done

# 4. 让路由器重新下载，并核对文件（路由器的网络路径可能命中别的缓存节点，不一致就重试）
for p in $PROVIDERS; do
  want=$(shasum -a 256 < "rules/$p.txt" | cut -c1-64)
  i=0
  while :; do
    out=$(ssh -o BatchMode=yes -o ConnectTimeout=15 "$ROUTER" "
      S=\$(uci -q get openclash.config.dashboard_password)
      code=\$(curl -s -m 30 -o /dev/null -w '%{http_code}' -X PUT -H \"Authorization: Bearer \$S\" http://127.0.0.1:9090/providers/rules/$p)
      n=\$(curl -s -m 8 -H \"Authorization: Bearer \$S\" http://127.0.0.1:9090/providers/rules | jsonfilter -e '@.providers[\"$p\"].ruleCount')
      h=\$(sha256sum /etc/openclash/rule_provider/$p.txt | cut -c1-64)
      echo \"\$code \$n \$h\"")
    set -- $out
    if [ "$3" = "$want" ]; then
      echo "路由器已更新 $p：$2 条规则"
      break
    fi
    i=$((i + 1))
    [ $i -ge 8 ] && { echo "路由器上的 $p 还是旧内容（HTTP $1），几分钟后再运行一次"; exit 1; }
    sleep 15
  done
done
