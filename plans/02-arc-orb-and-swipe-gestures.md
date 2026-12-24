# 02 · 弧形球与滑切手势深度规划

> **设计目标**：在 iPhone 15 Pro 单手握持场景下，做到 **“闭眼也能 0.3 秒切到目标 Agent，画布缩放/滚屏与切窗零打架”**。
>
> **基线源码**：`App/RemoteOverlay.swift`（`RemoteArcOrbSwitcher`, `RemoteGhostCompareOverlay`, `RemoteIslandDroplet`）、`App/Remote.swift`（`workbenchView` L1919–L2237）。

---

## 一、Build 37 现状诊断（代码实证）

1. **弧形球已具备基础形态，但存在 4 个单手痛点**：
   - **碰撞风险**：`RemoteArcOrbSwitcher` 写死在 `.padding(.trailing, 18)` + `.padding(.bottom, 74)`。当底部 `showComposer == true`（工具条高度 ~110pt）或 iOS 键盘弹出时，主球与底部胶囊/工具栏存在遮挡与误触。
   - **盲操半径过严**：`hitTestSlot` 要求手指位移距离卫星球中心 `< 46pt`（卫星位于 `148–162pt` 弧线上）。单手拇指快速向左上轻甩 `65–110pt` 时，经常因未滑满 `148pt` 而脱靶取消。
   - **缺左手模式与小屏安全夹紧**：当前仅支持右下角向左上展开（`184°→84°`）；在 375pt 宽度或未来支持左手习惯时，缺少镜像（左下角 `356°→96°`）和边距防出屏保护。
   - **展开态背板弧线写死 trim**：`Circle().trim(from: 0.48, to: 0.78)` 对应约 `172.8°→280.8°`（SwiftUI 0° 在 3 点钟方向顺时针），与卫星实际摆放角 `184°→84°`（数学逆时针坐标，对应屏幕左上象限 `176°→276°`）有轻微不对称，且 5 槽 vs 6 槽未动态贴合首尾球角度。
2. **底栏滑切手势“有壳无驱”**：
   - `App/Remote.swift` L1924–L1953 已经写好了 `swipeDragX`、`swipeNeighborSlot`、邻槽快照（`client.slotSnapshots[neighbor]`）的跟手滑入、以及当前画布缩放（`0.94`）和圆角（`36pt`）动画，**但全文件没有任何手势更新 `swipeDragX` 和 `swipeNeighborSlot`**！
3. **定格光幕对比（Ghost Compare）入口丢失**：
   - `RemoteGhostCompareOverlay` 代码完整保留，但 `ghostSnapshot` 在 Build 37 精简底栏后没有任何赋值入口，变成不可达死功能。

---

## 二、弧形球（Arc Orb）交互升级规范

### 2.1 极角扇区盲操（Flick-to-Select）

保留“轻点展开 → 点选卫星”和“按住拖选 → 松手切换”双路径，重写 `hitTestSlot` 为 **死区 + 极角扇区** 模型：

- **取消死区（Deadzone）**：手指向量长度 `r < 34pt` 时视为未选中（松手仅收起，不切换）。
- **扇区命中区**：当 `r >= 34pt` 且方向处于扇形包络角内（带 `±14°` 边缘容错），按向量极角 `atan2(-dy, dx)` 直接映射至最近的卫星槽位：
  - 即使拇指只甩出 `60–90pt`，卫星球立刻放大至 `1.14x`、白底黑字高亮并触发 `.sensoryFeedback(.selection)` 轻触感；
  - 松手瞬间触发 `onSelectSlot(hit)`，同时以临界阻尼弹簧（`response: 0.20, dampingFraction: 1.0`）零过冲收拢；
  - 若手指滑回死区（`r < 34pt`）或拖出扇形反向区，高亮取消，松手安全撤销。

### 2.2 状态表达与云核呼吸灯

- **主球（54pt 直径，`.hudControl` 玻璃）**：
  - 空闲：`cloud.fill` 静谧白光；
  - 有任意 Agent 输出中（`isAnyOutputting`）：云核柔呼吸脉动（`1.6s` 周期，减弱动态效果时切换为静态高亮环）；
  - 有 Agent 刚完工未查看（新增 `unseenDoneSlots` 集合）：右上角浮现 `8pt` 翡翠绿点（`#34C759`）+ 轻柔外环，展开后对应卫星球带“完工”角标。
- **卫星球（48pt 直径，独立间距 `>= 16pt`，`SLGlassGroup(spacing: 2)`）**：
  - 展示顺序固定（形成肌肉记忆）：顺时针从左到上依次为 **反重力 → Gemini → DSH → 豆包 →（Codex 在线时）→ 全屏**；
  - 离线槽位降不透明度至 `0.48`（Codex 离线自动折叠），仍可点击查看/刷新窗口列表。
- **背板弧带精准贴合**：根据首尾卫星的精确屏幕角度动态计算 `trim(from:to:)`，消除视觉偏移。

### 2.3 动态避让与左右手适配

