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
     - 长按发送钮提供双选项：「仅粘贴不回车」/「清空目标框再粘贴」（解决 Issue #0024）。
3. **右侧 · 快捷工具开关（44pt 圆钮）**：
   - 展开/收起 **纯工具带**（高度仅 ~44pt，单行横向滑动玻璃胶囊，不含重复输入框）：
     - 滚屏：`上滚`、`下滚`；
     - 安全键：`回车 ↵`（护栏开启时带确认提示或隐藏）、`Esc`、`全选`、`复制`、`退格`、`清空框（Ctrl+A + Backspace）`；
     - 快捷动作：`定格对比`、`常用指令模板`、`恢复窗口原尺寸`、`护栏开关`。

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

## 四、非空输入框保护与 Gemini 软护栏规范

### 4.1 解决 Open Issue #0024（残留文字冲突）

不同 Agent（Webview/Electron/原生）难以 100% 无侵入读取输入框文本，采取 **“显式可控 + 最小副作用”两级防线**：

1. **快捷清框模式（R3 一期立即可做）**：
   - 长按发送按钮可选「先清空再粘贴（`clear_before_paste: true`）」，伴随端在 `paste_text_verified` 中执行 `Ctrl+A → Backspace → 30ms → Ctrl+V`，彻底避免 `okok` 残留拼接；
   - 工具带提供独立「清空框」按钮，用户肉眼在实时画面看到目标框有残留时一键清干净。
2. **剪贴板安全快照恢复（电脑端增强）**：
   - `paste_text_verified` 粘贴完成且等待 `80ms` 后，可配置是否恢复电脑端此前剪贴板内容（默认关闭以保持直观，用户开启时避免覆盖电脑正在用的剪贴板）。

### 4.2 Gemini `manual_only` 软护栏统一口径

对齐历史决策（0.97 取消硬锁，允许点击/粘贴/滚屏；Build 36 保护 Gemini 不自动回车）：

- **默认策略**：Gemini 槽位默认 `manual_only = true` —— **允许**点击、滚屏、缩放、原样粘贴，**仅默认禁用 `auto_enter`**（防误发未检查提示词）。
- **可控解锁**：在快捷工具带显示 `仅填框` 开关（仅针对当前会话生效，断连后自动恢复默认保护），用户确认需要时可一键开启本次会话自动回车；开启后胶囊按钮从 `arrow.down.doc.fill` 变为 `arrow.up` 并带琥珀色微提示点。

---

## 五、R3 扩展能力分期（保持简洁，按需启用）

| 分期 | 能力项 | 实现路径 | 是否进入当前工单 |
| --- | --- | --- | --- |
| **R3-A（必做）** | 单输入胶囊去重 + `req_id` 回执状态机 + 按槽草稿防丢失 + `clear_before_paste` + 键盘避让 | `App/Remote.swift`, `App/RemoteOverlay.swift`, `control_core.py`, `sl_companion.py` | 是（`WO-06`） |
| **R3-B（必做）** | 常用指令模板（本地可编辑 6–10 条高频指令，如“继续”“先给方案”“跑测试”“总结差异”）+ Gemini 会话级护栏开关 + 语音输入直连系统听写 | `App/RemoteOverlay.swift` 新增轻量模板条，复用 iOS 系统听写键 | 是（`WO-07`） |
| **R3-C（预留接口）** | 手机相册/截图传图到电脑（`upload_media` 分片 + SHA-256 存至 `C:\ProgramData\SLCompanion\inbox\` 并自动把本地路径粘贴给当前 Agent） | 后续专项，不阻塞本期发布 | 预留协议字段，下一阶段派活 |

---

## 六、对应派活工单

- `WO-06`：重构底部单输入胶囊、清理双 `TextField`、接入 `req_id` 发送回执状态机、草稿防丢与 `clear_before_paste`（含桌面端 `control_core.py` / `sl_companion.py` 兼容扩展）。
- `WO-07`：上线高频指令模板条、Gemini 会话级护栏开关、键盘弹出视口/弧形球联动避让。
