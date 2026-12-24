# SL 下一阶段可直接派活分批工单（Batch 0 – Batch 5）

- **基线版本**：SL 1.0.0 Build 37（`64b092f`，`main`）
- **工单总数**：16 张原子工单（`WO-01` ~ `WO-16`），归入 6 个执行波次（Batch 0 ~ Batch 5）
- **使用方式**：每张工单均可直接复制给单个执行 Agent 或开发者领活；先对照文末「并行派活防撞矩阵」安排并发，避免多人同时编辑 `App/Remote.swift`。

---

## 执行波次总览

| 批次 | 主题 | 包含工单 | 预计依赖 | 是否可与同级批次并行 |
| --- | --- | --- | --- | --- |
| **Batch 0** | 香港中转通网 & ATS 合规（最高优先） | `WO-15` | 无（基于 Build 37） | 可与 Batch 1A 并行 |
| **Batch 1A** | 液态玻璃体系规范 & 18+ 截图门禁 | `WO-01`, `WO-02`, `WO-03` | 无（基于 Build 37） | 可与 Batch 0 并行 |
| **Batch 1B** | 香港中转并发竞速拨号 & 切网热迁 | `WO-16` | 依赖 `WO-15` | 可与 Batch 1A / 3A 并行（注意 `Remote.swift` 串行） |
| **Batch 2A** | 弧形球盲操 & 底部滑切手势 & 光幕对比 | `WO-04`, `WO-05` | 建议在 `WO-01` 后 | `WO-04` 仅改 `RemoteOverlay.swift`，可先独立推进 |
| **Batch 2B** | 单输入胶囊去重 & R3 回执 & 非空保护 | `WO-06`, `WO-07` | 建议在 `WO-04` 后 | 涉及 `Remote.swift`，与 `WO-05`/`WO-16` 串行 |
| **Batch 3A** | 灵动岛状态机修复 & 通知常驻双轨 | `WO-08`, `WO-09` | 无硬依赖 | `WO-08` 改 `SLWidget`/`Shared`/`LiveActivityManager`（小改 `Remote.swift`） |
| **Batch 3B** | 60fps 串流 Stage 1（20–30fps 极速过渡） | `WO-10` | 建议在 `WO-16` 后 | 桌面端可先独立推进 |
| **Batch 4** | 四端联动一期（态势看板 & 跨槽接力） | `WO-13`, `WO-14` | `WO-14` 依赖 `WO-05`, `WO-06`, `WO-08`, `WO-13` | `WO-13` 先定契约并落伴随端，再接 `WO-14` 联调（不得忽略 `WO-13` 依赖） |
| **Batch 5** | 60fps 硬件管线 Stage 2–3（WGC + 硬编 + VideoToolbox） | `WO-11`, `WO-12` | 依赖 `WO-10` | 先 `WO-11` 后 `WO-12` |

> **工程前置建议（解耦 `App/Remote.swift` 热点）**：当前 `App/Remote.swift` 共 2,304 行，承载了网络协议、状态机、视图和扫码器。建议在开始 Batch 2 之前由首批改动者做一次零行为变更的机械拆分（`RemoteClient.swift` / `RemoteView.swift` / `RemoteNetworking.swift`），可使后续并行效率提升 3 倍。

---

## Batch 0 · 香港中转通网 & ATS 合规

### WO-15 · 香港 ECS ATS 最小权限升级与中转上线核验
- **优先级**：P0（阻断异网实测）
- **对应规范**：[07-hk-relay-cross-network.md](07-hk-relay-cross-network.md)
- **前置依赖**：需李歪确认香港中转最终目标形态（专用域名 vs 固定公网 IP）
- **目标**：打通 iPhone 通过香港 ECS 端口 `47831` 连接本机 `sl_companion` 的 ATS 合规链路，补齐端到端一键体检脚本。
- **范围**：
  - 做：更新 `project.yml` 的 `NSAppTransportSecurity.NSExceptionDomains`，按最小权限仅追加香港中转目标域名或单个公网 IP（禁止开启 `NSAllowsArbitraryLoads: true`）；同步更新 `tools/check_ipa.py` 精确断言；在 `tools/` 新增脱敏版中转链路健康检查脚本（检测 ECS `47831` TCP 可达、本机 `frpc` 任务状态、`sl_companion` 监听状态，不包含任何真实 token）。
  - 不做：不把 `C:\ProgramData\SLCompanion\frp\frpc.toml` / `frps.toml` 中的真实 `auth.token` 写入仓库；不修改学习模块或 UI 布局。
