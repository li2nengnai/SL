# 04 · 灵动岛与通知常驻深度规划

> **核心目标**：让用户在切回微信、锁屏或熄屏后，依然能在灵动岛/锁屏/通知中心 **一眼看清“谁在线、谁刚完工、走哪条线路”**，并做到点一下直达对应 Agent 窗口，且明确区分 **个人自签 IPA 可用能力** 与 **付费证书进阶能力**。
>
> **基线源码**：`Shared/SLActivityAttributes.swift`、`App/LiveActivityManager.swift`、`SLWidget/SLWidgetBundle.swift`、`App/Remote.swift`、`project.yml`。

---

## 一、Build 37 现状诊断（代码实证）

1. **App Group Entitlement 缺失**：
   - `Shared/SLActivityAttributes.swift` 写入 `UserDefaults(suiteName: "group.com.li2nengnai.sl")`，但 `project.yml` 中 `SL` 与 `SLWidgetExtension` **均未配置 entitlements 文件**。真机安装时，App 与 Widget 无法真正共享 `SLWidgetSnapshot` 数据，桌面小组件会一直停留在默认占位文案。
   - **签名边界事实**：免费个人 Apple ID（7 天自签）不支持自定义 App Groups 与 Push Notifications（APNs）；付费开发者账号或支持对应 Entitlement 的企业/超级签才开启完整 App Groups 与远程推送。因此方案必须具备 **“无 App Group / 无 APNs 也能可靠工作”的降级基线**。
2. **灵动岛状态覆盖 Bug（代码实证）**：
   - `App/Remote.swift` L1162–L1166：`applyDecodedFrame` 每 10 帧调用一次 `LiveActivityManager.shared.update(..., connectionState: "只读查看中", ...)`，不仅**把 `controlEnabled == true` 的“可控操作”强制覆盖成“只读查看中”**，还会把 `agent_idle_done` 刚写入的“某某已完工”瞬间冲掉，同时在 30–60fps 串流时每 0.2 秒就猛刷一次 ActivityKit，触发系统节流！
3. **退后台超过 29 秒即成“信息黑洞”**：
   - 当前 `backgroundExpiryTask` 在退后台 29 秒后挂起 WebSocket，且未设置 `ActivityContent.staleDate`，灵动岛会一直停在旧 RTT（如 `42ms`），用户误以为仍在实时连接；电脑端 Agent 完工后手机也收不到任何提醒。

---

## 二、灵动岛（Live Activity）状态机与视觉重构

### 2.1 扩展 `SLRemoteActivityPhase` 状态枚举

在 `Shared/SLActivityAttributes.swift` 中扩充状态（保留旧 rawValue 兼容）：

| Phase | 紧凑态右侧文字 | 图标 | 强调色 | 适用场景 |
| --- | --- | --- | --- | --- |
| `.connecting` | `连接` | `desktopcomputer` | 暖金 `#C4A46C` | 初次拨号/握手 |
| `.reconnecting` | `重连` | `arrow.triangle.2.circlepath` | 暖金 `#C4A46C` | 后台恢复/切网静默重连 |
| `.waiting` | `待批` | `clock.fill` | 暖金 `#C4A46C` | 首次配对等待电脑批准 |
| `.locked` | `已锁` | `lock.fill` | 暖金 `#C4A46C` | 电脑锁屏（零抓帧） |
| `.awaitingLogin` | `待登` | `person.crop.circle.badge.clock` | 暖金 `#C4A46C` | 等待 Windows 登录 |
| `.viewing` | `只看` | `eye.fill` | 雾蓝 `#7E9BB5` | 实时只读查看 |
| `.controlling` | `可控` | `cursorarrow.click.2` | 雾蓝 `#7E9BB5` | 受控模式开启 |
| `.agentDone` | `完工` | `checkmark.circle.fill` | 翡翠绿 `#34C759` | 某 Agent 输出停止并待检 |
| `.suspended` | `待机` | `moon.zzz.fill` | 次级灰 `#8E9BA8` | 退后台 29s 后已省电挂起，轻点秒连 |

### 2.2 `ContentState` 新增字段与节流机制

1. `ContentState` 增补：`routeTag: String`（`"LAN"` / `"HK"` / `"TS"` / `""`）、`doneSlotId: String?`、`doneAgentName: String?`、`updatedAt: TimeInterval`。
2. **彻底修复刷新风暴与覆盖 Bug**：
   - 在 `LiveActivityManager` 内置 **状态指纹去重 + 最小刷新间隔（`>= 3.0s`，仅对 RTT 变动限频；阶段/槽位/完工/控权变更立即放行）**；
   - 删除 `applyDecodedFrame` 中的硬编码 `"只读查看中"`，统一从 `RemoteClient.currentActivitySnapshot()` 计算当前 `phase`、`agentName`、`routeTag`、`onlineCount`。
