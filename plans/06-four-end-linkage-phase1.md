# 06 · 四端联动一期规划

> **核心目标**：在现有“能分别看 4 个 Agent”的基础上，升级为 **“四端态势一目了然、跨 Agent 原文一键接力、手机与电脑状态实时双向同步”** 的轻量化协同工作台。
>
> **基线源码**：`App/Remote.swift`、`App/RemoteOverlay.swift`、`SLWidget/SLWidgetBundle.swift`、`E:\SL-Desktop-Preview\companion\control_core.py`、`E:\SL-Desktop-Preview\companion\companion_ui.py`、`E:\SL-Desktop-Preview\companion\agent_windows.json`。

---

## 一、明确「四端联动一期」的定义与边界（消除歧义）

结合 SL 仓库与伴随端现状（`SLAgentQuickWidget` 的 4 个常驻快切槽位 + 系统链路架构），一期对「四端」做**双层清晰对齐**：

1. **业务工作平面（四大主力 Agent 端）**：
   - **反重力（`antigravity`）** — 主力架构/规划/编码代理；
   - **Gemini（`gemini`）** — 深度对话/审校/构思端（带默认防误回车软护栏）；
   - **DSH（`dsh`）** — DeepSeek 思考/推理协作端；
   - **豆包（`doubao`）** — 语音/中文润色/快速查询端；
   - *(注：`codex` 保持第 5 按需槽位，在线自动出现、离线自动折叠，天然复用同一协议。)*
2. **系统拓扑平面（四角色协同闭环）**：
   - **端 1 · iPhone SL App**：单手操控、跨槽接力调度、灵动岛/通知接收；
   - **端 2 · Windows 伴随端（`sl_companion` + `companion_ui`）**：窗口锁定、状态检测、安全粘贴执行与人工急停；
   - **端 3 · HK ECS 中转节点**：异网穿透通道与后续状态事件汇聚点；
   - **端 4 · 桌面多 Agent 宿主机工作区**：4 大主力窗口的真实运行面。
   - **前向兼容声明**：本期所有事件总线（`slot_status_broadcast` / `relay_transfer` / `timeline_event`）均采用设备无关 JSON 契约，未来二期接入 iPad / Mac / Web 端时直接复用，不推翻协议。

**一期明确不做**：不做复杂云端账号登录系统、不做自动无人值守多轮循环代理编排（避免失控发错指令）、不做把整套学习数据上云同步。

---

## 二、一期四大核心能力设计

### 2.1 全槽态势实时广播（不再盲切才知道谁写完了）

**现状问题**：目前 `IdleDoneDetector` 只对**当前锁定查看的那个槽位**做帧变化检测（见 `sl_companion.py` L1643），用户盯着反重力时，完全不知道后台的 Gemini、DSH 或豆包是否在线、是否正在输出、是否已完工。

**一期升级**：
- 桌面端增加轻量 **低频多槽巡检器（每 2.5s 轮询非锁定槽位窗口存活 + Win32 标题/重绘活跃标记，不抢前台焦点）**；
- 协议新增 `slots_pulse` 增量推送消息（仅在任一槽位状态变化时推送，零空耗）：
  ```json
  {
    "type": "slots_pulse",
    "ts": 1766580000,
    "slots": [
      { "slot": "antigravity", "state": "outputting", "unread_done": false, "last_active_ts": 1766579998 },
      { "slot": "gemini", "state": "done", "unread_done": true, "last_active_ts": 1766579960 },
      { "slot": "dsh", "state": "idle", "unread_done": false, "last_active_ts": 1766579100 },
      { "slot": "doubao", "state": "offline", "unread_done": false, "last_active_ts": 0 }
    ]
  }
  ```
