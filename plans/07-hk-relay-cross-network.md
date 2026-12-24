# 07 · 香港中转异网体验深度规划

> **核心目标**：把本机已就绪的香港 ECS FRP v0.72.1 中转链路彻底打通到 iPhone 真机，做到 **“在家 0 流量局域网秒连，出门 5G 自动走香港中转无感续播，Wi-Fi ↔ 5G 切换零黑屏、零手动重连”**。
>
> **本机现况（已核验）**：
> - `C:\ProgramData\SLCompanion\frp/` 已备齐 `frpc.exe`（本地 Go 编译规避 Defender 误杀）、`frpc.toml`（已修复 v0.72.1 `dialServerKeepalive`/`tcpMuxKeepaliveInterval` 字段）、`frps.toml`、`setup_hk_ecs_frps.sh`（TCP BBR + `frps v0.72.1` + systemd + `allowPorts = [47831]` + `transport.tls.force = true`）、`register_frpc_task.ps1`；
> - `App/Remote.swift` 已支持 `TrustedHostRecord.lanEp` / `wanEp` 双地址设置与 `1.2s` LAN 优先超时回退。
>
> *(安全规范：本规划与所有仓库文件严禁写入明文 `auth.token`、私钥或真实凭证，部署时统一引用本机 `C:\ProgramData\SLCompanion\frp/` 现有配置。)*

---

## 一、上线前的两大真实阻塞点（必须优先解决）

### 阻塞 1 · iOS ATS 策略与 `tools/check_ipa.py` 断言冲突

检查 `project.yml`（L23–L28）与 `tools/check_ipa.py`（L26–L31）：
- 当前 `NSAppTransportSecurity` 仅配置了 `100.64.0.0/10`（Tailscale 段）的例外，且 `tools/check_ipa.py` **硬断言 ATS 必须精确等于该字典**。
- 当 iPhone 通过 `wss://<HK_ECS_IP_OR_DOMAIN>:47831/ws` 连接自签名叶证书（由 `PinningDelegate` 做 SHA-256 强校验）时：
  - 若走公网 IPv4 且未在 ATS 允许相应域名/策略，iOS ATS 的 TLS 严格校验证书链与域名规则会直接拦截或使特定 iOS 版本握手失败；
  - 同时 `App/Remote.swift` 已放行公网 IPv4 与自定义域名（`isValidRemoteEndpoint` L1447–L1468），两端策略尚未闭环。

**推荐最小权限解决方案（二选一，首选方案 A）**：
- **方案 A（推荐 · 域名 + 最小域 ATS / 合法证书双保险）**：
  1. 为香港 ECS 绑定一个专用二级域名（例如 `relay.<你的域名>`）；
  2. 在 `project.yml` 的 `NSExceptionDomains` 中仅增加该专用域名（开启最小必需项 `NSIncludesSubdomains: false`、`NSExceptionAllowsInsecureHTTPLoads: true` 以配合应用层自签叶证书 SHA-256 Pinning；或者给该域申请免费 Let's Encrypt 证书并由 `sl_companion` 复用/Pinning，则完全不需要放宽 ATS）；
  3. 同步更新 `tools/check_ipa.py`：精确校验只允许 `100.64.0.0/10` + 指定的单个中转域名/IP（绝不使用全局 `NSAllowsArbitraryLoads: true`），保持零裸奔安全基线。
- **方案 B（短期仅用固定公网 IPv4 时）**：
  - 在 `project.yml` 仅对单条 `<HK_ECS_IP>` 配置 `NSExceptionDomains`（与 `100.64.0.0/10` 并列），同步在 `tools/check_ipa.py` 精确断言允许列表，并保留 `PinningDelegate` 32 字节 SHA-256 常量时间比对（任何中间人或伪造证书 100% 拒绝）。

### 阻塞 2 · 端到端链路投产核验（ECS + 本机）