- **涉及文件**：
  - `project.yml`
  - `tools/check_ipa.py`
  - `tools/check_hk_relay.ps1`（新增，脱敏只读巡检脚本）
- **验收标准**：
  1. 本机运行 `node Engine/prepare.mjs` 通过。
  2. CI `SL iPhone` 构建成功，`python3 tools/check_ipa.py build/SL-ios-unsigned.ipa` 通过新 ATS 精确断言。
  3. 真机关闭 Wi-Fi 仅开 5G，在 SL 双地址填入香港中转地址，成功完成 TLSv1.3 + 叶证书指纹校验并收到首帧（记为真机实测项）。
- **风险与回滚**：仅改配置与校验脚本，回滚只需 `git revert` 单次提交。

---

## Batch 1A · 液态玻璃体系规范 & 验收截图门禁

### WO-01 · 重构 `SLGlassStyle` 四级语义 Token 与编辑角标统一
- **优先级**：P1
- **对应规范**：[01-liquid-glass-spec.md](01-liquid-glass-spec.md)
- **前置依赖**：无
- **目标**：解决 Build 37 中 `.home`/`.homeThin`/`.remote` 在 iOS 26 下同质化的问题，建立 `.surface` / `.tile` / `.hudClear` / `.hudControl` 语义分层并收敛硬编码色值。
- **范围**：
  - 做：在 `App/Glass.swift` 重构 `SLGlassStyle` 四级语义令牌及统一的高光边、降低透明度实色回退令牌、编辑角标令牌；更新 `App/SL.swift`、`App/Panel.swift`、`App/Tools.swift`、`App/Remote.swift`、`App/RemoteOverlay.swift` 中的样式调用；确保 `SLGlassGroup` 间距符合规范。
  - 不做：不修改学习空间（`Study.swift` 等）的暖纸背景与题面卡片样式；不改动业务逻辑。
- **涉及文件**：
  - `App/Glass.swift`
  - `App/SL.swift`
  - `App/Panel.swift`
  - `App/Tools.swift`
  - `App/Remote.swift`（仅样式枚举替换）
  - `App/RemoteOverlay.swift`（仅样式枚举替换）
- **验收标准**：
  1. CI `macos-26`（Xcode 26 / Swift 6.3+）编译零警告通过，模拟器 `SLUITests` 全绿。
  2. 浅色/深色/开启降低透明度下，首页与 Panel 视觉无回归，所有交互控件保持 `>= 44×44pt`。

### WO-02 · 补齐全 App 弹层 32pt 清透壳与玻璃一致性
- **优先级**：P1
- **对应规范**：[01-liquid-glass-spec.md](01-liquid-glass-spec.md)
- **前置依赖**：`WO-01`
- **目标**：统一 `ToolEditor`、`GraphLab` 与 `RemoteView` 双地址设置弹层的圆角（`32pt`）与卡片材质规范，消除实心灰 `Form` 割裂感。
- **范围**：
  - 做：为 `App/SL.swift` 与 `App/Panel.swift` 中的 `ToolEditor`/`GraphLab` 补齐 `presentationCornerRadius(32)`；将 `App/Remote.swift` 的 `showDualAddressSheet` 改造为与 `Panel` 一致的 `ScrollView` + `SLGlassGroup(spacing: 14)` + 玻璃分组卡 + `PanelSheetBackground`（保留 `reduceTransparency` 实色回退）；复查 `RemoteView.statusCardView` 诊断折叠框与次级按钮采用 `.surface`。
  - 不做：随手记文本编辑区保持清晰阅读纸面，不强加透明底降低打字可读性。
- **涉及文件**：
  - `App/SL.swift`
  - `App/Panel.swift`
  - `App/Remote.swift`
- **验收标准**：
  1. 双地址设置在浅/深色及降低透明度下文字清晰、无灰幕压暗、保存与错误提示功能不变。
  2. `SLUITests` 中新建随手记与保存回归测试通过。