| 触发条件 | 弧形球行为 |
| --- | --- |
| 底部快捷工具栏（`showComposer`）展开 | 主球平滑上移至工具栏上方 `12pt`（或在展开弧形球时自动收起工具栏，二者互斥，推荐**互斥**以保大面积画布清晰） |
| 系统键盘弹出（`keyboardHeight > 0`） | 弧形球自动淡出收起并禁用热区，避免遮挡输入胶囊右侧按钮与桌面底部输入框；键盘收起后 180ms 平滑恢复 |
| 左手模式（新增偏好项 `orbHandedness: .right / .left`，默认 `.right`） | `.left` 时锚点移至左下角（`leading: 18`），扇形角度镜像为 `356° → 96°`（或 `-4° → 96°` 向右上展开），所有扇区命中公式自动对称 |
| 屏幕宽度安全夹紧 | `fanRadius = min(baseRadius, (container.width - 76) * 0.48)`，保证最左侧卫星球距屏边 `>= 14pt` |

---

## 三、底部滑切手势（Bottom Rail Swipe）交互规范

接通 Build 37 预留的 `swipeDragX` / `swipeNeighborSlot` 动画基础设施，实现与 iOS 底部 Home Indicator 一致的直觉横滑切窗：

### 3.1 触发热区（绝不抢画布手势）

- **专属滑切轨道**：置于底部输入胶囊组下方贴近底部安全区的 `28pt` 高度透明感应带（含居中一条 `36×4pt` 极淡白玻璃抓手条 `white@28%`），同时支持在**底部输入胶囊未处于文本编辑焦点时**水平快速轻扫（`abs(dx) > 1.8 * abs(dy)` 且 `abs(dx) > 18pt`）触发滑切。
- 顶部状态胶囊左右轻扫亦可作为备选，但主力单手热区是**底部滑切条**（拇指自然落点）。

### 3.2 物理动效与切槽判定

1. **跟手阶段（`onChanged`）**：
   - 根据 `dx < 0`（左滑，下一个槽位）或 `dx > 0`（右滑，上一个槽位）实时查询 `client.adjacentSlot(direction:)`，锁定 `swipeNeighborSlot`；
   - 若仅 1 个可切换槽位，施加 `0.25x` 橡皮筋阻尼，不切槽；
   - 当前画布同步平滑缩小至 `0.94x`、圆角过渡至 `36pt`，邻槽缓存快照（`slotSnapshots[neighbor]`）从侧边以 `18pt` 缝隙滑入；
   - 跨过提交阈值时触发一次 `.impact(weight: .light)` 触觉反馈。
2. **松手判定（`onEnded`）**：
   - **提交条件**：位移 `abs(dx) >= container.width * 0.28` **或** 预测终点速度 `abs(predictedEndTranslation.width) >= container.width * 0.42`；
   - **提交动画**：用 `spring(response: 0.26, dampingFraction: 0.88)` 将旧画布滑出、邻槽快照滑至中心 `x = 0`，同时发送 `client.selectSlot(neighbor, narrow: true)`；在首帧到达前继续以邻槽快照托底，零黑屏闪烁；
   - **取消回弹**：未达阈值时弹性回弹 `swipeDragX = 0`，不发网络指令。
3. **顶部灵动液滴联动**：切换完成后 `RemoteIslandDroplet` 弹出 `反重力 → Gemini`（0.85s 自动回吸）。

---

## 四、定格光幕对比（Ghost Compare）回归入口

将已写好的 `RemoteGhostCompareOverlay` 纳入单手可达工具路径，供 UI 验收/代码前后比对使用：

1. **触发入口**：
   - 在底部右侧快捷工具栏（`showComposer` 展开条）新增「定格对比」胶囊按钮（`rectangle.lefthalf.inset.filled.arrow.left`）：点击即把当前 `client.frameImage` 存为 `ghostSnapshot` 并开启光幕对比（默认分割线 `0.5`）；
   - 再次点击或点右上角「退出对比」清除 `ghostSnapshot`。
2. **手势互斥**：光幕对比激活期间，画布暂停点击/滚屏透传，所有拖动归光幕分割线独占，避免误点电脑窗口。

---

## 五、全工作台手势冲突裁决表

| 手势区域 | 手势类型 | 生效条件 | 胜出归属 | 互斥对象 |
| --- | --- | --- | --- | --- |
| 弧形球（54pt 锚点） | 轻点 / 按住拖动 | 键盘未弹出 | 弧形球展开 / 扇区甩选 | 自动收起快捷工具栏，屏蔽画布点击 |
| 底部滑切条（底边 28pt） | 水平拖动 | 未在文本编辑、未在光幕对比 | 邻槽滑切动画 + `selectSlot` | 屏蔽画布平移与系统返回 |
| 画布区域 | 双指捏合 | 非光幕对比、非弧形球展开 | 画面缩放（`1.0x–5.0x`，锚点跟随） | 暂停单指滚屏 |
| 画布区域 | 单指点击 | `controlEnabled && !orbExpanded && ghostSnapshot == nil` | 映射归一化坐标 `(nx, ny)` 发送 `click` | — |
| 画布区域 | 单指拖动（`zoom <= 1.01`） | `controlEnabled && lockedSlot != "full_screen"` | 纵向每 `28pt` 发送滚屏 `scroll` | `zoom > 1.01` 时归画布平移 `pan` |
| 光幕对比层 | 单指拖动 | `ghostSnapshot != nil` | 调整对比分割线 `splitRatio`（`0.06–0.94`） | 独占画布所有触控 |

---

## 六、对应派活工单

- `WO-04`：升级 `RemoteArcOrbSwitcher`（极角扇区盲操、背板弧精确贴合、左手镜像、键盘/工具栏互斥避让、完工角标）。
- `WO-05`：接通底部滑切手势（驱动 `swipeDragX`/`swipeNeighborSlot` 完整动画与切槽）并恢复「定格光幕对比」工具入口。
