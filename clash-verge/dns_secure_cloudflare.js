// Clash Verge Rev 扩展脚本：DNS 安全配置
// 移植自路由器上的 OpenClash 模块 02_dns_secure_cloudflare_merge.txt（2026-12-06）
//
// 用法：先在本机运行 sh clash-verge/render_local.sh，把生成的 dns_secure_cloudflare.local.js 复制下来，
//   再在订阅（例如 MESL）右键 → 扩展脚本 → 整段粘贴 → 保存。
//   - 这个订阅的「DNS 覆写」必须保持关闭：开启后 Clash Verge 会在脚本之后用 dns_config.yaml 整段替换 dns，本脚本就白写了。
//   - 依赖全局扩展脚本里的「AI家宽」组。没有这个组时，原本走家宽的 DNS 改走 DNS-Out，不会出错。
//   - Mac 上装了 Tailscale 时，要关闭它的「Use Tailscale DNS」（tailscale set --accept-dns=false）。
//     否则 macOS 默认用 100.100.100.100 解析所有域名；这个地址被排除在 TUN 之外，
//     tailscaled 会把查询直接转给本地 DNS（例如 114.114.114.114），绕过 Clash，造成 DNS 泄露（2026-12-06 实测）。
//
// 和 OpenClash 版的对应关系：
//   key!（整段替换）         → 直接赋值
//   +key（前置追加）         → 新列表在前，原列表在后，去重
//   合并模式的 nameserver-policy → 本脚本的条目在前，订阅原有的其余条目保留
//   fallback-:（删除）       → delete
//   +proxy-groups（追加组）  → 末尾追加 DNS-Out
// Clash Verge 的 Merge 只能整段覆盖列表，做不到前置追加和删除，所以用脚本。

// ---- 机场专用 DNS（解析节点域名）----
// 仓库里是占位符。用 render_local.sh 从 secrets.local 填好再粘贴，或者手动把下面两行换成机场的 DoH 地址。
// 没填时退回国内 DoH（阿里 / 腾讯），节点照样能用，只是没有用上机场 DNS。
const AIRPORT_DOH = ["{{AIRPORT_DOH_1}}", "{{AIRPORT_DOH_2}}"];