### WO-03 · 扩展 18+ 模拟器验收截图矩阵与像素防退化门禁
- **优先级**：P1
- **对应规范**：[01-liquid-glass-spec.md](01-liquid-glass-spec.md)
- **前置依赖**：`WO-01`、`WO-02`
- **目标**：扩展 `tools/sim.sh` 覆盖 Panel 三弹层深浅色、编辑态、Remote 静态/模拟工作台、降低透明度与大字号截图，并加入自动化防玻璃退化脚本。
- **范围**：
  - 做：在 `#if DEBUG && targetEnvironment(simulator)` 下为 `App/SL.swift` / `App/Remote.swift` 增加轻量场景直达环境变量（如 `SL_CHECK_SHEET=spaces|options|library`、`SL_CHECK_EDIT=1`、`SL_CHECK_REMOTE_DEMO=1|orb`）；扩展 `tools/sim.sh` 产出 18+ 张命名规范截图；新增 `tools/check_screens.py` 校验分辨率、非纯色、云海帧差、深色 Panel 背景未退化为均匀灰块。
  - 不做：任何 Debug 演示钩子绝不进入 Release IPA（通过 `#if DEBUG && targetEnvironment(simulator)` 隔离，并由 `check_ipa.py` 复验）。
- **涉及文件**：
  - `App/SL.swift`
  - `App/Remote.swift`
  - `tools/sim.sh`
  - `tools/check_ipa.py`（复验 Release 二进制不含模拟器钩子；已在主线补齐）
  - `tools/check_screens.py`（新增；已在主线补齐，覆盖实心壳/实心卡双反例）
  - `.github/workflows/iphone.yml`（如需将 `check_screens.py` 接入 simulator job）
- **验收标准**：
  1. CI `Check iPhone experience` 产出完整 18+ 张截图至 `SL-checks` Artifact。
  2. `tools/check_screens.py` 输出全部 PASS；人为模拟把 Panel 背景改为不透明纯灰时脚本能准确报错拦截。

---

## Batch 1B · 香港中转并发竞速拨号 & 切网热迁

### WO-16 · Happy Eyeballs 并发竞速、NWPathMonitor 无感切网与线路诊断
- **优先级**：P1
- **对应规范**：[07-hk-relay-cross-network.md](07-hk-relay-cross-network.md)
- **前置依赖**：`WO-15`
- **目标**：消除 5G 出门空等 1.2s LAN 超时的痛点，实现 Wi-Fi ↔ 5G 零黑屏热切与双地址一键测速诊断。
- **范围**：
  - 做：在 `App/Remote.swift` 引入 `Network.NWPathMonitor`；蜂窝网络直连 `wanEp` 跳过 RFC1918 LAN；Wi-Fi 下 0ms 拨 LAN + 350ms 并发探测 `wanEp`，**探测与会话认证分离，仅唯一胜出路径发送 `auth_proof` 进入业务会话**并关闭另一路；监听网络路径变化触发静默热切（保留 `cachedBackgroundFrame` 与 `resumeTargetSlot`）；顶栏胶囊固定展示 `LAN` / `HK` / `TS` 线路徽标；更新过时的“6 秒建连预算”文案；在双地址页新增「一键探测双线连通性与指纹」按钮。
  - 不做：不改变叶证书 SHA-256 Pinning 校验逻辑；不修改配对二维码协议；350ms 后若已发出 HK 探测，即使 LAN 最终胜出也不计为零中转流量。
- **涉及文件**：
  - `App/Remote.swift`
  - `App/RemoteNetworkProbe.swift`（新增，承载 `NWPathMonitor` 与双线探测辅助）
- **验收标准**：
  1. CI 编译与模拟器测试通过。
  2. 真机实测：蜂窝冷连跳过 LAN 直通 `HK`（`< 900ms`）；家庭 Wi-Fi 优先 `LAN`（0 ECS 流量）；开关 Wi-Fi 切网时无黑屏闪断，顶部液滴提示新线路并保持原 Agent 槽位。

---

## Batch 2A · 弧形球与滑切手势

