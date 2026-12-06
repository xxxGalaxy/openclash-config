#!/bin/sh
# 部署前检查：每个订阅都必须能拉到节点，否则不许切换。
# 在路由器上运行：sh precheck_providers.sh  （只读，不显示订阅链接）
# 退出码 0 = 全部通过；1 = 有订阅不可用

# 名字:UA，要和 home.template.yaml 里的 proxy-providers 一致
LIST="weini:clash-verge/v2.4.5 ikuuu:clash-verge/v2.4.5 mesl:clash-verge/v2.4.5"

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

fail=0
T=$(mktemp)
for item in $LIST; do
  name=${item%%:*}
  ua=${item#*:}
  url=$(sub_url "$name") || { echo "✘ $name：uci 里没有这个订阅"; fail=1; continue; }
  code=$(curl -sL -m 60 -A "$ua" -o "$T" -w "%{http_code}" "$url")
  size=$(wc -c < "$T")
  # 用 YAML 解析器数 proxies（订阅写法各异，grep 数不准）
  nodes=$(ruby -ryaml -e 'c = YAML.load_file(ARGV[0]) rescue nil; p = (c.is_a?(Hash) && c["proxies"].is_a?(Array)) ? c["proxies"] : []; puts p.size' "$T" 2>/dev/null)
  [ -n "$nodes" ] || nodes=0
  if [ "$code" = 200 ] && [ "$nodes" -gt 0 ]; then
    echo "✔ $name：HTTP $code，${size} 字节，约 $nodes 个节点"
  else
    echo "✘ $name：HTTP $code，${size} 字节，$nodes 个节点"
    fail=1
  fi
done
rm -f "$T"
[ $fail = 0 ] && echo "全部通过" || echo "有订阅不可用：先修好或从模板里去掉，再部署"
exit $fail
