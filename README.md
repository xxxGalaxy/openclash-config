# openclash-config

自己写的 mihomo（Clash Meta）配置，用在 OpenWrt 路由器的 OpenClash 上，另附一份 Clash Verge Rev 用的 DNS 扩展脚本。

仓库里没有任何密钥：订阅链接、节点参数和服务器 IP 都是 `{{占位符}}`（Clash Verge 脚本里的机场 DoH 也是），在路由器上由 `fill_secrets.sh` 填入，Clash Verge 脚本在本机由 `render_local.sh` 填入。

## 文件

| 文件 | 说明 |
|---|---|
| `home.v2.template.yaml` | 当前使用的配置模板（v2：weini 为主力订阅，ikuuu 备用） |
| `home.template.yaml` | 旧版 v1 模板，留作参考 |
| `rules/ai-home.txt` | 走 AI家宽 的域名列表。路由器从 GitHub 读取，改了不用重新生成配置 |
| `push_rules.sh` | 改完 `rules/` 后运行：提交、推送，并让路由器立即重新读取 |
| `02_dns_secure_cloudflare_merge.txt` | OpenClash 覆写模块：DNS 安全配置（外国域名经代理走 Cloudflare DoH，国内域名走阿里 / 腾讯 DoH） |
| `clash-verge/dns_secure_cloudflare.js` | 上面 DNS 配置的 Clash Verge Rev 扩展脚本版 |
| `clash-verge/render_local.sh` | 在本机运行，从 `secrets.local` 填好机场 DoH，生成可直接粘贴的 `dns_secure_cloudflare.local.js` |
| `fill_secrets.sh` | 在路由器上运行，把模板和 02 模块里的占位符换成真实值 |
| `precheck_providers.sh` | 部署前检查：每个订阅都必须能拉到节点 |
| `oc_home_rollback.sh` | 切换配置时的自动回滚看门狗 |

## AI家宽 的直连 / 中转开关

面板里 `AI家宽` 有两个选项，出口都是家宽：

- `dmit-reality`（默认）：直接连自建节点。
- `dmit中转`：先经 `🛰️中转节点` 里选的机场节点再连过去。直连丢包严重时用；会消耗机场流量。

## 占位符

| 占位符 | 来源（路由器上） |
|---|---|
| `{{WEINI_URL}}` `{{IKUUU_URL}}` | `uci openclash.@config_subscribe[].address`（按订阅名） |
| `{{DMIT_SERVER}}` `{{DMIT_UUID}}` `{{DMIT_PBK}}` `{{DMIT_SID}}` | `/etc/openclash/overwrite/01_residential_chain` |
| `{{DMIT_IP}}` `{{ATT_EXIT_IP}}` | `/root/oc_fill_secrets.env`，或同名环境变量。`DMIT_IP` 没给时，如果 `DMIT_SERVER` 是 IPv4 就直接用它 |
| `{{AIRPORT_DOH_1}}` `{{AIRPORT_DOH_2}}` | 机场专用 DoH，只有 Clash Verge 脚本用（本机 `secrets.local`）。路由器的 02 模块直接用国内 DoH |

`/root/oc_fill_secrets.env` 的格式（权限设成 600）：

```sh
DMIT_IP=<自建节点的 IP>
ATT_EXIT_IP=<家宽出口 IP>
```

本机的 `secrets.local`（不提交）也写 `AIRPORT_DOH_1=…`、`AIRPORT_DOH_2=…` 两行，不加引号。

任何一个值缺失，脚本都会报错退出，不生成文件。

## 日常改规则（不用重新生成配置）

要让某个域名走 AI家宽，只改 `rules/ai-home.txt`，一行一条：

```text
+.example.com      # example.com 和所有子域名
login.example.com  # 只匹配这一个域名
```

然后运行：

```sh
sh push_rules.sh "加了 example.com"
```

脚本会检查格式、提交并推送、等 GitHub 缓存更新，然后让路由器立即重新下载（不重启 OpenClash）。不运行脚本只 `git push` 也行，路由器每小时会自动更新一次。

这个文件里的域名只能被送去 AI家宽（目标写在配置里），就算写错或者文件被改，也不会让流量变成直连。下载失败时路由器继续用上次缓存的版本。

改策略组、加新的规则集或者按端口 / IP 的规则，仍然要改模板、重新生成配置并重启。

## 在路由器上部署

```sh
sh precheck_providers.sh                                   # 订阅都能拉到节点才继续
sh fill_secrets.sh home.v2.template.yaml /etc/openclash/config/home_v3.yaml
sh fill_secrets.sh 02_dns_secure_cloudflare_merge.txt /etc/openclash/overwrite/<02 模块的文件名>   # 先 ls 确认实际文件名
```

然后在 OpenClash 里选这个配置文件。切换前先备份 `/etc/config/openclash` 和 overwrite 目录，并在后台运行 `oc_home_rollback.sh <备份目录>`。验证通过后 `touch /tmp/oc_home_rollback_cancel` 取消回滚。

重启 OpenClash 时请让它脱离当前 SSH 会话运行，不要单独执行 stop：

```sh
setsid sh -c "/etc/init.d/openclash restart >/tmp/oc_bg_restart.log 2>&1" </dev/null &
```

## 在 Clash Verge Rev 上使用 DNS 脚本

1. 在本机运行 `sh clash-verge/render_local.sh`，再 `pbcopy < clash-verge/dns_secure_cloudflare.local.js`。
   订阅右键 → 扩展脚本 → 整段粘贴 → 保存。直接粘贴没填的原文件也能用，只是节点域名改用国内 DoH 解析。
2. 这个订阅的「DNS 覆写」要保持关闭，否则 Clash Verge 会在脚本之后整段替换 `dns`。
3. Mac 上装了 Tailscale 时，关闭「Use Tailscale DNS」（`tailscale set --accept-dns=false`），否则 DNS 查询会绕过 Clash，造成泄露。

## 设计要点

- **防泄露优先于速度。** 只靠订阅的策略组都设了 `empty-fallback: REJECT`：订阅为空时拒绝连接，不会退化成 `COMPATIBLE`（等于直连）。
- 不把 `REJECT` 写成组成员：写成成员会排在节点前面，节点被误判全部失效时会选中 `REJECT`；用 `empty-fallback` 时会退回第一个节点。
- 直连只来自 `private` / `cn` 规则；没有 fallback DNS；外国域名的 DNS 查询经 `DNS-Out` 组走代理。
- 自建节点和家宽出口的 IP 必须直连（防环路），所以单独列了两条 `IP-CIDR` 规则。