### WO-04 · 弧形球极角扇区盲操、背板弧对齐、左右手镜像与智能避让
- **优先级**：P1
- **对应规范**：[02-arc-orb-and-swipe-gestures.md](02-arc-orb-and-swipe-gestures.md)
- **前置依赖**：`WO-01`
- **目标**：让弧形球从“需精准拖满 148pt”进化为“拇指轻甩 60pt 即可盲选”，并彻底消除与工具栏/键盘的遮挡冲突。
- **范围**：
  - 做：重写 `RemoteArcOrbSwitcher.hitTestSlot` 为死区（`r < 34pt`）+ 极角扇区命中模型；按首尾球角度动态计算背板弧 `trim`；新增左右手镜像模式（`orbHandedness` 持久化至 `UserDefaults`）与屏幕宽度防出屏夹紧；增加 `unseenDoneSlots` 绿色完工角标；与 `showComposer` 互斥展开并在键盘弹出时平滑隐藏。
  - 不做：不修改底层 WebSocket 切窗协议。
- **涉及文件**：
  - `App/RemoteOverlay.swift`
  - `App/Remote.swift`（传入键盘态、`unseenDoneSlots` 与互斥绑定）
- **验收标准**：
  1. 模拟器与真机验证：按住主球向左上轻甩 60–90pt 即可准确高亮并切换对应 Agent；滑回主球 34pt 内松手取消不误切。
  2. 键盘弹出时弧形球完全隐藏无遮挡；展开弧形球时底部工具栏自动收起；左手模式下卫星球不超出屏幕右边界。

### WO-05 · 接通底部滑切手势与定格光幕对比入口
- **优先级**：P1
- **对应规范**：[02-arc-orb-and-swipe-gestures.md](02-arc-orb-and-swipe-gestures.md)
- **前置依赖**：`WO-04`
- **目标**：真正激活 Build 37 预留的 `swipeDragX` / `swipeNeighborSlot` 邻槽滑切动画，并恢复 `RemoteGhostCompareOverlay`（定格光幕对比）触发入口。
- **范围**：
  - 做：在底部输入胶囊下方新增 `28pt` 专属滑切感应条（含极淡抓手指示）并在胶囊未聚焦时支持水平滑切，驱动 `swipeDragX`、`swipeNeighborSlot`、0.94 缩放与 36pt 圆角动画；实现位移 `>= 28%` 宽或速度预测 `>= 42%` 宽触发 `selectSlot` + 轻触觉反馈；在底部快捷工具带补回「定格对比」按钮赋值 `ghostSnapshot`，激活期间独占画布拖动。
  - 不做：不改动画布缩放（`MagnifyGesture`）与 `zoom > 1.01` 平移的原有手势。
- **涉及文件**：
  - `App/Remote.swift`
  - `App/RemoteOverlay.swift`
- **验收标准**：
  1. 真机/模拟器实测：在底部滑切条左右拖动，当前画布跟手缩圆角、邻槽快照平滑入场；超阈值松手切换槽位并弹出顶部灵动液滴；未达阈值弹性回弹不发切窗指令。
  2. 点击「定格对比」出现可拖动垂直光幕对比线，拖动不误触发电脑端点击，点「退出对比」干净恢复。

---

## Batch 2B · 输入胶囊与 R3

### WO-06 · 接入 `req_id` 发送回执与 5 秒交互重试（审查 #06 修订，扣除已完成单输入/保稿）
- **优先级**：P1
- **对应规范**：[03-input-capsule-and-r3.md](03-input-capsule-and-r3.md)
- **前置依赖**：`WO-04`（避免并发修改 `RemoteOverlay.swift`）
- **目标**：在已落地的单输入胶囊与按槽保稿基础上，接入 `req_id` 精确回执匹配与 5s 交互提示重试。
- **范围**：
  - 做：扩展 `paste_text` / `paste_ack` 协议支持可选 `req_id` 与 `elapsed_ms`（桌面端兼容旧客户端不带该字段）；iPhone 端按 `req_id` 绑定在途回执并在 5s 未回执时给出明确提示与核对引导（保持 12s 断连兜底与失败保稿）。
  - 不做：**严禁在缺少目标编辑控件识别与执行前二次焦点复查时实现 `Ctrl+A + Backspace` 自动清框**；本期不做手机传图（留作 R3-C 独立工单）。
