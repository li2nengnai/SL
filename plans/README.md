# SL 下一阶段产品与 UI 深度规划总览（基于 Build 37）

- **基线版本**：SL 1.0.0 Build 37（提交 `64b092f`，分支 `main`，CI Run `51596009674` 通过，IPA 校验通过）
- **规划范围**：液态玻璃体系规范、弧形球与滑切手势、输入胶囊与 R3、灵动岛/通知常驻、60fps 串流体验、四端联动一期、香港中转异网体验
- **规划原则**：严格基于 Build 37 实际源码与本机伴随端/FRP 现况，先修真实断口与体验短板，再做架构升级；所有需求拆分为可直接派活的原子工单，不改旧 ZSB，不引入臃肿抽象。

---

## 派单前核对（Build 49，05b82e0）

以下 Build 37 为历史快照。运行 51644391435 已验证 14 张模拟器截图、协议自检和 UI 测试。现有原生玻璃面板、单输入框、滑切和定格、活动过期、后台解码与 SLF2 画布均应增量验收。Windows 端已使用 GDI、OpenCV 与双监听。回环和 Tailscale 双绑不覆盖 WLAN。公网 ATS 根因需真机错误证据。签名、App Group、实体机切网和实际呈现帧率仍待验证。六批工单按 WORK-ORDERS.md 末尾矩阵安排。

## 一、Build 37 现状基线与关键代码实证发现

在起草本轮规划前，已完整核查 iOS 端（`App/`、`Shared/`、`SLWidget/`、`Tests/`、`tools/`、`project.yml`）及本机桌面伴随端（`sl_companion.py`、`control_core.py`、`C:\ProgramData\SLCompanion\frp/`），确认以下 **7 个关键事实与真实缺口**，它们直接决定了下一阶段各批次的优先级：

1. **液态玻璃缺乏体系级语义分层与防退化门禁**：`App/Panel.swift` 在 `64b092f` 已恢复原生液态玻璃，但 `App/Glass.swift` 中 `.home` / `.homeThin` / `.remote` 在 iOS 26 分支全部映射到 `.regular`；`ToolEditor`、`GraphLab`、`RemoteView` 双地址弹层未接入统一玻璃壳；`tools/sim.sh` 仅覆盖 7 张基础截图，未覆盖 Panel 三页、编辑态、Remote 及减弱透明度场景，缺乏防退化检测。
2. **底部滑切手势只有动画壳、没有手势驱动**：`App/Remote.swift` 已实现 `swipeDragX`、`swipeNeighborSlot`、邻槽快照卡片与缩放圆角渲染，但未绑定任何 `DragGesture` 驱动这两个状态；同时 `RemoteGhostCompareOverlay`（定格光幕对比）也缺少触发入口。
3. **底部输入区存在双 `TextField` 重复渲染，弧形球与展开栏易重叠**：展开 `showComposer` 后，`RemoteCommandComposerBar` 与常驻底部输入胶囊同时渲染两个 `TextField`；弧形球固定在 `padding(.bottom, 74)`，展开工具栏或弹出系统键盘时存在遮挡与误触风险。
4. **灵动岛与小组件存在三处硬伤**：`project.yml` 尚未声明 App Group Entitlement（`group.com.li2nengnai.sl`），真机跨进程快照共享受限；`Remote.swift` 在 `applyDecodedFrame` 中每 10 帧更新灵动岛时将文案写死为 `"只读查看中"`，会覆盖“可控操作”与“已完工”状态；退后台超过 29 秒挂起 socket 后无本地通知与 `staleDate` 兜底。
5. **当前串流上限仅 4–6 fps，硬件管线势在必行**：桌面伴随端使用 `PIL.ImageGrab.grab` + 软件 JPEG 编码 + 固定 `0.16s / 0.25s` 间隔，iOS 端在 `@MainActor` 内同步 `UIImage(data:)` 解码并软件合图。必须分两阶段推进（Stage 1 极速过渡至 20–30 fps，Stage 2 升级 WGC + 硬件 H.264/HEVC + iOS `VideoToolbox` 真 60 fps + 静止超清叠加）。
6. **四端联动基础协议已具雏形，但缺跨槽接力与统一态势**：桌面 4 个常驻 Agent 槽位（反重力、Gemini、DSH、豆包；Codex 按需展开）已统一纳入 `window_list` / `select_window` / `paste_text` / `agent_idle_done`，但缺少跨 Agent 原文一键接力、全槽工作态聚合看板、以及手机/电脑/ECS 的统一态势同步。
7. **香港中转本机已就绪，但受阻于 ATS 断言与串行拨号**：`C:\ProgramData\SLCompanion\frp/` 已具备 `frp v0.72.1` 配置、BBR 脚本与 Windows 计划任务脚本；但 `project.yml` 与 `tools/check_ipa.py` 仍仅允许 `100.64.0.0/10` ATS 例外，且客户端双地址采用 `1.2s` 串行超时切换，缺少 Happy Eyeballs 并发竞速与 `NWPathMonitor` 无感切网。

---

## 二、文档导航