本机文件已就绪，上线前需按标准 Runbook 逐项确认：
1. **香港 ECS 侧**：云控制台安全组仅放行 `7000/tcp`（建议按需限制源 IP 或保留强 64-hex token + 强制 TLS）与 `47831/tcp`；以 root 执行 `setup_hk_ecs_frps.sh`，验证 `sysctl net.ipv4.tcp_congestion_control == bbr`、`systemctl is-active frps`、`ss -lnt` 监听 `7000`。
2. **Windows 本机侧**：以管理员运行 `register_frpc_task.ps1 -RegisterTask -StartNow`，确认计划任务 `SLFrpClient` 启动、`frpc` 日志显示 `start proxy success`（映射 `127.0.0.1:47831 -> ECS:47831`）、`sl_companion.py` 保持 `--bind-mode dual` 同时监听局域网/Tailscale 与 `127.0.0.1:47831`。
3. **跨网首通验证**：iPhone 关 Wi-Fi 仅开 5G，在 SL 双地址设置填入 `<HK_ECS_ADDR>`，验证 TLSv1.3 + 叶证书指纹校验通过 + 首帧到达。

---

## 二、异网建连与切网体验升级设计

### 2.1 从“1.2s 串行超时”升级为“Happy Eyeballs 阶梯并发竞速”

**现状痛点**：出门用 5G 时，每次重连都要先傻等 `lanEp` 1200ms 超时，再加上香港 ECS TCP/TLS/挑战签名耗时，总建连动辄 2.0–2.5 秒；且 `statusCardView` 文案仍写着过时的“6 秒建连预算”。

**竞速策略**：
1. **网络预判（`NWPathMonitor`）**：
   - 若当前仅蜂窝网络（`path.usesInterfaceType(.cellular)` 且无 `.wifi`）：**直接跳过 RFC1918 局域网 `lanEp`**，0ms 延迟直接拨 `wanEp`（香港 ECS），节省 1.2s 无效等待！
   - 若当前在 Wi-Fi 下：
     - `t = 0ms`：立即拨 `lanEp`（以及上次成功线路优先）；
     - `t = 350ms`：若 `lanEp` 尚未完成 WebSocket 握手响应，并发起第二路探测拨 `wanEp`（香港 ECS）；
     - **先通者胜出**：谁先收到合法 `challenge` / `welcome` 响应，立即保留该连接并取消另一路 `URLSessionWebSocketTask`；
     - 在家中 Wi-Fi 正常时 `< 80ms` 完成局域网连接，完全不触发 ECS；在公司/咖啡厅 Wi-Fi（异网 Wi-Fi）时仅多花 350ms 即无缝转入香港中转！
2. **文案与进度对齐**：更新 `statusCardView` 实时显示正在尝试的线路名称（如 `正在探测局域网…` → `已切香港中转，安全握手中…`）与准确耗时。

### 2.2 Wi-Fi ↔ 5G 切网无感热迁（Zero Black-Flash Roaming）

结合 Build 37 已有的 `cachedBackgroundFrame` 与静默重连机制：
1. 在 `RemoteClient` 挂载 `NWPathMonitor`（低开销主线程防抖 `400ms`）；
2. 当处于 `.viewOnly` / `.hostStatus` 状态时检测到网络接口变化（如从家庭 Wi-Fi 走出门切到 5G，或回家手机自动连上 Wi-Fi）：
   - 立刻冻结当前 `frameImage` 至 `cachedBackgroundFrame`，保持画布可见不黑屏；
   - 顶栏胶囊左侧状态位切为温和转圈 `切网中`（不弹全屏失败页打断阅读）；
   - 触发一次竞速拨号（出门直接切 `HK`，回家自动从 `HK` 切回 `LAN` 省 ECS 流量！）；
   - 新链路握手并锁定原 `resumeTargetSlot` 收到首帧后，无缝替换旧画布，顶部灵动液滴轻提示 `已切至 香港中转` 或 `已回切 局域网直连（0 流量）`。