- **涉及文件**：
  - `App/Remote.swift`
  - `App/RemoteOverlay.swift`
  - `E:\SL-Desktop-Preview\companion\control_core.py`
  - `E:\SL-Desktop-Preview\companion\sl_companion.py`
  - `E:\SL-Desktop-Preview\companion\test_companion_097.py`（补充 `req_id` 单测）
- **验收标准**：
  1. 桌面端单测验证 `paste_text` 携带 `req_id` 时原样回传 `req_id` 与 `sha256` 校验结果。
  2. 模拟电脑端返回 `focus_mismatch` 或 `read_only` 时，手机端保留已输入草稿不丢失并显示明确失败提示与重试按钮。

### WO-07 · R3 常用指令模板（保持 Gemini `manual_only` 手动提交）
- **优先级**：P2
- **对应规范**：[03-input-capsule-and-r3.md](03-input-capsule-and-r3.md)
- **前置依赖**：`WO-06`
- **目标**：补齐单手高频发指令效率，同时坚守 Gemini `manual_only` 防误回车边界（键盘避让已在主线落地）。
- **范围**：
  - 做：在快捷工具带增加可编辑的本地高频短语模板条（默认预置 6 条：继续 / 先给方案 / 跑测试 / 总结差异 / 仅解释不动代码 / 检查边界，持久化至 `UserDefaults`）。
  - 不做：不接入第三方语音 SDK；**不解锁 Gemini 自动回车**（维持 `manual_only = true`，需要用户肉眼核对后手动提交）。
- **涉及文件**：
  - `App/RemoteOverlay.swift`
  - `App/Remote.swift`
- **验收标准**：
  1. 点击模板短语可一键填入胶囊或对非护栏槽位发送；新增/删除模板重启 App 后持久化保留。
  2. Gemini 槽位点击模板仅填入/原样粘贴，绝不自动发送回车。

---

## Batch 3A · 灵动岛与通知常驻

### WO-08 · 灵动岛展开态多直达按钮与 RTT 节流（扣除已完成逐帧修复/过期/分槽状态）
- **优先级**：P1
- **对应规范**：[04-live-activity-and-persistent-notify.md](04-live-activity-and-persistent-notify.md)
- **前置依赖**：无
- **目标**：在已落地的当前槽/完工槽分离、控制权同步、`staleDate` 与小组件离线过期判定基础上，补齐 `>= 3.0s` RTT 更新节流与展开态多按钮直达。
- **范围**：
  - 做：在 `Shared/SLActivityAttributes.swift` 扩展 `SLRemoteActivityPhase`（新增 `reconnecting` / `controlling` / `agentDone` / `suspended`）与 `routeTag` / `doneSlotId` / `updatedAt` 字段；在 `App/LiveActivityManager.swift` 加入状态去重与 `>= 3.0s` RTT 更新节流，并正确设置 `staleDate`；清理 `App/Remote.swift` 中 `applyDecodedFrame` 的硬编码刷新，改为统一快照上报；在 `suspendSocketForBackground` 切入 `.suspended`；升级 `SLWidget/SLWidgetBundle.swift` 紧凑态与展开态 3 按钮直达。
  - 不做：不强制启用会破坏个人免费自签的推送 Entitlement。
- **涉及文件**：
  - `Shared/SLActivityAttributes.swift`
  - `App/LiveActivityManager.swift`
  - `SLWidget/SLWidgetBundle.swift`
  - `App/Remote.swift`（仅 `LiveActivityManager` 调用处）
- **验收标准**：
  1. 开启受控模式后持续串流 100 帧以上，灵动岛始终保持「可控」，不再被覆盖成「只读查看中」。
  2. 收到 `agent_idle_done` 时灵动岛立即变为绿色「完工」态；退后台满 29s 挂起后灵动岛切换为「待机 · 轻点秒连」。
  3. 展开态点击「拉取剪贴板」Deep Link 能直达目标槽位并拉取原文。

