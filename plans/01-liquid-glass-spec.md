# 01 · SL 液态玻璃体系规范（材质分层 / 深浅色 / 验收截图标准）

> **适用范围**：SL 全量 iOS 界面（首页、编辑态、Sheet 弹层、工具编辑页、学习空间 12 页、远程工作台、灵动岛与小组件）。
>
> **参考基线**：Build 37（`64b092f`），`App/Glass.swift`、`App/SL.swift`、`App/Panel.swift`、`App/Remote.swift`、`App/Study.swift`。

---

## 一、设计原则与核心红线

SL 的视觉定位是 **「暖白与黑白云海之上的原生轻盈空间」**，借鉴 Sharkode 的留白与清晰层级，但坚持 SL 独立辨识度：

1. **玻璃只承载控制面与悬浮容器，绝不吞没阅读正文**：首页浮动组件、顶栏按钮、底部副按钮、Sheet 分组卡片、远控 HUD 属于控制/导航面，使用液态玻璃；学习页题干/解析/公式/卡面属于长时间阅读面，坚持暖纸实底（`Color.paper` + 系统分组底色），禁止强行套玻璃。
2. **主动作永不玻璃化**：首页底部「主按钮（`main-action`）」与学习页 `MainButton` 保持高对比实心胶囊（浅色墨黑底白字 / 深色暖白底黑字），确保单手一瞥就能锁定唯一主焦点。
3. **清透壳优先，杜绝灰雾压暗云海**：Sheet 弹层壳体（`PanelSheetBackground`）在正常透明度模式下必须使用 `Color.clear` + 顶角微镜面高光边（`UnevenRoundedRectangle` 32pt），禁止再叠加 `.regularMaterial` 或不透明灰底遮盖底层云海（Build 36 已验证该做法会破坏深色玻璃观感）。
4. **原生优先，降级有据**：在 Xcode 26 / iOS 26（`#if compiler(>=6.2)` + `#available(iOS 26.0, *)`）统一调用系统原生 `glassEffect` 与 `GlassEffectContainer`；iOS 17–25 回退 `.ultraThinMaterial` + 语义化镜面边线；开启系统「降低透明度（`accessibilityReduceTransparency`）」时切换为高对比暖白/冷灰实色令牌，不留残缺半透明。

---

## 二、四层材质模型与 `SLGlassStyle` 语义重构

Build 37 中 `App/Glass.swift` 的 `.home` / `.homeThin` / `.remote` 在 iOS 26 下都映射为 `.regular`，缺少层次区分。下一阶段收敛为 **4 个语义化样式 Token**：

| 样式枚举 | 语义定位 | iOS 26 原生映射 | iOS 17–25 回退 | 降低透明度实色回退（浅色 / 深色） | 典型使用位置 |
| --- | --- | --- | --- | --- | --- |
| `.surface`（替代原 `.home`） | 标准玻璃容器（Sheet 分组卡、编辑栏、顶栏圆钮、资料库圆钮） | `.regular`（可交互控件加 `.interactive()`） | `.ultraThinMaterial` + 1pt 顶亮渐隐边 | `#F3F1EC` / `#242629`，描边 `#0F1722@12%` / `#FFFFFF@14%` | `Panel.glassCard`、`Home.header` 按钮、`Home.footer` 副按钮 |
| `.tile`（替代原 `.homeThin`） | 桌面可摆组件（小/中/大 Pin 卡片） | `.regular.interactive()` + 微弱暖/冷色调平衡（保持云海透出） | `.ultraThinMaterial` + 0.75pt 细边 | `#F6F4EF` / `#20242A`，描边 `10%` | `PinFace`（非照片类卡片） |
| `.hudClear`（替代原 `.clear`） | 强透视悬浮件（视频画面之上不挡内容的 HUD/胶囊） | `.clear`（交互态加 `.interactive()`） | `.ultraThinMaterial` + 暗景 28% 白边 | `#161E28`（深海蓝黑），描边 `#C4D6E8@18%` | 远控顶栏胶囊、`RemoteIslandDroplet`、快捷按键条、光幕手柄 |
| `.hudControl`（替代原 `.remote`） | 远控强操作件（弧形球锚点、卫星球、底部输入胶囊、扫码提示） | `.regular.interactive()`（深色上下文下具更强折射边缘） | `.thinMaterial` + 32% 冷白高光边 | `#161E28` / `#1D2733`，描边 `#C4D6E8@24%` | `RemoteArcOrbSwitcher`、底部输入胶囊、剪贴板液滴、扫码顶/底提示 |

