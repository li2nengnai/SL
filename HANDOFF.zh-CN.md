# SL 项目交接提示词

## 最新接手点 · Build 31 后的本地远程候选

请壁炉从本机 `E:\AI\AI_Storage\01_Projects\跨Agent\SL\.local\SL-remote-window-input` 接续，分支 `codex/sl-remote-window-input`。基线 4e432eb，桌面旧包内为 1.0.0 Build 31。输入 318defb，画面 e80f387，新安装日常默认卡片 2c2f58e，异常提示 2e0d6e2。本轮只在本地提交，未推送、打包、发版或更新正在运行的服务。不要把旧包当成验收结果。

先读[本轮联调与验证](DEVELOPMENT.zh-CN.md#本轮联调与验证)。需要新原生包和配套的 Windows 端。确认免费且获得后续构建授权后，由壁炉按下方原有流程做私有候选构建、模拟器验证、验包并按版本命名留到 Windows 桌面。本次没有手机传送或服务部署授权。不要动 main、常驻服务、私网、配对或个人数据。

## 历史接手点 · Build 26 已发送，待本人真机验收

工作树 `.local/SL-space-polish`，分支 `antigravity/sl-remote-inline-polish`。远程改动 `455159c`，构建提交 `1e8198a`，[私有构建 50519660876](https://github.com/li2nengnai/SL/actions/runs/50519660876)。App 和 Widget 均为 1.0.0 Build 26，模拟器 18/18。已通过 Taildrop 传送 `SL-Build26-v1.0.0-远程界面优化-20261220-0205.ipa`，手机收件、签装和真机结果待确认。尚未合入 main。保留 Build 25 和原 18756 配对与常驻服务。

下次用户说「正常 IPA 发来」直接按 [AGENTS.md](AGENTS.md) 和[开发指南](DEVELOPMENT.zh-CN.md#ipa-交付流程)执行。后续仅改交付规则和交接文档时不要重打 Build 26。

## 历史接手点 · Build 25 之后的远程界面候选

在 `.local/SL-space-polish` 的 `antigravity/sl-remote-inline-polish` 分支继续。基线 `3cad669` 的功能与真机 Build 25（`6bef63d`）相同。界面候选 `455159c` 仅在本地，未推送、未合入、未生成新 IPA。切勿把 Build 25 的 18 项模拟器结果当成本次验收。

先读开发指南顶部。保留当前主屏幕原地展开、切后台保持、18756 常驻服务和已有配对。实况点顶部标题换源，底栏切换操控、单次右键、滚轮、键盘、缩放和横屏。全屏向系统请求横屏，仅此窗口生效。下一步需用 Xcode 验证编译、横竖屏进退和键盘，再在开启「按钮形状」的 iPhone 15 Pro 上验收。不要启动第二份服务或让用户重新配对。

## 历史接手点 · Build 25 已真机跑通，待重构远程页面视觉与操作逻辑

- **工作树与分支**：`E:\AI\AI_Storage\01_Projects\跨Agent\SL\.local\SL-space-polish`，分支 `antigravity/sl-remote-inline-polish`（基于 `codex/sl-window-picker` 的 `6258ab6`，已推至私有仓库 `li2nengnai/SL`，未合 `main`，未打 tag/Release）。
- **最新功能提交**：`6bef63ddf4b1415abe771a7ab23697612ae46452`（[Run 50502463541](https://github.com/li2nengnai/SL/actions/runs/50502463541) Build 25，arm64 构建 + iPhone 15 Pro 模拟器 18/18 UI 测试 + `check_ipa.py` + `sl_device.prepare` 全部通过；IPA 已放桌面 `SL-Build25-b2ca8fe3012d.ipa` 并 Taildrop 推往 iPhone，历史归档在 `build/run-50502463541`）。
- **用户真机实测反馈（本轮优先任务）**：用户（iPhone 15 Pro，**iOS 27.3**，系统开启「按钮形状」辅助功能）已装机并跑通真机 Tailscale 直连 + TLS 1.3 + 18756 出图，但反馈 **「现在页面怪怪的，不太符合操作逻辑，并且也不好看」**，希望 Codex 重新梳理适配并修复。
- **Codex 重点排查与重构建议**：
  1. **收束过度堆叠的远程页 UI**：`App/SLPrivateRemotePanel.swift` 经多轮叠加（`a2301a6` → `e54deee` → `ef76baa` → `6bef63d`）已膨胀，实况态同时堆了顶部双胶囊、状态行、缩放条、操控药丸栏、键盘输入栏与底部提示，视觉繁杂，需回归简洁克制的原生 iOS 布局与留白（可对照基线 `6258ab6`）。
  2. **修复液态玻璃叠加与 iOS 27.3「按钮形状」发怪**：部分按钮在 `.background(Color.primary/Color.sea)` 上又套了 `.slGlass(..., interactive: true)` 产生双层底色/边框；在 iOS 27.3 开启「按钮形状」下需统一原生控件质感，避免方框套圆框与视觉割裂。
  3. **重做全屏与远程操控交互逻辑**：当前 `SLRemoteLandscapeCover` 用 `rotationEffect(.degrees(90))` 模拟横屏（因 `project.yml` 仅配竖屏），键盘方向、安全区/灵动岛与单指点击/双击/缩放拖动/右键/滚轮的交互不够顺手自然；建议重新设计直观的画布占比、真横屏或更顺手的单手操控模型，并精简无用控件。
  4. **保留用户已确认的体验底线**：切后台时**不要关闭**「选择窗口」「我的电脑」「核对电脑」或当前远程画面（`ef76baa` 已改且 `Tests/SLExperienceUITests.swift` 已同步更新）；保留「查看主屏幕」原地展开与原生 `Slider` 缩放思路（按更好看的方式整合）。
  5. **本机常驻服务现状（勿提交入库，勿泄露 IP/私钥）**：
     - `18756` 远程查看与操控守护进程在 `.local/SL-remote-view-creds/sl_remote_daemon.py`，已通过 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run\SL-RemoteView-Daemon` 以 `pythonw.exe` 后台静默自启并运行中，支持 `sl.remote.view.v1`（主屏 DXGI/GDI）与 `sl.remote.windows.v1`（实时窗口列表）及 `tap`/`double`/`context`/`wheel`/`key`/`text` 控制指令，复用手机 Keychain 现有独立配对（不改证书/协议则手机覆盖装新包无需重配）。
     - 原 `18754` R3 电脑更新常驻服务（`E:\SL-Resident-RealCandidate-20261219-baa45ed6\SLLoginEntry.ps1`）未修改，但因原 `HKCU\Run` 键缺失当前未监听（`unverified login value`）。用户明确反感零散 `.bat`，要求更新与远程服务都常开长时效。
- **保护边界不变**：不改 `main`、不强推、不改受保护文件（`Media/`、`Engine/`、`ExperienceUpdates/`、`Release/`、`App/Cloud.swift`、`App/Learning.swift`、`App/SLBridge*`、`App/SLPrivateRemotePair.swift`、`project.yml` 版本号 8），不上传任何私钥、设备地址或用户备份。回退参考基线 `6258ab6`。

## 历史接手点 · 主屏幕原地查看与界面精修（已归入上方最新状态）

当前工作树为正式根目录下的 `.local/SL-space-polish`，本地分支 `antigravity/sl-remote-inline-polish`（基于 `codex/sl-window-picker` 基线 `6258ab6`）。已实现原生 SwiftUI 与 Windows 预览的「查看主屏幕」原地替换点阵区域（从首页组件展开沿用同一面板，连接中/失败/重试原位显示，断开回待机），并统一远程页、底部面板、首页、资料库、设置与随手记细节。本机打开 `build/SL-Preview/index.html`（加 `#remote` 直达远程页）即可体验。

## 上一接手点 · 远程界面与首页展开

给反重力的完整提示词见 [ANTIGRAVITY.zh-CN.md](ANTIGRAVITY.zh-CN.md)。请在正式根目录下的 `.local/SL-space-polish` 工作，分支 `codex/sl-window-picker`，界面提交 `93687cf`。本机打开 `build/SL-Preview/index.html`，加 `#remote` 可直达远程合成演示。不要从根目录 main 或旧 18751 接续。本轮只有 Windows 预览和本地检查，未编译、未合入、未生成新 IPA。

## 当前接手点 · 目录与单窗候选

正式根目录的 .local/SL-space-polish 现检出 codex/sl-window-picker。8892d5f 在 codex/sl-space-polish 撤下函数实验室，恢复旧主按钮，资料库分层，搜索仍跨目录。f8b9e38 在此基础上加入独立的原生单窗口查看候选。只取资料库更新可直接从 8892d5f 新建工作树。

请读[单窗口说明](Docs/SL-Private-Remote-Viewing.zh-CN.md)。本轮 Windows 交互预览在 build/SL-Preview/index.html，窗口列表和画面全是合成示例。实际单窗采集用独立测试窗口验证。没有启用真实共享，不更改原服务、凭据或 Tailscale。用户没有授权本轮启用连接或升级权限。原生候选尚未编译、合入、打包或装机。

## 上轮接手点（2026-12-19）

当前工作树为正式根目录下的 `.local/SL-space-polish`，本地分支 `codex/sl-space-polish`。先看此处的 git status 和 git log，再读[开发指南](DEVELOPMENT.zh-CN.md)。主工程仍由工作树内的 project.yml 定义。正式根目录 main 和其他人的工作树保持原样。

基线是本地 integration/sl-private-remote-view-r2-20261219 的 2ddd685，包含原生远程只读候选。保留其页面、授权边界与合成演示。1559230 处理桌面占位与写入，adba9b5 调整设置和搜索，1b25c2c 隔离原生画布刷新，722bbf8 调整手势、随手记及函数实验室。均未合入 main，未上传、编译或签装。手机仍以已确认的 Build 8 为准。

Windows 本轮预览在 build/SL-Preview/index.html。原 18751 继续读取正式根目录。已有布局保留，空桌面不能重新填默认组件。下一步是 Apple 隔离模拟器测试和本人真机验收。没有免费额度证据时不触发私库构建。

## 浏览器远控旧交接（仅供追溯）

请在 `E:\AI\AI_Storage\01_Projects\跨Agent\SL\.local\SL-device-link` 的 `codex/sl-device-link` 继续，先检查 `git status -sb` 和 `git log -3 --oneline`。正式根目录 main 保持原样。不要推送、打包、发版或更改配对、学习数据、云海。原 iPhone 是 iOS 26.7.1，已装 Build 8，原配对更新和 Taildrop 收件均由用户确认。远控走浏览器，内置资料库入口尚未经过 Xcode 编译。

1. `4cd83ce` 加入 Windows 共享窗口和手机触控页。`0255c14` 改用 DXGI，保留 GDI 回退，增加跟手指针、提前降画质和慢网排队限制。桌面「SL 远程电脑」于 16:17 重启到该版，最近一次检查为原手机直连。重开会中断连接并恢复只读，先让用户知情。手机端只改 `tools/sl_remote.html` 时直接刷新即可。两端连接 Tailscale，电脑开启共享并由本人勾选允许操控。
2. 用户确认勾选后能操作，DXGI 版明显顺了，仍见 500–600 ms 回执和闪屏。同期网络探测约 39–103 ms，二者口径不同。不要把采集或网络耗时当成真机端到端延迟。24 项 Python 测试和桌面窗口回环通过。没有运行新 IPA。
3. 最新网页改成离屏解码，完整帧绘入同一画布。状态栏分列画面回执与手机解码，静止时不显示旧读数。新增放大、还原和拖动查看。请先让用户刷新原网页，确认闪屏是否消失、放大和点按是否准确，并记录连续滚动时回执与解码各是多少。真机反馈前保留未验收状态。若仍慢，优先查连续传输带宽、画质来回切换和待确认帧，区分网络、解码与实际手感。外网切换未单独验证。
4. 测试方法见开发指南。本机运行 Python 测试时设置 `SL_TEST_OPENSSL` 指向本机 Git 的 OpenSSL 3。忽略目录 `build/remote_preview.py` 可用合成图回环测手机尺寸浏览器，`build/remote_window_check.py` 验证隔离窗口启停。勿发送或记录用户的桌面图像、设备地址、身份或签名。停用只需关闭共享窗口。

## 当前私有开发分支

远程电脑入口在同一工作树的 `tools/sl_remote_window.py`。本人电脑上打开「SL 远程电脑」，手动开启共享。Build 8 可扫码打开或收藏私网链接。资料库内置入口只在后续源码中。共享使用独立端口，关闭窗口即停止。操作与验收见[开发指南](DEVELOPMENT.zh-CN.md)。

本机在正式目录下的 `.local/SL-device-link` 使用独立工作树 `codex/sl-device-link`。该分支从远端 main 的 `0bef3d47` 接入了 `0d890209` 的应用、Widget、测试和验包逻辑，保留原电脑配对、学习记录路径和云海。没有引入一次性标签触发规则。下文的内测 4 和未配对说明仅描述早期基线。

用户已在原 iPhone 安装 Build 8，并确认「从电脑更新」成功。桌面「SL 开发助手」可独立检查连接和发送私有 IPA。断线重试属于后续源码，手机上的 Build 8 没有这项改动。详见[开发指南](DEVELOPMENT.zh-CN.md)。未经本人确认，不发包、不推送、不触发新构建、不改 main。

请接手我的个人项目 SL。你可以独立判断、设计和实现。先了解已有成果，依据我这次提出的目标继续开发。下面的方向用于帮助你理解产品，不需要一次做完。

## 先认准工作位置

本机唯一的 SL 开发根目录是 `E:\AI\AI_Storage\01_Projects\跨Agent\SL`。这里直接包含 Git 仓库、SwiftUI 工程和构建脚本。以后从这个目录打开项目、修改文件、运行命令、打包和交接。即使聊天或终端当前打开的是旧 Zsb，也先切换到 SL。

私有仓库为 [li2nengnai/SL](https://github.com/li2nengnai/SL)。其他机器可以使用已授权的独立克隆。只有交接压缩包时，解压后进入含 `project.yml`、`App/SL.swift` 的那一层。压缩包不含 Git 历史，发布前请回到已验证的私有仓库。

在本机 PowerShell 7 执行以下命令。

```powershell
Set-Location -LiteralPath 'E:\AI\AI_Storage\01_Projects\跨Agent\SL'
git rev-parse --show-toplevel
git remote get-url origin
git status --short --branch
git log -3 --oneline
```

先读 [AGENTS.md](AGENTS.md)、[README.md](README.md)、[项目记忆](PROJECT_MEMORY.md) 和[开发指南](DEVELOPMENT.zh-CN.md)。结合用户最新消息、当前源码和未提交修改判断进度。请保留他人手头的工作。

- **正式工程**在根目录。首页从 `App/SL.swift` 开始，空间和组件看 `App/Library.swift`、`App/Panel.swift`、`App/Tools.swift`。云海看 `App/Cloud.swift` 和 `Media/`。学习功能从 `App/Study.swift`、`App/Learning.swift`、`Engine/` 追踪。
- **设计参考**在 `Docs/screens/`。本机 `Prototypes/CloudWeb/` 保留了此前的网页云海、动效、截图和测试工具。它独立运行，仅在明确做网页实验时修改。它的 `media/cloud.mp4` 与正式工程的 `Media/Cloud.mp4` 是两份不同素材。原型不进入应用和私有仓库。
- **测试和交付**见 `Tests/`、`tools/`、`.github/workflows/iphone.yml`。本地构建、IPA、模拟器截图和新交接包在 `build/`。旧预览和历史交接包已放入 `.local/Archive/`，不要从归档继续开发。新克隆里没有本地原型、归档或构建产物，属于正常情况。
- **独立项目**包括原 ZSB、Claude 工作区及其他人的项目。不要改动、覆盖、自动迁移数据或把原 ZSB 页面带入 SL。若需对照旧功能，仅读取与任务相关的资料。

## 我想做什么

SL 是我专用的个人数字空间。我喜欢把有趣的东西放进手机，随时带在身边。我的宗旨是「随心变换，自由生长」。学习是其中一个空间。首页能自由布置，功能增加以后依然要让我一眼知道自己在哪里、接下来点什么、哪里能找到其他工具。

我最常做三件事。

1. **看电脑和继续项目。** 我想在手机上看开发进度、运行效果、电脑窗口，与不同 Agent 对话，继续下指令、传素材和操作自己的电脑。现有外链、快捷指令和 AI 工坊只负责打开、编辑或分享。远程桌面、设备配对、执行回执、跨设备同步尚未实现。做这部分时请考虑独立的电脑伴随程序、设备授权和可撤销连接，先验证真实链路。
2. **学习和整理知识。** 保留刷题、分科模考、背卡、错题、历史、笔记和数据导入导出。希望逐步支持更多学科，尤其喜欢能亲手操作的函数、几何、计算机原理等知识演示。判分、复习算法和旧记录的正确性优先。SL 学习备份会替换学习进度，ZSB 题库包只合并支持的内容，二者不能混用。个人桌面及照片不在学习备份中。
3. **用 AI 创作。** 我喜欢尝试游戏、工具、网站、动画和小实验。让新工具先在资料库可发现，支持放到桌面、调整尺寸、设为主按钮和从最近继续。一个想法也可以做成独立作品，不必把每个功能塞进 SL。

## 设计方向

主力设备为 iPhone 15 Pro。请按单手操作设计，留意灵动岛、安全区、键盘、返回手势、底部弹层、动态字号和触觉反馈。浅色以暖白为基底，黑白云海从下方涌动，一个明显的悬浮主动作。深色保持清晰。主屏图标是一朵写实积云。优先保留用户选定的视频、首帧和图标。

喜欢 [Sharkode](https://github.com/challmy/Sharkode) 的留白、清晰度、层级和细腻的 iOS 手感，也可参考[社区仓库](https://gitee.com/tyro-ch/sharkode-community)。保持 SL 自己的辨识度，不复刻标志、鲨鱼、画面和文案。避免满屏卡片、过量玻璃、廉价渐变和刻意仿古。不要被旧审美限制。用实际交互判断效果，检查减弱动态效果、切后台、长时间阅读、发热和真机流畅度。

## 交接基准和工作方式

已验证的版本为 [SL 1.0.0 内测 4](https://github.com/li2nengnai/SL/releases/tag/iphone-build-4)，应用提交 `3917746`。后续整理文档不会改变安装包，实际最新代码以 Git 为准。原生 SwiftUI，iOS 17+，arm64，内置 4 科、350 题、216 张卡、87 篇笔记。已有 iPhone 15 Pro 模拟器交互检查，尚无本次交接可引用的实体设备测试证据。

1. 从任务涉及的入口开始，找到处理逻辑、存储字段和现有验证。对不合理的假设请直说。常规设计和实现可自行判断，优先给我可以实际体验的成果。
2. 改动后做相关检查。学习引擎在 `Engine` 目录运行 `node prepare.mjs`。按开发指南在 macOS 或私有工作流中编译和测试 iOS。不要把网页截图当作原生 App 实测。
3. 私有仓库保持私有。得到相应授权后再推送、发包。核对构建提交、版本、SHA-256 和签名状态。当前使用需自行签名的 IPA。不要上传私人备份、密钥或签名材料。
4. 交付时简明告诉我改了什么、怎么体验、验证到了哪一步、哪些部分还没做到。项目结构发生变化时请同步更新本提示词、开发指南和项目记忆。

## 本轮任务

请以我随附的最新要求为准。如果我只发了这份交接资料，先熟悉项目，告诉我你确认的当前进度和最值得优先做的一件事，再等我指定具体目标。