### WO-09 · 本地完工/断连通知 + 电脑端可选 Webhook 推送 + App Groups 条件化配置
- **优先级**：P2
- **对应规范**：[04-live-activity-and-persistent-notify.md](04-live-activity-and-persistent-notify.md)
- **前置依赖**：`WO-08`
- **目标**：让个人自签用户也能在后台/锁屏收到 Agent 完工提醒并一键直达窗口，同时为未来付费证书预留 App Groups 配置模板。
- **范围**：
  - 做：新增 `App/RemoteNotifier.swift` 封装 `UNUserNotificationCenter`（按需申请权限、30s 同槽防抖、点击通知解析 `slot` 进工作台、提供提醒级别设置）；在 `E:\SL-Desktop-Preview\companion\sl_companion.py` 增加默认关闭的可选 Webhook 通知器（当 `IdleDoneDetector` 触发完工且无活跃客户端连接时，发送携带 `sl://remote?slot=<slot>` 的轻量 POST 通知）；在 `docs/` 或 `tools/` 补充 App Groups 条件开启说明（不破坏默认无签打包）。
  - 不做：不向任何第三方默认上报数据（Webhook 默认留空关闭，完全由用户自填自建地址）。
- **涉及文件**：
  - `App/RemoteNotifier.swift`（新增）
  - `App/SL.swift`（挂载通知点击跳转委托）
  - `App/Remote.swift`
  - `E:\SL-Desktop-Preview\companion\sl_companion.py`
  - `E:\SL-Desktop-Preview\companion\test_companion_097.py`
- **验收标准**：
  1. 后台 29s 保活期内收到 `agent_idle_done` 时 iPhone 弹出本地通知，点击通知直接进入对应槽位。
  2. 电脑端单测验证配置 Webhook 后完工触发异步 POST（超时 <= 3s 不阻塞抓帧），未配置时零网络请求。

---

## Batch 3B · 60fps 串流 Stage 1

### WO-10 · SLF2 极速提帧（Windows WGC/TurboJPEG + iOS CALayer 上屏；扣除已完成后台串行解码）
- **优先级**：P1
- **对应规范**：[05-60fps-streaming-experience.md](05-60fps-streaming-experience.md)
- **前置依赖**：建议在 `WO-16` 之后
- **目标**：在已落地的 SLF2/JSON 串行后台解码与静止 FPS 回落基础上，引入 Windows WGC/TurboJPEG（按帧起始时刻控频）与 iOS `CALayer` 直出，实测提升至 20–30 fps。
- **范围**：
  - 做：Windows 端抽象 `FrameCapturer`（优先 DXGI/WGC 仅抓锁定窗口区，失败回退 `ImageGrab`），编码关闭 `optimize=True` 并优先使用 `PyTurboJPEG`，放开 `direct_interval = 0.033s` / `motion_interval = 0.05s` 与按 RTT 动态调整 `max_inflight_frames (2..8)`；iOS 端新增 `App/RemoteCanvasLayer.swift`（后台专用解码队列 + `UIViewRepresentable` `CALayer.contents` 直出，绕开 SwiftUI `Image` 全树重算）。
  - 不做：本单不改协议魔数（仍发 `SLF2`），确保新旧版本平滑过渡。
- **涉及文件**：
  - `E:\SL-Desktop-Preview\companion\sl_companion.py`
  - `E:\SL-Desktop-Preview\companion\capture_fast.py`（新增）
  - `App/RemoteCanvasLayer.swift`（新增）
  - `App/Remote.swift`
- **验收标准**：
  1. 桌面端基准测试：单帧抓图+JPEG 编码耗时从 `35–75ms` 降至 `< 12ms`。
  2. 局域网实测滚屏场景持续稳定 `>= 20 fps`，iOS 主线程缩放/弧形球手势零掉帧。

---

## Batch 4 · 四端联动一期

### WO-13 · 桌面端多槽非侵入巡检、`slots_pulse` 广播与伴随 UI 双向同步
- **优先级**：P2
- **对应规范**：[06-four-end-linkage-phase1.md](06-four-end-linkage-phase1.md)
- **前置依赖**：`WO-06`
- **目标**：让桌面端实时感知全部 4 大主力 Agent（反重力 / Gemini / DSH / 豆包 + 按需 Codex）的在线/输出/完工状态，并支持一键还原全部窗口尺寸。
- **范围**：
  - 做：在 `control_core.py` 增加每 2.5s 非侵入多槽状态轮询（不抢焦点）与 `restore_all_windows` 协议入口；在 `sl_companion.py` 实现增量 `slots_pulse` 广播（状态变化才发）；在 `companion_ui.py` 能量核/状态区实时展示当前接入线路（LAN/HK/TS）、锁定槽位及最近一次接力/粘贴回执摘要。
  - 不做：不引入外部数据库或云端账号服务。