### 容器间距（`SLGlassGroup` / `GlassEffectContainer`）规范

- **组内融合（允许微融合）**：`spacing: 8–14`（例如首页顶栏双圆钮 `8pt`、底部主副区 `12pt`、Panel 卡片间距 `14pt`、底部输入胶囊与左右按钮 `8pt`）。
- **严格独立（禁止粘连成毛毛虫）**：`spacing: 2` 且卫星间距 `>= 16pt`（如 `RemoteArcOrbSwitcher` 展开后的卫星球）；背景弧形轨道必须放在 `SLGlassGroup` 外部。

---

## 三、全 App 逐页材质与深浅色矩阵

| 页面 / 场景 | 代码位置 | L0 背景层 | L1/L2 内容与控件层 | 深浅色行为 | Build 37 缺口与改造点 |
| --- | --- | --- | --- | --- | --- |
| **首页（正常态）** | `App/SL.swift`, `App/Cloud.swift` | `Sky` 暖白 `#FAF8F4` + `Cloud.mp4` + 底部/深色渐变压暗 | 顶栏圆钮 `.surface`、Pin 卡片 `.tile`、继续胶囊 `.surface`、资料库圆钮 `.surface`、主按钮实心高对比 | 跟随 `appearance`（自动/浅/深） | 保持现状；将 `PinFace` 照片卡描边统一为 token |
| **首页（布置桌面编辑态）** | `App/SL.swift` (`EditingPinCard`) | `Sky` + 22pt 间距点阵栅格（`primary@16%`） | 顶栏取消/完成 `.surface`、底部提示胶囊 `.surface`、角标移除/缩放改为带统一高光描边的微玻璃/高对比实色徽章 | 跟随全局 | `EditingPinCard` 角标色值抽入 `Glass.swift` token，避免硬编码散落 |
| **Panel 弹层（全部空间 / 空间设置 / 资料库 / 最近 / 添加 / 主按钮）** | `App/Panel.swift` | `PanelSheetBackground`（清透 `Color.clear` + 32pt 顶角细高光边） | `SLGlassGroup(spacing: 14)` + `glassCard`（圆角 `22pt`，`.surface`）；行分隔线深 `white@10%` / 浅 `black@7%`；组标题 `primary@68%` | 跟随全局；深色严禁叠加黑幕 | Build 37 已恢复；补齐搜索框在清透壳上的可读性验证 |
| **工具编辑器 & 函数实验室** | `App/Tools.swift` (`ToolEditor`, `GraphLab`) | 随手记/表单阅读输入需要稳重底色；弹窗圆角统一 `32pt` | 随手记保持清爽纸面底色（防文字与云海冲突）；函数实验室画布保持不透明高对比卡片，工具条可采用原生导航栏玻璃 | 跟随全局 | `App/SL.swift` 与 `App/Panel.swift` 弹出 `ToolEditor` / `GraphLab` 时统一补齐 `presentationCornerRadius(32)` |
| **远程入口 / 等待 / 锁定 / 失败页** | `App/Remote.swift` (`statusCardView`) | 暖白 `#FAF9F6`（浅） / 深蓝灰 `#111720`（深） | 图标底框保留柔和色块，诊断展开框与次级按钮采用 `.surface` 胶囊；主动作保持高对比实心胶囊 | 跟随全局 | `showDualAddressSheet` 统一 `presentationCornerRadius(32)` 与 `PanelSheetBackground` + `glassCard` 风格（与空间设置一致） |
| **远程扫码页** | `App/Remote.swift` (`scannerView`) | 相机取景流（锁定深色） | 顶部取消按钮与底部提示胶囊使用 `.hudControl` | 强制 `.dark` | 保持现状，校验刘海/灵动岛安全区余量 |
| **远程实时工作台** | `App/Remote.swift` (`workbenchView`), `App/RemoteOverlay.swift` | 深幕 `#0B1016` + 桌面实时流 | 顶栏状态胶囊 `.hudClear`；动态岛液滴 `.hudClear`；弧形球与底部输入胶囊 `.hudControl`；快捷按键条 `.hudClear` | 强制 `.dark` | 消除底部双输入栏；顶栏补充线路徽标（LAN/HK）并保持动态字号截断安全 |
| **学习空间 12 页** | `App/Study.swift`, `Practice.swift`, `Cards.swift`, `Exams.swift`, `StudyTools.swift` | `Color.paper`（浅 `#FAF9F6` / 深 `#161616`） | 题面/选项卡/背卡/模考卡保持 `.secondarySystemGroupedBackground`（**禁止玻璃化**）；顶部 `SubjectMenu` 与悬浮控制可保留轻材质或系统导航栏玻璃 | 跟随全局 | 明文写入规范：学习正文严禁叠加云海或液态玻璃，防止 KaTeX 公式与长文可读性/功耗退化 |
| **灵动岛 & 桌面小组件** | `SLWidget/SLWidgetBundle.swift` | 系统灵动岛黑底 / 锁屏清透 `.activityBackgroundTint(.clear)` / 小组件 `.containerBackground(.clear, for: .widget)` | 强调色仅用克制双色：查看/可控 `#7E9BB5`，等待/锁定 `#C4A46C`，完工/在线圆点 `#34C759` | 遵循系统 Widget / Lock Screen 渲染 | 锁屏与主屏小组件兼容 iOS 26 Clear/Tinted 模式（补齐 `.widgetAccentable()` 一致性） |

