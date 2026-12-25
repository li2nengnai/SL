# SL 工作室（纯文字 2D 活体舞台）Codex 交接施工单

## 0. 本交付包文件清单
- `SLStudioScene.swift`：已写好的 120Hz 原生 `SpriteKit` 舞台、`StudioCharacterSkin` 热替换皮肤协议、`SLStudioStageView` SwiftUI 封装。
- `assets/studio_bg.png`：1344×756 无人物纯空房舞台背景（版 A 三区布局 + 版 C 极简黑白纸感）。
- `assets/sprites/*.png`：5 只角色各 5 帧共 25 张 `384×384` 去绿边透明 PNG（已脚底居中距底边 14px 对齐）：
  - `muse_{idle, walk_l, walk_r, work, messy}.png`（熬夜总监·柴犬）
  - `antigravity_{idle, walk_l, walk_r, work, messy}.png`（反重力·委屈妙脆角猫）
  - `dsh_{idle, walk_l, walk_r, work, messy}.png`（毒舌审校·长耳狗）
  - `doubao_{idle, walk_l, walk_r, nap, messy}.png`（软萌摸鱼·包子头奶茶狗）
  - `codex_{idle, walk_l, walk_r, work, messy}.png`（咖啡续命·大头狗）
- `import_to_xcassets.py`：一键将全部 26 张 PNG 生成标准 Xcode `.imageset` 并写入 `Assets.xcassets/Studio/` 的辅助脚本。

## 1. 施工步骤（按顺序执行）

### Step 1：导入素材与源码
1. 运行脚本把 26 张 PNG 导入 iOS 主工程的 `Assets.xcassets`：
   ```bash
   python3 import_to_xcassets.py <路径>/Assets.xcassets
   ```
2. 将 `SLStudioScene.swift` 放入 iOS 源码目录（如 `App/Studio/SLStudioScene.swift`）并加入主 App Target（若项目使用 `xcodegen` / `project.yml`，同步确认收录）。

### Step 2：用“SL 工作室”替换原远程视频画面板块
- 顶部：`SLStudioStageView(selectedAgent:agentStates:onInteract:)`（16:9 原生 120Hz 舞台）。
- 下方：原生纯文字对话/日志流（按 `selectedAgent` 自动切换频道）。
- 通信：改为复用手机—电脑 WSS 通道同步纯文字消息与各 Agent 状态事件，映射到 `[StudioAgentID: StudioAgentWorkState]`（`.idle` / `.thinking(summary:)` / `.streaming(summary:)` / `.resting` / `.overworked(summary:)`），不再拉取远程视频帧。

### Step 3：接入全场景可交互热区回调（`onInteract`）
`SLStudioScene` 已内置校准好的归一化热区与轻触感反馈，只需接入以下 SwiftUI 行为：
- `.whiteboard`（左墙白板）→ 弹出 **Muse 任务看板 / 派单状态 Sheet**。
- `.computer(agentID)`（左 `codex` / 中 `antigravity` / 右 `dsh` 电脑）→ 切换或展开该 Agent 的实时纯文字终端输出 / 代码变更日志视图。
- `.agent(agentID)`（点击任意角色）→ 同步 `selectedAgent`，切换下方纯文字对话频道。
- `.coffeeMachine`（右下咖啡机）→ 触发一次全员在线状态刷新（场景内部已自动清除全员 `messy` 并弹出 `☕ 满血!`）。
- `.beanbag`（右下懒人沙发）→ 场景内部已自动让空闲的豆包过去躺平 `zZz`，可按需补充静音/休眠状态同步。

### Step 4：保持“后期热替换形象”接口完好
- 保留 `StudioCharacterSkin` 与 `StudioSkinLoader`（优先读取 `Documents/StudioSkins/<name>.png`，无覆盖时回退 `Assets.xcassets`）。
- 如需在设置页提供“刷新自定义皮肤”按钮，调用 `scene.reloadSkins()` 即可。

### Step 5：加一个临时调试开关方便真机验收
- 在调试/设置面板留两个临时按钮：
  - **模拟加班潦草**：调用 `scene.triggerOverworkDemo()`（验证五只全员变 `*_messy` 崩坏抖动）。
  - **一键咖啡回血**：调用 `scene.triggerCoffeeRefresh()`（验证恢复满血状态）。

## 2. 项目严格红线（禁止违反）
1. **原生 iOS 26 Liquid Glass**：交互外壳严格使用 untinted `.glassEffect(.regular.interactive(), in:)` 与 `GlassEffectContainer`；禁止 `slateTint` / `homeTint`，禁止 `.sheet` 内玻璃叠玻璃抖动，禁止 `1pt` 黑边。
2. **Gemini 桌面端红线**：`manual_only: true`，禁止注入、抓取或自动化操作 Gemini 桌面端。
3. **不修改代理全局模式**：如涉及香港阿里云 ECS WSS 联调，保持电脑端代理规则模式（仅将 HK ECS IP 走 `DIRECT`）。