- **涉及文件**：
  - `E:\SL-Desktop-Preview\companion\control_core.py`
  - `E:\SL-Desktop-Preview\companion\sl_companion.py`
  - `E:\SL-Desktop-Preview\companion\companion_ui.py`
  - `E:\SL-Desktop-Preview\companion\test_companion_097.py`
- **验收标准**：
  1. 单测覆盖 `slots_pulse` 仅在状态变化时触发、`restore_all_windows` 正确还原全部已缩窄窗口。
  2. 在桌面端切换只读/可控或手机端切换槽位时，`companion_ui.py` 界面在 200ms 内同步刷新。

### WO-14 · iPhone 四端态势抽屉、跨 Agent 一键原文接力与会话动态流
- **优先级**：P2
- **对应规范**：[06-four-end-linkage-phase1.md](06-four-end-linkage-phase1.md)
- **前置依赖**：`WO-05`, `WO-06`, `WO-08`, `WO-13`
- **目标**：在手机端落地四端协同中枢，实现“一屏看四端态势、两步零损跨槽接力、一键还原电脑窗口”。
- **范围**：
  - 做：新增 `App/RemoteAgentHubSheet.swift`（`.surface` 液态玻璃半高抽屉，点工作台顶栏槽位名唤起），展示 4 大主力 Agent（+ 在线 Codex）实时状态与未读完工标记；实现跨 Agent 一键原文接力（来源槽拉取 → SHA-256 验真 → 目标槽切换并粘贴，支持附带可选前置指令词与 Gemini 默认不回车保护）；实现精简会话动态流（最近 30 条脱敏记录，点击完工条目直达槽位）和「恢复全部桌面窗口」按钮。
  - 不做：不落盘完整聊天正文，仅保留字数、时间戳、槽位与 8 位 SHA-256 前缀。
- **涉及文件**：
  - `App/RemoteAgentHubSheet.swift`（新增）
  - `App/Remote.swift`
  - `App/RemoteOverlay.swift`
  - `App/Panel.swift`（最近页展示脱敏会话动态流）
- **验收标准**：
  1. 真机端到端走通「从 Gemini 拉取原文 → 接力给反重力 → SHA-256 校验通过粘贴」，原文换行与特殊字符零损耗。
  2. 触发「恢复全部桌面窗口」后，电脑端所有曾被缩窄的窗口复原至记录尺寸。

---

## Batch 5 · 60fps 硬件编解码管线（Stage 2 – Stage 3）

### WO-11 · SLF3 硬件 H.264 编解码管线与静止超清文字叠加层
- **优先级**：P2
- **对应规范**：[05-60fps-streaming-experience.md](05-60fps-streaming-experience.md)
- **前置依赖**：`WO-10`
- **目标**：实现局域网真 60fps 硬件编解码与静止 700ms 锐利文字补帧，兼容回退 SLF2。
- **范围**：
  - 做：在握手 `pair_hello` / `auth_hello` 增加 `codecs: ["h264", "slf2"]` 协商；Windows 端新增 `video_encoder.py`（WGC → `h264_nvenc` / `h264_qsv` / `h264_amf` / `libx264 zerolatency` 零 B 帧编码，封装 32B `SLF3` 二进制帧头，支持 `request_idr` 按需关键帧与静止 700ms `HQStill` 叠帧）；iOS 端新增 `App/RemoteVideoLayer.swift`（SPS/PPS 解析 + `AVSampleBufferDisplayLayer` 硬件零拷贝 60fps 显示 + 顶层静止锐化图像叠加 + 解码异常自动 `flush` 并请求 IDR）。
  - 不做：不另开 UDP 端口，全程复用既有 `47831` WSS 隧道以无缝通过香港 FRP。
- **涉及文件**：
  - `E:\SL-Desktop-Preview\companion\video_encoder.py`（新增）
  - `E:\SL-Desktop-Preview\companion\sl_companion.py`
  - `App/RemoteVideoLayer.swift`（新增）
  - `App/Remote.swift`
- **验收标准**：
  1. 局域网滚屏实测稳定 `55–60 fps`，端到端延迟 `< 45 ms`，静止 0.7s 后代码/小字切换至 4:4:4 锐利静止帧无模糊。
  2. 旧客户端（仅声明 SLF2）或无硬编环境自动回退 SLF2，不崩溃、不断连。