---

## 四、深浅色对比度与无障碍刚性指标

1. **正文与控件对比度**：
   - 正常文字与图标：浅色与深色模式下均 `>= 4.5:1`；小号次级标签（如组标题、RTT 数值）`>= 3.0:1`。
   - 首页云海底部在浅色模式下已有 `.black.opacity(0.14)` 托底渐变，保证底部「继续」胶囊和资料库按钮在亮云滚过时边缘依然清晰。
2. **减弱透明度（Reduce Transparency）**：
   - `SLGlassModifier` 与 `PanelSheetBackground` 必须双双响应 `accessibilityReduceTransparency`，切换到非透明令牌色，禁止出现字浮在云海或透明背景上无法辨认的情况。
3. **减弱动态效果（Reduce Motion）**：
   - 云海自动切回 `Still.jpg`；编辑态抖动关闭；弧形球、滑切、液滴改用纯 `.opacity` 过渡。
4. **触控与动态字号**：
   - 所有可点击控件热区 `>= 44×44 pt`（图标可视尺寸可为 `26–36pt`，通过外框 `.frame(minWidth: 44, minHeight: 44)` 保证）。
   - 远控顶/底 HUD 限制 `.dynamicTypeSize(...DynamicTypeSize.accessibility1)` 防止溢出画布；首页与学习正文支持全档 Dynamic Type。

---

## 五、验收截图标准与防退化门禁（CI + 人工双验收）

### 5.1 扩展 `tools/sim.sh` 模拟器截图矩阵（目标 18 张）

在 `iPhone 15 Pro`（393×852pt）模拟器上，通过轻量 Debug 环境变量（仅 `#if DEBUG && targetEnvironment(simulator)` 编译，零侵入 Release 包）自动产出以下标准截图至 `build/checks/`：

