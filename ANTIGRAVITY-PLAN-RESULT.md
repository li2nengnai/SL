# SL 下一阶段产品与 UI 深度规划交付报告（基于 Build 37）

- **时间**：2026-12-24 CST
- **仓库**：`E:\AI\AI_Storage\01_Projects\跨Agent\SL`（分支 `main`，私有仓库 `li2nengnai/SL`）
- **基线提交**：`64b092f`（Build 37，CI Run `51596009674` 通过，液态玻璃已恢复、双地址、弧形球、香港中转本机就绪）
- **执行边界**：严格只做产品/UI/架构深度规划与工单拆解；**未改动任何功能代码，未触碰任何账号/登录配置，未向仓库写入任何真实 FRP Token 或私钥，未触碰未跟踪的历史结果文件（`GLASS-RESTORE-RESULT.md`、`PACK-RESULT.md`）**。

---

## 一、交付物清单（已写入 `plans/`）

| 文件路径 | 核心内容 |
| --- | --- |
| `plans/README.md` | 总控路线图、Build 37 代码实证 7 大缺口、Mermaid 依赖图、M1–M4 里程碑与派活红线 |
| `plans/01-liquid-glass-spec.md` | 四级材质语义模型（`.surface`/`.tile`/`.hudClear`/`.hudControl`）、全 App 逐页深浅色与无障碍规范、18+ 模拟器验收截图矩阵及像素级防退化门禁标准 |
| `plans/02-arc-orb-and-swipe-gestures.md` | 弧形球极角扇区盲操、背板弧精确对齐、左右手镜像与键盘/工具栏避让；接通底部滑切手势与定格光幕对比入口；全工作台手势冲突裁决表 |
| `plans/03-input-capsule-and-r3.md` | 清理双 `TextField` 重复渲染、单输入胶囊架构、`req_id` 发送回执与按槽草稿防丢失、非空输入框保护（直击 Issue #0024）、Gemini 会话级软护栏与 R3 模板/素材演进 |
| `plans/04-live-activity-and-persistent-notify.md` | 修复每 10 帧覆盖灵动岛状态 Bug、9 态状态机与 `staleDate` 省电挂起态、自签立即可用的本地通知 + 电脑端可选 Webhook 轨、付费签 App Groups / APNs 进阶轨 |
| `plans/05-60fps-streaming-experience.md` | 现网 4–6fps 逐段耗时剖析、Stage 1（WGC+TurboJPEG+iOS `CALayer` 20–30fps）、Stage 2（SLF3 硬编 H.264 + `VideoToolbox` 真 60fps + 静止 700ms 超清文字叠层）、Stage 3（双线路自适应码控 + 温控降帧 + T0–T5 观测浮层） |
| `plans/06-four-end-linkage-phase1.md` | 明确四端一期边界（反重力/Gemini/DSH/豆包 四主力 Agent × iPhone/伴随端/HK ECS/桌面工作区）、非侵入多槽状态巡检与 `slots_pulse`、跨 Agent SHA-256 一键原文接力、会话动态流与桌面双向同步 |
| `plans/07-hk-relay-cross-network.md` | 香港 ECS 上线前两大阻塞解法（`project.yml` + `tools/check_ipa.py` 最小权限 ATS 升级 + 投产核验）、蜂窝跳过 LAN + 350ms Happy Eyeballs 竞速拨号、`NWPathMonitor` Wi-Fi↔5G 零黑屏热切、线路徽标与一键测速诊断 |
| `plans/WORK-ORDERS.md` | **可直接派活的 16 张原子工单（Batch 0–5：`WO-01` ~ `WO-16`）**，每单含目标、范围、不做项、精确文件清单、量化验收标准、回滚策略及并行派活防撞矩阵 |

---

## 二、基于 Build 37 源码的关键实证发现（避免盲目派活踩坑）

1. **香港中转存在硬门禁阻塞（最高优先 `WO-15`）**：`project.yml` 与 `tools/check_ipa.py` 目前硬编码仅允许 `100.64.0.0/10` ATS 例外，公网香港 ECS 中转必须先按最小权限升级 ATS/证书策略并同步更新 `check_ipa.py`。
2. **底部滑切手势“有壳无驱”（`WO-05`）**：`App/Remote.swift` 已写好 `swipeDragX`、`swipeNeighborSlot` 与缩放圆角渲染，但没有任何 `DragGesture` 驱动，且 `RemoteGhostCompareOverlay` 缺少入口按钮。
3. **底部工具栏存在双输入框重叠（`WO-06`）**：展开 `showComposer` 时，`RemoteCommandComposerBar` 与常驻底部胶囊同时渲染两个绑定 `commandDraft` 的 `TextField`，且点击发送立即清空草稿，失败会直接丢稿。
4. **灵动岛存在状态覆盖与权限缺口（`WO-08`/`WO-09`）**：`applyDecodedFrame` 每 10 帧硬编码刷新 `"只读查看中"` 会冲掉“可控”与“完工”态；`project.yml` 尚未配置 App Groups，自签模式下需明确区分本地通知/Webhook 轨道与付费签 APNs 轨道。
5. **当前 4–6fps 上限源于软件抓编解码链路（`WO-10`–`WO-12`）**：桌面端 `PIL.ImageGrab` + `optimize=True` 软件 JPEG + 固定 `0.16/0.25s` 睡眠，叠加 iOS 主线程同步解码与 SwiftUI 重绘，必须先通过 Stage 1 止血至 20–30fps，再用 Stage 2 硬件编解码管线冲上 60fps。
6. **热点文件防撞建议**：`App/Remote.swift` 已达 2,304 行，派活时须遵循 `plans/WORK-ORDERS.md` 的并行防撞矩阵，或先做一次零行为变更的机械拆分再并行开发。

---

## 三、推荐立即派活顺序（首轮 3 条线并行启动）

1. **P0 通道（立即）**：派 `WO-15`（确认 HK ECS 用域名还是固定 IP，升级最小权限 ATS 并实测 5G 异网首通），紧接 `WO-16`（并发竞速拨号与切网热迁）。
2. **UI/质感通道（与 P0 并行）**：派 `WO-01` → `WO-02` → `WO-03`（夯实四级液态玻璃 Token 与 18+ 截图防退化 CI 门禁）。
3. **操控/帧率通道（紧随其后）**：先并行 `WO-04`（弧形球盲操）与 `WO-10` 桌面端（WGC + TurboJPEG），再串行合入 `WO-05`、`WO-06`、`WO-08`，收口至 Batch 4 四端联动与 Batch 5 真 60fps 硬编管线。