function main(config, profileName) {
  const groups = config["proxy-groups"] || [];
  const groupNames = new Set(groups.map((g) => g.name));

  // ---- DNS-Out 组：外国域名的 DNS 查询从这里出去 ----
  // 默认走家宽（对应路由器上的 dmit-reality），可以在面板里切到机场主组。
  const HOME = "AI家宽";
  // 各订阅的主选择组名，按顺序取第一个存在的
  const MAIN_CANDIDATES = ["MESL", "🔰国外流量", "🔰 选择节点"];

  const dnsOutMembers = [];
  if (groupNames.has(HOME)) dnsOutMembers.push(HOME);
  const mainGroup = MAIN_CANDIDATES.find((n) => groupNames.has(n));
  if (mainGroup) dnsOutMembers.push(mainGroup);
  // 两个都找不到时宁可查不到，也不让 DNS 直连出去
  if (dnsOutMembers.length === 0) dnsOutMembers.push("REJECT");

  config["proxy-groups"] = [
    ...groups.filter((g) => g.name !== "DNS-Out"),
    { name: "DNS-Out", type: "select", proxies: dnsOutMembers },
  ];

  // 原本指定走家宽的 DNS；没有 AI家宽 组时改走 DNS-Out
  const HOME_DNS = groupNames.has(HOME) ? HOME : "DNS-Out";

  const CF_OUT = ["https://1.1.1.1/dns-query#DNS-Out", "https://1.0.0.1/dns-query#DNS-Out"];
  const CF_HOME = [`https://1.1.1.1/dns-query#${HOME_DNS}`, `https://1.0.0.1/dns-query#${HOME_DNS}`];
  const CF_HOME_ONE = [`https://1.1.1.1/dns-query#${HOME_DNS}`];
  const CN_DOH = ["https://dns.alidns.com/dns-query", "https://doh.pub/dns-query"];

  const old = config.dns || {};

  // ---- nameserver-policy ----
  // mihomo 原生支持 '+.' 写法，不用像 OpenClash 合并模式那样拆成两条。
  const myPolicy = {
    "+.3gppnetwork.org": CF_HOME_ONE,
    "+.chatgpt.com": CF_HOME,
    "+.openai.com": CF_HOME,
    "+.oaistatic.com": CF_HOME,
    "+.oaiusercontent.com": CF_HOME,
    "+.claude.ai": CF_HOME,
    "+.claude.com": CF_HOME,
    "+.anthropic.com": CF_HOME,
    "+.capitalone.com": CF_HOME_ONE,
    "+.online-metrix.net": CF_HOME_ONE,
    "+.demdex.net": CF_HOME_ONE,
    "+.omtrdc.net": CF_HOME_ONE,
    // Tailscale MagicDNS 名字交给本机 tailscaled（100.100.100.100 不经过 TUN）。
    // 配合 Tailscale 关闭「Use Tailscale DNS」使用，见文件开头的说明。
    "+.ts.net": ["100.100.100.100"],
  };
  // geosite 条目放最后，让上面具体的域名先匹配
  const geoPolicy = {
    "geosite:cn": CN_DOH,
    "geosite:geolocation-!cn": CF_OUT,
  };
  const policy = { ...myPolicy };
  for (const [k, v] of Object.entries(old["nameserver-policy"] || {})) {
    if (!(k in myPolicy) && !(k in geoPolicy)) policy[k] = v;
  }
  Object.assign(policy, geoPolicy);

  // ---- fake-ip-filter：新条目在前，订阅原有的保留 ----
  const myFilter = [
    "+.3gppnetwork.org",
    "*.lan",
    "*.localdomain",
    "*.local",
    "+.msftconnecttest.com",
    "+.msftncsi.com",
    "time.*.com",
    "ntp.*.com",
    "+.pool.ntp.org",
    // 游戏机联机、STUN/WebRTC 打洞（取自机场 Loon 配置的 real-ip）
    "+.srv.nintendo.net",
    "+.stun.playstation.net",
    "xbox.*.microsoft.com",
    "xbox.*.*.microsoft.com",
    "+.xboxlive.com",
    "+.turn.twilio.com",
    "+.stun.twilio.com",
    "stun.syncthing.net",
    "+.stun.*.*",
    "+.stun.*.*.*",
    "+.stun.*.*.*.*",
    "+.stun.*.*.*.*.*",
    // Tailscale 地址是 100.x 真实 IP，不能给假 IP
    "+.ts.net",
  ];
  const fakeIpFilter = [...new Set([...myFilter, ...(old["fake-ip-filter"] || [])])];

  const dns = {
    ...old, // 保留 listen、fake-ip-filter-mode 等 Clash Verge 自己的设置
    enable: true,
    ipv6: false,
    "enhanced-mode": "fake-ip",
    "fake-ip-range": "198.18.0.1/16",
    "prefer-h3": false,
    "respect-rules": false,
    "use-hosts": true,
    "use-system-hosts": true,

    // 只用来解析下面 DoH 地址里的域名
    "default-nameserver": ["223.5.5.5", "119.29.29.29"],

    // 节点域名 = Mesl 专用 DNS，永远直连，不会出现"解析节点要先连节点"的死循环。
    // 不要混入其他 DNS：mihomo 并发查询取最快，混进去等于机场 DNS 白设。
    "proxy-server-nameserver": AIRPORT_DOH.some((u) => u.includes("{{")) ? CN_DOH : AIRPORT_DOH,

    "direct-nameserver": CN_DOH,
    "direct-nameserver-follow-policy": false,

    nameserver: CF_OUT,
    "nameserver-policy": policy,
    "fake-ip-filter": fakeIpFilter,
  };
  // 对应 OpenClash 的 fallback-:。原来的 fallback 没有指定出口，会从本机直连查询。
  delete dns.fallback;
  delete dns["fallback-filter"];
  config.dns = dns;

  config.profile = { ...(config.profile || {}), "store-selected": true, "store-fake-ip": true };

  return config;
}