| 分组 | 截图文件名 | 场景与外观 | 关键核验点 |
| --- | --- | --- | --- |
| 首页与云海 | `01-home-light.png` / `02-home-cloud.png` / `03-home-dark.png` | 日常浅色、1s 后云海位移、深色 | 空间名/日期清晰、云海确实移动、主按钮实心高对比、底部安全区无裁切 |
| 首页编辑态 | `04-edit-light.png` / `05-edit-dark.png` | 布置桌面态（浅/深） | 点阵栅格可见、取消/完成玻璃胶囊清晰、角标 `-` 与缩放按钮不裁切且不遮挡文字 |
| Panel 液态玻璃三页 | `06-panel-spaces-light.png` / `07-panel-spaces-dark.png` | 全部空间 Sheet（浅/深） | 32pt 圆角清透壳透出云海、玻璃分组卡清晰、**深色无灰黑蒙版压暗** |
| Panel 空间设置 | `08-panel-options-light.png` / `09-panel-options-dark.png` | 空间设置 Sheet（浅/深） | 3 组 `glassCard` 层次分明、Picker/Toggle 对齐、无实心灰块退化 |
| Panel 资料库 | `10-panel-library-light.png` / `11-panel-library-dark.png` | 资料库 Sheet（浅/深） | 搜索框、新建菜单行、`+`/编辑按钮 44pt 间距无拥挤 |
| 远程静态与模拟工作台 | `12-remote-entry-light.png` / `13-remote-entry-dark.png` | 远程入口页（浅/深） | 主按钮/双地址设置/忘记电脑层级清晰 |
| 远程工作台（Debug 模拟帧） | `14-remote-workbench.png` / `15-remote-orb-expanded.png` | 注入静态演示帧 + 弧形球展开 | 顶栏胶囊/底栏单输入胶囊/剪贴板液滴不重叠；卫星球彼此独立无粘连 |
| 无障碍回退 | `16-panel-reduce-trans-dark.png` / `17-home-ax1-light.png` | 开启降低透明度（深色 Panel）、AX1 大字号首页 | 实色回退对比度达标；大字号下标题与按钮无截断重叠 |
| 学习空间基线 | `practice.png` / `cards.png` / `exam.png` / `knowledge.png` | 保留既有 4 张学习截图 | 暖纸阅读面零玻璃污染、KaTeX 公式无截断 |

### 5.2 自动化像素防退化校验（`tools/check_screens.py`，新增）

为防止 Build 36 “Panel 退化为不透明实心卡” 的事故重演，在 `sim.sh` 末尾新增轻量 Python 图像校验脚本（只依赖标准库或 Pillow，输出报告不替代人工审阅但能秒拦截硬退化）：

1. **尺寸与非黑屏检查**：全部截图分辨率须为 `1179×2556`（iPhone 15 Pro @3x），且中心区域非纯黑/纯白单色。
2. **云海动效差分检查**：`01-home-light.png` 与 `02-home-cloud.png` 的画布中部像素平均绝对差 `> 0.8`（确认视频真实播放）。
3. **Panel 深色透云防退化检查**：对比 `03-home-dark.png` 与 `07-panel-spaces-dark.png` 的 Sheet 背景间隙区（卡片之间/顶部圆角外侧），验证像素方差与亮暗梯度未退化为均匀纯灰块（防止误加不透明幕布或实心 `Form`）。
4. **真机必测补充清单**（CI 无法替代）：
   - iOS 26 真机上肉眼核验原生 `glassEffect` 实时折射边缘与交互按压波纹（模拟器与真机 Shader 存在差异）；
   - 连续观看云海 + 打开/关闭 Panel 5 分钟，观察机身温度与帧率；
   - 真机「设置 → 辅助功能 → 显示与文字大小 → 降低透明度」实测切回实色令牌。

---

## 六、对应派活工单

- `WO-01`：重构 `App/Glass.swift` 四级语义 Token 与 `EditingPinCard` 统一引用。
- `WO-02`：补齐 `ToolEditor`、`GraphLab`、`RemoteView` 双地址弹层的 32pt 弹层壳与玻璃一致性。
- `WO-03`：扩展 `tools/sim.sh`（Debug 场景直达钩子）与新增 `tools/check_screens.py` 18+ 截图与防退化门禁。