- **iPhone 端呈现**：
  - 弧形球主球出现未读完工绿点；展开卫星球时，每个槽位清晰显示四态：**呼吸蓝/白（输出中）/ 翡翠绿点（已完工未读）/ 实白（空闲在线）/ 半透灰（离线）**；
  - **轻点顶栏槽位名**滑出半高 **「四端态势抽屉」（`.surface` 液态玻璃卡片）**：一屏列出 4 大主力 Agent（+ 在线 Codex），展示状态、上次活跃时间、一键切换、以及快捷“取回/粘贴”按钮（**顶栏长按**保留给 `WO-12` 延迟诊断浮层，二者互不冲突）。

### 2.2 跨 Agent 一键原文接力（Relay Handoff）

高频真实场景：*“把电脑刚复制好的方案原文，零损搬运给反重力去实现”* 或 *“把反重力总结的问题，贴给 DSH 做交叉复核”*。

**一期极简 2 步闭环（取回与粘贴严格分离、全程 SHA-256 验真，零截断）**：
1. 在来源槽位（如 `Gemini`）：显式触发 **「从电脑取回剪贴板」**（纯读操作，绝不向目标窗写入），手机侧缓存为电脑剪贴板载荷（未绑定伴随端复制事件前统一标注为 **“电脑剪贴板”**，不伪造来源 Agent）；
2. 切到目标槽位（如 `反重力`）——或直接在「四端态势抽屉」点 **「切窗并接力 → 反重力 / DSH / 豆包 / Gemini」**：
   - 自动切窗至目标槽位（`select_window`）并等待 `window_selected(ok: true)` 且**收到目标首帧后**才允许粘贴（切窗失败绝不粘贴）；
   - 手机底栏剪贴板按钮高亮展示 `电脑 · 842字`，轻点即执行 `paste_text`（带 `sha256` 强校验；目标为 Gemini 时强制 `auto_enter: false` 手动提交）；
   - 支持勾选附加简短前置提示语（如“请审校以下内容：”），拼装后**重新计算最终载荷的 SHA-256 与 UTF-8 字节长度**再发送，保持审计清晰。

### 2.3 统一任务动态流（Session Timeline）

在「四端态势抽屉」底部和首页 `Panel.recent` 可查看本次会话的精简动态（内存 + 最近 30 条本地留存，不存敏感长文本正文，仅存摘要/字数/状态）：
- `22:14 · 反重力 已完工（点击直达）`
- `22:12 · 接力：Gemini → 反重力（842 字 · SHA-256 ✓）`
- `22:08 · 线路切换：局域网 → 香港 ECS（58ms）`
- `22:05 · 电脑端开启受控模式`

### 2.4 手机端 ↔ 桌面伴随端双向状态同步

增强 `E:\SL-Desktop-Preview\companion\companion_ui.py` 与手机端的状态一致性：
1. 电脑端能量核/灵动岛实时展示：**当前接入线路（LAN / HK ECS / Tailscale）**、**当前锁定槽位**、**最近一条接力/粘贴回执**；
2. 电脑端点击「暂停远程」或关闭「开启操控」时，手机端 100ms 内同步降级 UI（锁定输入胶囊为只读灰态并弹出明确横幅，不发无效点击）；
3. 手机端提供「全部恢复原窗尺寸」一键按钮（调用 `controller.restore_all_windows()`），方便回家坐回电脑前一键还原被缩窄的 4 个 Agent 窗口。

---

## 三、数据与安全底线

- 跨槽接力上限保持 `MAX_CLIPBOARD_BYTES = 2 MiB`，超限明确报错绝不静默截断；
- 动态流日志不落盘明文聊天内容（仅记录 `source_slot`、`target_slot`、`char_count`、`sha256_prefix_8`、`timestamp`、`ok`）；
- 所有写操作继续严格受 `control_enabled == true`、`foreground_hwnd == locked_hwnd` 与 `ver` 版本号保护。

---

## 四、对应派活工单

- `WO-13`：桌面端多槽非侵入状态巡检 + `slots_pulse` 广播 + `restore_all_windows` 协议指令 + `companion_ui.py` 线路/接力状态同步。
- `WO-14`：iPhone 端「四端态势抽屉（液态玻璃）」+ 跨 Agent 一键原文接力流 + 会话动态流 + 一键还原全部桌面窗口。
