# 03 · 输入胶囊与 R3 演进规划

> **核心目标**：把远程操控从 R2 的“盲发剪贴板粘贴”升级为 **R3“可感知状态、不覆盖未发草稿、有明确回执、能传模板与素材”的单手原生输入中枢**。
>
> **基线源码**：`App/Remote.swift`（`sendInstruction`, `pasteOneTapClipboard`, `pasteCondensedClipboard`, 底部输入胶囊 L2143–L2231）、`App/RemoteOverlay.swift`（`RemoteCommandComposerBar`）、`E:\SL-Desktop-Preview\companion\control_core.py`（`paste_text_verified`, `SAFE_KEYS`）。
>
> **关联已知问题**：Open Issue `#0024`（真机回报目标框残留内容、换稿非空保护返回 `changed`、发送反馈与时序模糊）。

---

## 一、Build 37 现存缺陷（必先清理）

1. **双 `TextField` 重复叠加**：当点击右下角快捷按钮打开 `showComposer` 时，`RemoteCommandComposerBar` 自带一个多行 `TextField`，底部常驻胶囊里还有一个绑定同一 `commandDraft` 的 `TextField`，同屏出现两个输入框，占据近 1/3 屏高且焦点互相抢占。
2. **发送结果无颗粒度追踪**：当前按下发送按钮立刻清空 `commandDraft = ""`；若电脑端因 `focus_mismatch`、`read_only`、`window_occluded` 或网络抖动失败，用户刚打完的长段指令直接丢失，只能重写。
3. **非空保护与覆盖策略缺失（Issue #0024）**：电脑端 Agent 输入框中若已有残留草稿（如上一次未发出的 `okok`），直接 `Ctrl+V` 会拼接在残留文字后面造成语义污染；需要明确的前态处理机制。
4. **键盘弹出未联动画布视口**：长输入时软键盘顶起底部胶囊，但未自动隐藏弧形球，且目标 Agent 底部输入框被键盘遮挡时缺少临时预览抬升。

---

## 二、输入胶囊架构重塑（单输入框原则）

彻底删除 `RemoteCommandComposerBar` 内部的第二个 `TextField`，将底部重构为 **「常驻单输入胶囊 + 按需展开的纯快捷工具带」**：

### 2.1 常驻底栏三段结构（高 `>= 44pt`，`SLGlassGroup(spacing: 8)`）

1. **左侧 · 剪贴板 / 素材液滴（44pt 圆钮 / 动态胶囊）**：
   - **默认态**：轻点一键拉取或原样粘贴剪贴板（优先已拉取的电脑端 `clipboardPayload`，否则取 iPhone `UIPasteboard.general.string`）；
   - **长按菜单**：
     - 「从电脑拉取原文（SHA-256）」；
     - 「发送手机剪贴板（不自动回车）」；
     - 「发送相册图片 / 截图到电脑」（R3 Phase 2）；
   - **已就绪态**（有待贴 `clipboardPayload`）：变形为白底高对比胶囊显示字数（如 `128字`），点即原样粘贴，长按可预览/清除。
2. **中间 · 原生液态玻璃输入胶囊（`.hudControl`，圆角 `22pt`）**：
   - 自适应 `1...4` 行高度，内置占位符明确当前目标与模式：
     - 普通槽位：`向 反重力 输入…`
     - Gemini 护栏态：`粘贴到 Gemini（仅填框不回车）`
   - 右内侧主动作钮（34pt 实心圆）：
     - 有文字时亮白底黑图标（普通槽位 `arrow.up` 发送并回车；护栏态 `arrow.down.doc.fill` 原样粘贴）；
     - 发送中（等待 `paste_ack`）变为 `ProgressView` 旋转态，**未收到 `ok == true` 前绝不清空 `commandDraft`**！
     - 非护栏槽位在工具带提供「仅粘贴」动作（不自动回车），避免误发；严禁盲发 `Ctrl+A + Backspace` 自动清框。
3. **右侧 · 快捷工具开关（44pt 圆钮）**：
   - 展开/收起 **纯工具带**（高度紧凑，单行横向滑动玻璃胶囊，不含重复输入框，所有按键外层热区 `>= 44×44pt`）：
     - 滚屏：`上滚`、`下滚`；
     - 安全键：`回车 ↵`（Gemini 护栏态隐藏并由客户端拦截）、`Esc`、`全选`、`复制`、`退格`；
     - 快捷动作：`仅粘贴`、`定格对比`、`常用指令模板`、`恢复窗口原尺寸`。

---

## 三、发送回执状态机与草稿防丢失

