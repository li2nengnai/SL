# SL 打包与灵动岛浮窗交付结果（Build 46 / b4b5352）

- 时间：2026-12-25 01:47 CST
- 仓库：`E:\AI\AI_Storage\01_Projects\跨Agent\SL`（分支 `main`）
- 目标构建 Commit：`b4b5352`（`b4b5352abadc69c9edb097b725f4fc8af8c7d40d`）
- 覆盖提交：`26b1597` / `d7f886b` / `b4b5352`
- 远程同步：已推送 `origin/main`

## 1. 本次包含改动

- `26b1597`：重做 `Panel` 原生 iOS 26 Liquid Glass API（`App/Glass.swift`、`App/Panel.swift`、`App/SL.swift`），并补充资料库深/浅色截图与玻璃回归门禁（`tools/sim.sh`、`tools/check_screens.py`）。
- `d7f886b`：重做 `RemoteArcOrbSwitcher` 液态玻璃圆弧轨道、贴边槽位与弹簧滑移（`App/RemoteOverlay.swift`）。
- `b4b5352`：以零 diff `CALayer` 表面与快速 ACK 渲染 SLF2 帧（`App/Remote.swift`）。
- **电脑浮窗灵动岛形态**（仓库外伴随端 `E:\SL-Desktop-Preview\companion\companion_ui.py`）：
  - 顶部置顶无边框圆角胶囊浮窗（折叠 `188×34` r=`17` ↔ 展开 `340×84` r=`24`），2x 超采样抗锯齿渲染（`render_dynamic_island_bg`）、多环呼吸状态点（只读绿/可控蓝）、矢量展开箭头、弹簧物理平滑展开/收起、展开态 3 枚胶囊动作钮（开启操控/切回只读、控制台、断开）。
  - 补修首次挂载 `deiconify` 后立即刷新 `update_idletasks` + Win32 `SetWindowRgn` 圆角裁切（防止初始折叠态出现直角毛边），以及点击「控制台」时的前台置顶聚焦恢复。
  - 预览图：`E:\SL-Desktop-Preview\companion\ui-preview\island-states.png`。

## 2. GitHub Actions 构建结果

- Workflow：`SL iPhone`（`.github/workflows/iphone.yml`）
- Run ID：`51631584087`（Build `46`，`b4b5352`）
- Run URL：https://github.com/li2nengnai/SL/actions/runs/51631584087
- Runner：`macos-26`
- 结论：`success`
- 模拟器核对（`iPhone 15 Pro (FDFCEBBD-30C6-4729-8D41-856A9472C6B1)`）：
  - `checks.txt`：`Practice, mistakes, FSRS, exam, 500-point sections, disk persistence, ZSB import, recovery, layout and remote protocol OK`
  - `screens.txt`：14 张 `1179×2556` 截图全部通过；`Cloud motion MAD (home vs cloud): 12.55`；`panel-options-dark.png` `card(std=25.6) gap(std=5.9)`、`panel-library-dark.png` `card(std=25.4) gap(std=5.9)`、`panel-spaces-dark.png` `card(std=19.8) gap(std=10.3)` 通过玻璃门禁。
  - `ui.txt`：`Test Case '-[SLUITests.SLUITests testSpaceAndStudy]' passed (146.697 seconds).`

## 3. IPA 产物与桌面目录核验

- 交付目录：`C:\Users\Administrator\Desktop\SL-b4b5352`
- IPA 路径：`C:\Users\Administrator\Desktop\SL-b4b5352\SL-iphone\SL-ios-unsigned.ipa`
- SHA-256 文件：`C:\Users\Administrator\Desktop\SL-b4b5352\SL-iphone\SL-ios-unsigned.ipa.sha256`
- 模拟器核对产物：`C:\Users\Administrator\Desktop\SL-b4b5352\SL-checks`（14 张截图 + 4 份日志）
- 字节数：`5697120` bytes
- SHA-256：`f1d06533e3826f1f584ca1601abcb05e3830749817e5546579c5f23837111877`
- 校验输出（`python tools/check_ipa.py`）：
  - `Native iPhoneOS arm64, unsigned 1.0.0 46 [4, 350, 216, 87]`
  - `Verified C:\Users\Administrator\Desktop\SL-b4b5352\SL-iphone\SL-ios-unsigned.ipa 5697120 bytes f1d06533e3826f1f584ca1601abcb05e3830749817e5546579c5f23837111877`
- `tools/check_ipa.py`、`Get-FileHash -Algorithm SHA256`、`.sha256` 文件三方一致。

## 4. 实测与未测项

- 实测项：`E:\SL-Desktop-Preview\companion` 全部 29 项单元测试（含 `test_dynamic_island_render_and_expand_collapse`）通过；GitHub Actions `macos-26` Build 46 构建、14 屏玻璃回归门禁、`SL_VALIDATE` 与 `SLUITests` 通过；本地 IPA 字节数与 SHA-256 三方核验通过。
- 未测项：真机签名安装、真实 Windows 桌面连接手机后的灵动岛肉眼联调（当前 47831 伴随服务进程未常驻运行，未擅自拉起桌面窗）。