### 2.3 双层加密开销与异网传输调优

当前外网路径为：`iPhone --(WSS TLS 1.3)--> HK ECS frps --(FRP TLS mux)--> Home frpc --(TCP localhost)--> sl_companion`。

需要针对异网抖动做 4 项精细优化：
1. **消除多余重复心跳与 NAT 静音断流**：
   - FRP 侧保持 `dialServerKeepalive = 30`、`tcpMuxKeepaliveInterval = 20`，确保家用宽带光猫 NAT 映射表永不老化；
   - 客户端在 5G 弱网下将心跳周期与帧 ACK 合并（已有帧回包时重置 `lastInboundAt`，仅空闲 2.5s 无帧才发独立 `ping`，减少小包开销）。
2. **双层 TLS 评估与压测验证**：
   - 外层 `frpc ↔ frps` 的 `transport.tls.force = true` 保护代理通道元信息与防 ISP 特征识别，内层 `iPhone ↔ sl_companion` 的 WSS TLS 1.3 + 叶证书 Pinning 保证端到端零信任（即便香港 ECS 节点也无法解密画面与剪贴板原文！）。
   - **安全原则**：绝不为了省 1–2% CPU 去掉内层 WSS 加密；重点优化的是 **帧体积（Stage 2 H.264 相比 JPEG 降带宽 70–85%）** 与 **TCP BBR + 关闭 Nagle（`TCP_NODELAY`）**，从根源消除 TCP 队头阻塞。
3. **线路可视化与自助诊断页**：
   - 工作台顶栏固定显示超精简线路徽标：`LAN`（青蓝）/ `HK`（浅金）/ `TS`（柔紫）+ `RTT`；
   - 双地址设置页升级为 **「线路与中转诊断」面板**：支持一键测速（分别测试 LAN 与 HK ECS 的 TCP 连通性与 TLS 指纹匹配状态），给出明确人类可读定位（如“ECS 47831 端口未通 — 请检查安全组或 frpc 状态” / “指纹不匹配 — 请核对电脑证书”）。

---

## 三、异网体验验收指标（量化标准）

| 场景 | 目标指标 | 验证方式 |
| --- | --- | --- |
| 在家 Wi-Fi 冷启动连接 | `< 400 ms` 出首帧，线路显示 `LAN`，ECS 流量 `0 B` | 真机 + HK ECS 抓包/流量计数 |
| 外出 5G 冷启动连接 | `< 900 ms` 出首帧（跳过 LAN 等待），线路显示 `HK` | 真机关闭 Wi-Fi 实测 10 次取 P90 |
| 异网 Wi-Fi（咖啡厅/公司） | `< 1.1 s` 出首帧（350ms 后并发 HK），自动选通 `HK` | 真机连手机热点/异网 Wi-Fi 实测 |
| Wi-Fi → 5G 走出家门切换 | 零黑屏、零弹窗打断，`< 1.8 s` 恢复实时帧，原 Agent 槽位保持 | 真机开关 Wi-Fi 模拟切换 |
| 5G → 家中 Wi-Fi 回家切换 | 自动回切 `LAN`（0 ECS 流量），顶部液滴提示 | 真机重连家中 Wi-Fi 实测 |
| 锁屏/切后台 60s 再回前台 | 缓存帧立现，静默重连 `< 1.2 s` 恢复并锁定原槽位 | 真机录屏计时 |

---

## 四、对应派活工单

- `WO-15`（Batch 0 最高优先）：香港中转 ATS 最小权限策略升级（`project.yml` + `tools/check_ipa.py`）与 ECS/Windows FRP 投产核验脚本（脱敏模板，不含真实 token）。
- `WO-16`（Batch 1B）：实现 `NWPathMonitor` 蜂窝跳过 LAN + 350ms Happy Eyeballs 并发竞速拨号 + Wi-Fi/5G 无感热切 + 顶栏线路徽标与双地址一键测速诊断页。