### 3.1 协议扩展（向后兼容 R2 伴随端）

给 `paste_text` 增加可选字段 `req_id`（客户端生成短 UUID）与 `clear_before_paste: Bool`（默认 `false`）：

```json
// iPhone -> PC
{
  "type": "paste_text",
  "ver": 3,
  "req_id": "tx_9a2f",
  "text": "...",
  "sha256": "<64-hex>",
  "auto_enter": true,
  "clear_before_paste": false
}

// PC -> iPhone (paste_ack)
{
  "type": "paste_ack",
  "req_id": "tx_9a2f",
  "ok": true,
  "sha256": "<64-hex>",
  "utf8_bytes": 42,
  "auto_enter_applied": true,
  "manual_only": false,
  "elapsed_ms": 86,
  "reason": null
}
```

### 3.2 客户端发送生命周期（防丢稿核心）

1. **按槽位草稿暂存**：`draftBySlot: [String: String]`（切槽或退后台自动保留，App 重启可保留最近 1 条未发送草稿至本地 `UserDefaults`）。
2. **发送状态机**：
   - `idle` → 用户点发送 → `sending(reqId, startedAt)`（胶囊置微灰锁防双击，保留草稿原文）；
   - 收到 `paste_ack(ok: true)` → 清空当前槽位草稿，顶部液滴闪现回执（例如 `已粘贴并回车 · 86ms` 或 `已原样粘贴到 Gemini`），轻震 `.success`；
   - 收到 `paste_ack(ok: false, reason: ...)` 或 `5s` 超时 → **保留草稿原文**，底部弹出紧凑错误条 +「重试」按钮（针对 `focus_mismatch` 提供「先切回前台并重试」）。

---

## 四、非空输入框保护与 Gemini 护栏安全边界（审查 #06 修订）

### 4.1 解决 Open Issue #0024（禁止无目标识别的盲清框）

窗口在前台**不足以证明**输入焦点位于目标输入框；若盲目发送 `Ctrl+A → Backspace`，可能误删文档正文或聊天记录。修订原则：

1. **当前阶段禁止自动清框**：WO-06 先独立验收 `req_id` 回执、草稿防丢与失败重试，**不实施** `clear_before_paste` / 一键 `Ctrl+A + Backspace` 清框。
2. **未来准入条件**：仅当伴随端具备**目标编辑控件识别（UI Automation / 控件类校验）+ 当次用户显式确认 + 执行前二次焦点复查**，并经空白测试编辑器、焦点转移、未知控件三项误删防护验证通过后，才允许评审接入清框能力。

### 4.2 Gemini `manual_only` 护栏保持手动提交

保留决策与既有实现：

- **强制手发保护**：Gemini 槽位保持 `manual_only = true`，允许点击、滚屏、缩放、原样粘贴，**禁止客户端或伴随端自动回车**，也不得仅靠单改 iOS 端解锁 Gemini 自动回车。
- **验收边界**：涉及伴随端审批、窗口归属及实际按键复核的变更须双端联调与独立验收，不在此规划文档中预设放行。

---

## 五、R3 扩展能力分期（保持简洁，按需启用）

| 分期 | 能力项 | 实现路径 | 是否进入当前工单 |
| --- | --- | --- | --- |
| **R3-A（必做）** | 单输入胶囊去重（已完成） + `req_id` 回执状态机 + 按槽草稿防丢失（已完成） + 键盘避让（已完成） | `App/Remote.swift`, `App/RemoteOverlay.swift`, `control_core.py`, `sl_companion.py` | 是（`WO-06`，不含盲清框） |
| **R3-B（必做）** | 常用指令模板（本地可编辑 6–10 条高频指令）+ 语音输入直连系统听写（Gemini 维持 `manual_only` 手动回车） | `App/RemoteOverlay.swift` 新增轻量模板条，复用 iOS 系统听写键 | 是（`WO-07`） |
| **R3-C（预留接口）** | 手机相册/截图传图到电脑（`upload_media` 分片 + SHA-256 存至 `C:\ProgramData\SLCompanion\inbox\` 并自动把本地路径粘贴给当前 Agent） | 后续专项，不阻塞本期发布 | 预留协议字段，下一阶段派活 |

---

## 六、对应派活工单

- `WO-06`：接入 `req_id` 发送回执状态机与 5s 交互重试提示（单输入胶囊去重、按槽保稿与 12s 断连兜底已在主线落地；不含无控件校验的盲清框）。
- `WO-07`：上线高频指令模板条，维持 Gemini `manual_only` 手动提交保护（键盘避让已在主线落地）。