3. **精准 `staleDate` 防误导**：
   - 活跃连接时设置 `staleDate = Date().addingTimeInterval(35)`；
   - 进入 `suspendSocketForBackground()` 时主动推送一次 `.suspended` 状态（文案：`已挂起 · 轻点秒连`、`statusDetail: "省电待机"`），用户锁屏一看就明白当前不耗电、点开即可恢复。

### 2.3 灵动岛布局升级（展开态 / 紧凑态 / 极简态 / 锁屏态）

- **紧凑态（Compact）**：左 `cloud.fill`（或完工态绿色对勾），右 `LAN·28ms` / `完工` / `可控`（2–4 字符极简信息）。
- **展开态（Expanded）**：
  - 顶部左：当前 Agent 名 + 在线数量徽标（如 `反重力 · 4 在线`）；
  - 顶部右：线路与延迟胶囊（`LAN 18ms` / `HK 62ms`）；
  - 底部快捷直达栏：3 个横向直达 `Link` 按钮（① 直达当前/完工槽位、② 一键拉取剪贴板 `sl://remote?slot=...&pull_clip=1`、③ 快速切到下一个在线 Agent）。
- **锁屏 Banner**：使用清透底 `.activityBackgroundTint(.clear)`，展示主机名、当前/刚完工 Agent、线路标签、最近状态时间。

---

## 三、双轨常驻通知方案（兼顾自签与付费签）

因为 SL 当前分发形态是 **未签名 IPA（用户自签安装）**，规划必须分清「轨道 A：零 APNs 立即可用」与「轨道 B：付费开发者证书可无缝开启」：

### 轨道 A · 个人自签立即可用（一期必做）

1. **本地通知（`UNUserNotificationCenter`）**：
   - 在 `RemoteView` 首次进入连接或设置页按需申请通知权限（绝不在首屏冷启动弹窗打扰学习用户）；
   - **触发时机**：
     - 场景 1（29s 后台保活期内）：收到电脑端 `agent_idle_done` → 立即弹本地通知「`<Agent名>` 已完工，轻点直达窗口」，点击携带 `userInfo["slot"]` 走统一 Deep Link 进工作台；
     - 场景 2（意外断连）：非主动断开且 App 处于后台时 → 弹静默/轻量通知「与 `<主机名>` 连接中断，轻点重连」；
     - 场景 3（锁屏变化）：电脑从 `locked` 解锁恢复 `view_only` 时提醒。
   - **去重与防骚扰**：同一槽位 30 秒内不重复提醒；提供「仅完工提醒 / 全部状态提醒 / 关闭」三档设置。
2. **后台超 29s 后的常驻提醒桥（可选，零 Apple 证书依赖）**：
   - 当 iOS 挂起 SL 后台 socket 后，Windows 伴随端仍实时运行 `IdleDoneDetector`；
   - 在电脑端增加 **可选轻量 Webhook 通知器**（默认关闭，用户可填自建 Bark / ntfy / 飞书/企微机器人 URL，或走香港 ECS 轻量转发），当检测某 Agent 完工且当前无活跃手机连接（或手机已声明 `background_suspended`）时，由电脑端直接推送一条携带 `sl://remote?slot=<slot>` 跳转链接的通知到手机系统通知栏！
   - 效果：**哪怕 SL 在后台被 iOS 彻底杀掉，手机依然能在 1 秒内收到「反重力已完工」系统推送，点一下直接冷启动 SL 切到反重力窗口！**

### 轨道 B · 付费开发者证书进阶能力（预留架构，按条件编译开启）

1. **App Groups 实配**：在 `project.yml` 提供构建参数/条件 entitlements（`SL.entitlements` & `SLWidget.entitlements`，声明 `group.com.li2nengnai.sl`），让 `SLAgentQuickWidget` 实时读取主 App 写入的最新在线槽位与延迟。注意：未签发对应 Profile 时保持开关可控，不影响现有 `tools/build.sh` 与免费自签流程。
2. **APNs Live Activity 远程更新（`pushType: .token`）**：当拥有付费 Apple Developer 证书并配置 `.p8` 推送密钥后，由香港 ECS 中转服务接收 `pushToStartToken` / `activityPushToken`，在 App 挂起后远程刷新灵动岛状态。
3. **iOS 17+ 交互式 `AppIntent`**：为 `SLAgentQuickWidget` 增加刷新/快捷触发 Intent。

---

## 四、对应派活工单

- `WO-08`：修复 `Remote.swift` 每 10 帧覆盖灵动岛状态 Bug，完善 `SLRemoteActivityPhase` 状态机、`staleDate` 省电挂起态、线路标签与展开态直达按钮。
- `WO-09`：接入 iOS 本地通知中心（完工/断连/解锁直达）+ 电脑端可选 Webhook（支持 `sl://remote?slot=` 跳转）+ App Groups 条件化 Entitlement 配置文档与验证脚本。