| 编号 | 文档 | 核心主题 | 对应工单 |
| --- | --- | --- | --- |
| 01 | [液态玻璃体系规范](01-liquid-glass-spec.md) | 材质分层、全页面矩阵、深浅色与回退 Token、18+ 验收截图与门禁标准 | `WO-01` ~ `WO-03` |
| 02 | [弧形球与滑切手势](02-arc-orb-and-swipe-gestures.md) | 弧形球盲操扇区与动态避让、底栏横滑切槽、定格对比入口、手势冲突裁决 | `WO-04` ~ `WO-05` |
| 03 | [输入胶囊与 R3](03-input-capsule-and-r3.md) | 单输入胶囊去重、发送回执状态机、非空保护（#0024）、Gemini 软护栏、R3 素材通道 | `WO-06` ~ `WO-07` |
| 04 | [灵动岛与通知常驻](04-live-activity-and-persistent-notify.md) | App Group 实配、状态机修正与 `staleDate`、自签本地通知/Webhook 轨 + 付费签 APNs/AppIntent 轨 | `WO-08` ~ `WO-09` |
| 05 | [60fps 串流体验](05-60fps-streaming-experience.md) | 现网瓶颈剖析、Stage 1 SLF2 提速、Stage 2 WGC+硬编+VideoToolbox 60fps 管线、温控与打点 | `WO-10` ~ `WO-12` |
| 06 | [四端联动一期](06-four-end-linkage-phase1.md) | 四主力 Agent 态势聚合、跨槽 SHA-256 原文接力、统一动态流与桌面双向同步 | `WO-13` ~ `WO-14` |
| 07 | [香港中转异网体验](07-hk-relay-cross-network.md) | ECS 上线清单一览、ATS 与证书合规升级、Happy Eyeballs 竞速拨号、切网热迁与诊断 | `WO-15` ~ `WO-16` |
| WO | [分批派活工单总表](WORK-ORDERS.md) | Batch 0–5 共 16 张可执行工单（目标 / 范围 / 文件 / 验收 / 并行矩阵 / 风险） | 全部 `WO-01` ~ `WO-16` |

---

## 三、总体依赖与分阶段路线图

```mermaid
flowchart LR
    B0["Batch 0\n香港中转通网 & ATS 合规\nWO-15"] --> B1B["Batch 1B\n竞速拨号 & 切网热迁\nWO-16"]
    B1A["Batch 1A\n液态玻璃规范 & 截图门禁\nWO-01, WO-02, WO-03"] --> B2A["Batch 2A\n弧形球盲操 & 滑切手势\nWO-04, WO-05"]
    B1A --> B2B["Batch 2B\n单输入胶囊 & R3 回执\nWO-06, WO-07"]
    B2A --> B4["Batch 4\n四端联动一期\nWO-13, WO-14"]
    B2B --> B4
    B1B --> B3B["Batch 3B\n60fps 串流 Stage 1\nWO-10"]
    B3A["Batch 3A\n灵动岛修正 & 通知常驻\nWO-08, WO-09"] --> B4
    B3B --> B5["Batch 5\n60fps 硬件管线 Stage 2-3\nWO-11, WO-12"]
```

### 里程碑节奏建议

| 里程碑 | 包含批次 | 核心交付体验 | 预期验收手段 |
| --- | --- | --- | --- |
| **M1 · 质感立规 & 异网畅通** | Batch 0 + Batch 1A + Batch 1B | 香港 ECS 异网真正跑通且支持 LAN/HK 竞速秒连；全 App 玻璃层级统一且 CI 具备 18+ 截图门禁 | CI `macos-26` + `check_ipa.py` + 真机 5G/Wi-Fi 切换实测 |
| **M2 · 单手操控 & 常驻闭环** | Batch 2A + Batch 2B + Batch 3A | 底部单手滑切 Agent + 弧形球甩选 + 无双框干扰的输入胶囊 + 非空保护 + 灵动岛状态精准与完工通知 | 模拟器 UI 测试 + 真机单手操作/后台 60s 完工提醒实测 |
| **M3 · 丝滑帧率 & 四端协同** | Batch 3B + Batch 4 | 串流先提速至 20–30fps（后台解码不掉帧），上线四端态势看板与跨 Agent 一键原文接力 | 真机双端录屏对比 + 端到端时延日志 |
| **M4 · 真 60fps 影院级远控** | Batch 5 | WGC + 硬件 H.264/HEVC + iOS `VideoToolbox` 60fps + 静止超清锐利文字 + 温控降帧 | LAN < 45ms @ 60fps / HK ECS < 110ms @ 30–60fps 真机实测 |

---

## 四、派活基本约束（所有执行 Agent 必读）

1. **禁止触碰红线**：不修改旧 ZSB 仓库、不把个人笔记/签名材料/真实 FRP Token 或私钥提交至 Git、不修改系统/GitHub 账号配置。
2. **文件所有权隔离**：凡涉及 `App/Remote.swift`（2305 行单文件热点）的工单，**同批次不得双开并行编辑该文件**；建议在 `WO-04` 或 `WO-06` 前置小步拆分视图与状态扩展文件，或严格按 [WORK-ORDERS.md](WORK-ORDERS.md) 的并行矩阵排期。
3. **验证口径一致**：每张工单交付必须区分 **本机检查 / CI 模拟器实测 / 真机未测项**；任何修改 `project.yml` 权限或 ATS 的改动，必须同步更新 `tools/check_ipa.py` 并说明最小权限理由。