### WO-12 · 双线路自适应码控、iPhone 温控降帧与全链路 T0–T5 延迟诊断浮层
- **优先级**：P3
- **对应规范**：[05-60fps-streaming-experience.md](05-60fps-streaming-experience.md)
- **前置依赖**：`WO-11`、`WO-16`
- **目标**：让 60fps 管线在香港中转异网与长时间使用场景下依然稳定不积压、不发烫，并具备可视化数据排障能力。
- **范围**：
  - 做：实现 LAN（6–14 Mbps / 60fps）、HK ECS（1.8–5.5 Mbps / 30–60fps）、弱网省流（0.8–1.8 Mbps / 15–24fps）三档自适应码控；客户端上报 `recv_fps` / `decode_ms` / `queue_depth` 与 `ProcessInfo.thermalState`（`.serious` 限 30fps，`.critical` 限 15fps）；在工作台顶栏长按唤出极简玻璃延迟诊断浮层（展示抓屏/编码/网络/解码分项耗时、实时码率与编码器类型）。
  - 不做：不默认常驻大块性能 HUD 污染干净画面（仅长按主动查看）。
- **涉及文件**：
  - `E:\SL-Desktop-Preview\companion\video_encoder.py`
  - `E:\SL-Desktop-Preview\companion\sl_companion.py`
  - `App/RemoteVideoLayer.swift`
  - `App/RemoteOverlay.swift`
  - `App/Remote.swift`
- **验收标准**：
  1. 香港 ECS 5G 连续观看 15 分钟无延迟持续雪崩积压，P90 端到端 `< 110 ms`。
  2. 模拟 `.serious` 温控通知时自动下发限帧指令并在顶栏提示 `温控30fps`。

---

## 并行派活防撞矩阵（审查 #16 修订：按实际写入文件独占排程）

| 并发波次 | 可同时派出的工单组合 | 写入文件隔离与依赖说明 |
| --- | --- | --- |
| **第一波并行** | `WO-15`（`project.yml` / `check_ipa.py` / `check_hk_relay.ps1`） + `WO-01`（`Glass.swift` 及样式令牌） | 零文件交集；`WO-15` 须先完成真机失败错误码采集 |
| **第二波串行/隔离** | `WO-02`（弹层壳）→ `WO-03`（`sim.sh` / `check_screens.py` / Debug 钩子）；同时可并行 `WO-10` 桌面端（`capture_fast.py`） | `WO-02`/`WO-03` 均触碰 `SL.swift` / `Remote.swift`，按序串行，不与 `WO-04` 争抢 `Remote.swift` |
| **第三波串行（`Remote.swift` 独占）** | 按顺序依次合入：`WO-16` → `WO-04` → `WO-05` → `WO-06` → `WO-07` → `WO-08` → `WO-10` iOS 端（`RemoteCanvasLayer.swift` + `Remote.swift`） | 所有写入 `App/Remote.swift` 的工单严格独占时段，杜绝合并冲突 |
| **第四波（伴随端串行、跨端隔离）** | 先 `WO-09`（`RemoteNotifier.swift` + `SL.swift` + `Remote.swift` + `sl_companion.py`）→ 再 `WO-13`（`control_core.py` + `sl_companion.py` + `companion_ui.py`） | 避免 `WO-09` 与 `WO-13` 同时修改 `sl_companion.py` |
| **第五波（依赖闭环后并行）** | `WO-14`（依赖 `WO-13` 完成后合入：`RemoteAgentHubSheet.swift` + `Remote.swift` + `RemoteOverlay.swift` + `Panel.swift`） + `WO-11` 桌面端（`video_encoder.py`） | 顶栏**轻点槽位名**归 `WO-14` 态势抽屉，**长按顶栏**归 `WO-12` 延迟诊断 |
| **第六波串行（60fps 硬解与诊断）** | `WO-11` iOS 端（`RemoteVideoLayer.swift` + `Remote.swift`）→ `WO-12`（码控、温控与顶栏长按诊断浮层） | 补齐完整依赖链，覆盖全部 16 张工单（`WO-01`~`WO-16`） |
