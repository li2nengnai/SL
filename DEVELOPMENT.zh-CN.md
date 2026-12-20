# SL 接手开发指南

## 本轮联调与验证

本地候选 codex/sl-remote-window-input 基于 4e432eb。当前 18756 服务未替换。手机主屏幕模式只保留本地草稿，需选择单个窗口并点入前台 Windows Edit 或支持的 RichEdit 输入框。填入在当前选区一次写入，按 UTF-16 选区核对读回内容。提交需同一输入框、同一份已核对内容和新的明确点击，只投递一次 Enter。应用是否把回车当成提交要看目标应用。无匹配能力时不退回全局输入，不使用共享剪贴板传草稿。自绘输入框、终端和网页编辑器没有通用保证。草稿保留在当前远程面板内存，关闭面板或杀进程不持久化。

电脑端候选由 tools/sl_window_input.py、tools/sl_window_picker.py 和 tools/sl_window_session.patch 组成。补丁针对根目录 .local/SL-remote-view-creds/sl_remote_daemon.py 的 SHA-256 2A051D82896F444861302AE1258BB2780488611FFF4240C8D968BA25BCB57E9F。补丁让隔离副本引用本工作树的 tools。保留此工作树路径。仅在隔离目录复制脚本源码，核对哈希，使用 LF 行尾并执行 git apply --no-index --check 及 git apply --no-index，参数为本工作树补丁的绝对路径。禁止复制密钥或提交本机脚本、运行目录和凭据。私有脚本更新过就先核对差异。不要直接运行副本，它仍指向正式配置。配套部署与重启要另获授权。回退时一并恢复原脚本及旧版客户端，保留原配对。

已做的 Windows 检查如下。

- 直接运行 python -B tools/test_sl_window_input.py，需将脚本自建的测试窗置于前台。6 项通过，包括跨进程、中文和多行读回、零隐式回车、单次显式回车、重复、失焦、切窗、内容变化和撤销拦截。自建窗口不对外提交。另在隔离副本用内存消息和合成图检查拒绝旧文字、旧回车、无焦点、过期票据、ACK、精修和切窗。未连现网。
- python -B tools/check_window_frames.py 用同一真实 1600×900 Windows 测试框和自造代码内容，交替比较旧版与新版。采集到本地 JPEG 灰度解码首帧中位数 33.20 与 28.04 ms（10 对），滚动 32.20 与 28.87 ms（20 对）。滚动帧中位数 183830 与 179853 字节，文字边缘灰度平均绝对误差 28.90 与 10.35。停稳精修帧 184204 与 371876 字节，误差 28.88 与 2.49（1 对）。误差越低越接近原图。精修单帧更大，静止重复帧跳过，仅每秒回送一次缓存帧。未测网络和手机显示延迟。
- test_sl_private_remote_view、test_sl_remote、test_sl_window_picker 共 23 项通过。experience-structure-check.py 和首页默认值差异核对通过。已有 Spaces.json 仍按原逻辑读取，无补卡迁移。新增 Swift 自检和界面测试尚未运行。

壁炉后续在免费构建下验证 Swift 编译、iPhone 15 Pro 模拟器浅深色、竖横屏键盘与草稿、缩放、首次启动、移除重开、跨空间和资料库入口。真机与配套主机验证时用本人授权的无外发测试窗口，独立核对未选拼音、中文多行、焦点和断网期间的草稿与实际提交计数。用同一网络、目标窗口和文本录制首帧及从动作到手机画面变化的耗时，另比对静止、滚动小字。不能将本机计时当成端到端结果。

## IPA 交付流程

用户要求发包时，按当前工作树的 AGENTS.md 执行。原生界面变化需要重新签装 IPA，应用内「电脑更新」只用于受信内容。

1. **定位版本。** 在目标工作树核对分支、状态、远端地址与私有性。检查本次差异和受保护路径，排除凭据、学习数据、签名、构建产物及无关改动。查 `build/run-<运行号>/` 和目标 SHA 的 `iphone.yml` 运行。只复用同一源码且模拟器已通过的包。若仅有交接文档变更，用 `git diff --name-only <构建SHA> HEAD` 确认并记录实际构建 SHA。
2. **按需启动。** 核对 `git ls-remote origin refs/heads/<分支>`，普通推送 `git push origin HEAD:refs/heads/<分支>` 后再次比对 SHA。只有确认免费且无可复用运行时才启动。沿用有效的零付费限制或当次免费确认，额度按当月核算，不沿用过期余额。推送不会自动打包。
3. **直接使用已有登录。** Windows 已实测可通过 Git Credential Manager 在内存中向 GitHub 官方 API 认证，无需安装 gh 或重新网页登录。只对 `https://api.github.com/repos/li2nengnai/SL` 使用此仓库的授权，不输出或落盘凭据，不向重定向地址转发认证头。查 `GET /actions/workflows/iphone.yml/runs?head_sha=<SHA>`。需要时向 `POST /actions/workflows/iphone.yml/dispatches` 提交 `{"ref":"<分支>","inputs":{"simulator":true}}` 一次。核对运行分支、SHA 和作业步骤，超时先复查，避免重复启动。
4. **并行验包。** 运行中先用 `tools/sl_device.py` 的 `phone(settings)` 检查原接收端。通过 `GET /actions/runs/<运行号>/artifacts` 找到同次运行的 `SL-iphone` 和 `SL-checks`。先下载可用的 IPA 压缩包，比对 GitHub 返回的 SHA-256，保留两份原 ZIP，分别解压到运行目录的 `iphone/` 与 `checks/`。在构建版本运行 `python tools/check_ipa.py build/run-<运行号>/iphone/SL-ios-unsigned.ipa`，保留相邻的 `.sha256`。用现有 `sl_device.prepare(原包路径, settings)` 复核来源、扩展和摘要。设置只从本机 `.local/SL-device-link/.local/sl-device.json` 读取，不复制或打印。新版本的 App 和 Widget 必须同号且高于已装版本。
5. **确认通过再传。** 必须看到本次 arm64 和 Check iPhone experience 均成功，并核对 `checks.txt`、`ui.txt` 和截图。失败包不发。按 AGENTS.md 命名另存桌面，复核与原始 IPA 字节摘要相同，写相邻摘要。调用 `sl_device.send((桌面路径, 构建号, 摘要), settings)` 发送一次，避免直接发送仅含哈希的缓存名。离线恢复后复用同一文件，传送结果不明先确认收件。
6. **交付。** 记录版本与改动名、提交、运行链接、摘要、测试和发送结果。本人备份后在全能签保留原身份、标识和 Widget 覆盖安装。未经真机确认不得宣称已安装或实测通过。

## Build 26 · 远程界面优化 · 已发送

[私有运行 50519660876](https://github.com/li2nengnai/SL/actions/runs/50519660876) 构建于 `1e8198a996f97f9875b83b9c53cfb09a12a57ae9`。归档在 `build/run-50519660876/`。未签名 arm64，App 与 Widget 同为 1.0.0 Build 26。两份 ZIP 摘要、check_ipa.py 和 sl_device.prepare 通过。签名前共 5,870,846 字节，SHA-256 为 `5c504b3cb92c017ef9436c0c099f57aa1eef4550fdd52e4089ffba36a0f03b3a`。桌面同名包见交接提示词，Taildrop 已发送一次。

iPhone 15 Pro 模拟器 18/18，含远程合成画布的右键复位、滚轮、缩放恢复、键盘草稿、横屏、退出与切后台恢复。已核对首页深浅色和学习截图。截图不含实况远程页。本人仍需确认手机收件、原签覆盖安装、按钮形状、原配对、实况交互与延迟。上个真机版本为 Build 25，保留原归档，不卸载。

## 历史记录 · Build 25 后的远程控件候选 · 455159c

同一工作树与分支。主屏幕和单窗口共用 App/SLRemoteConsole.swift。连接成功后收起待机胶囊，顶部标题菜单切换来源。大画面保留进入前的缩放位置，退出横屏回到原画布。App/SL.swift 仅注册方向代理，App/SLRemoteOrientation.swift 向当前窗口请求系统旋转，其他页面仍使用竖屏。系统拒绝旋转时保留竖屏全屏的退出操作。没有修改 project.yml、网络协议、配对、服务、学习数据或媒体。

轻点与双击发给电脑。右键仅对下一次点中图像生效，空白区域不发点击。通常双指缩放、放大后单指平移。滚轮模式下上下滑动或点箭头滚动。键盘收起保留草稿，超过 512 字会提示分段。仅查看模式隐藏键盘、右键和滚轮。开启系统按钮形状时，次级按钮使用单层轮廓。

Windows 离线预览为 build/SL-Preview/index.html，点「查看主屏幕」可查看合成布局，build/proof/remote-buttons.png 仅模拟按钮轮廓。旧预览适配源备份于 build/remote-before-3cad669。离线交互、结构检查、18 项合成远程测试和 9 项浏览器视口测试通过。新增原生用例及触点坐标检查尚未在 Apple 环境执行。未测试真实 18756 操作或延迟。

在授权的隔离 Mac 模拟器跑 tools/experience-apple-check.sh，验证缩放还原、滚轮与仅查看互斥、右键复位、键盘、横屏和后台恢复。再实机检查灵动岛、安全区、按钮形状、输入法、首页组件和资料库两个入口，分别测试主屏幕与单窗口。需回看本轮之前的状态可从 3cad669 单独检出，勿重置或强推当前分支。

## Build 25 真机联通与交接 Codex 待修事项 · antigravity/sl-remote-inline-polish

基于 `codex/sl-window-picker`（`6258ab6`）的分支 `antigravity/sl-remote-inline-polish` 已推进至功能提交 `6bef63d`（已推私有仓库 `li2nengnai/SL`，未合 `main`），完成 2 次私有 GitHub Actions 构建与 iPhone 15 Pro 模拟器全量验收：

- **提交链路（`6258ab6..6bef63d`）**：
  - `a2301a6`：实现「查看主屏幕」原地替换点阵区域、首页组件沿用同一面板，统一全空间卡片/圆角/底色与按压反馈。
  - `e54deee`（Build 24，[Run 50494517662](https://github.com/li2nengnai/SL/actions/runs/50494517662)）：缩放区改为原生 `Slider` 进度条，按钮升级 Liquid Glass 胶囊/正圆。
  - `ef76baa`：修复切后台关闭「选择窗口」/「我的电脑」/「核对电脑」的问题，修复 iOS 开启「按钮形状」时「选择窗口」右上角方块套圆框问题，断连后支持在「选择窗口」内原地刷新重连。
  - `6bef63d`（Build 25，[Run 50502463541](https://github.com/li2nengnai/SL/actions/runs/50502463541)）：放大普通与大画面视口、新增 90° 旋转全屏 `SLRemoteLandscapeCover`、接入原生触控/右键/滚轮/键盘控制指令（`SLPrivateRemoteViewer.swift` + `SLPrivateRemotePanel.swift`），并更新 `Tests/SLExperienceUITests.swift` 切后台保持断言。18/18 模拟器 UI 测试、`check_ipa.py`、`sl_device.prepare` 全通过。
- **本机后台常驻（gitignored，未入库）**：
  - `.local/SL-remote-view-creds/sl_remote_daemon.py` 已通过 `HKCU\...\Run\SL-RemoteView-Daemon` 以 `pythonw.exe` 静默开机自启并监听本机 Tailscale 网卡 `18756`，同时支持 `sl.remote.view.v1`（主屏 DXGI/GDI）、`sl.remote.windows.v1`（实时 `available_windows()`）与并发触控/键盘控制，已实测通过用户真机 Tailscale 直连与 TLS 1.3 证书固定。
  - 原 `18754` R3 更新服务（`E:\SL-Resident-RealCandidate-20261219-baa45ed6\SLLoginEntry.ps1`）未修改，当前因原 `HKCU\Run` 注册项缺失未运行（`unverified login value`）；用户希望更新与远程服务均常驻长时效、不使用 `.bat`。
- **交接给 Codex 的待修问题（来自 Build 25 真机反馈）**：
  - 用户真机（iPhone 15 Pro，iOS 27.3，开启「按钮形状」）实测 Build 25 后指出**页面显得怪、不符合操作逻辑且不好看**。主要问题集中在 `App/SLPrivateRemotePanel.swift`：实况控制栏堆叠过多、部分按钮同时叠加实色 `.background` 与 `.slGlass` 造成双层发怪、90° 模拟横屏与键盘/灵动岛/操控手势逻辑不够顺手、整体留白与层次偏离 SL 原生简洁感。
  - 建议 Codex 以 `6258ab6` 为视觉基准、以 `6bef63d` 的功能链路与 `18756` 协议为底，重新设计精炼美观且符合直觉的远程页与操控交互，并保持切后台不关窗与现有配对兼容。

## 主屏幕原地查看与全空间界面精修 · antigravity/sl-remote-inline-polish（初始离线轮次记录）

基于 `codex/sl-window-picker`（`6258ab6`）切出本地分支 `antigravity/sl-remote-inline-polish`。本轮落地「查看主屏幕」原地打开与全空间视觉/交互一致性打磨：

- **主屏幕原地打开**：原生 `SLPrivateRemotePanel` / `SLPrivateRemoteViewerModel` / `SLRemotePreview` 与 Windows 预览均在当前远程页原位用电脑桌面舞台替换点阵区域；从首页已放置组件展开时沿用同一面板，不再弹出第二层窗口或跳转 `体验缩放`。连接中、实况、失败与重试都在原位显示，断开或离页/切后台回到待机状态并清空画面，帧更新仍只订阅 `SLPrivateRemoteFrames`。
- **界面统一精修**：参考开源 Sharkode 的 iOS 原生玻璃层次与圆角节奏（保持 SL 原创），全项目按钮升级为光滑胶囊/正圆液态玻璃材质（顶亮底柔描边 + 轻柔投影）；主屏幕与离线缩放示例的缩放区改用原生 iOS 滑动进度条（`Slider`）配合 `-`/`+`/`适屏`；统一远程双胶囊材质、深色炭黑纸张色阶、圆角底部面板全屏遮罩与「已最小化」胶囊徽标、配对核对表单、首页顶栏按压反馈、资料库/空间/目录暖白纸张底色、设置「App 版本」左对齐图标与随手记纸张编辑底色。未改动云海、学习引擎、配对协议、Windows 远控服务或签名配置。
- **本地验证（Windows 离线）**：`git diff --check`、`python tools/experience-structure-check.py`、52 项 Python 单测（含单窗口、私有回环、远控与验包）、19 项 Node 测试（含视口 9 项）与 `node build/preview.cjs` + `node build/check-preview.cjs`（24 轮首页零重建、0 脚本异常、0 外部请求，含主屏幕原地连接/缩放/大画面/失败重试/断开与首页展开验证）全部通过。Apple 原生编译、iPhone 15 Pro 模拟器 UI 测试、真机帧率与端到端网络延迟尚未验证；未推送私库、未构建新 IPA、未传送到手机。回退点为基线提交 `6258ab6`（或远程 UI 前提交 `24450ff`）。

## 远程界面和桌面组件 · 93687cf

首页的组件、主按钮和继续入口可在当前空间上方打开远程或学习工具，随手记支持半屏。资料库仍可全屏打开学习和远程。远程页用独立 Canvas 绘制黑白点阵，设备和窗口选择用系统面板。未连接时不取画面，关掉未选择目标的窗口列表断开此次查询。配对、采集、网络及权限保持原样。

本机预览及下一轮样式任务见 [反重力交接提示词](ANTIGRAVITY.zh-CN.md)。Windows 合成演示验证了从桌面展开和返回、列表搜索和换窗、点阵动态和暂停、减弱动态及深浅外观。结构检查通过，浏览器视口测试 9 项通过。新增原生 UI 用例尚未运行。未使用 Xcode、真机、真实连接或付费构建。仅回看本轮之前的界面可从 `24450ff` 另建分支，保留单窗候选。

## 目录与单窗口工作分支

正式项目的 .local/SL-space-polish 已切到 codex/sl-window-picker。资料库主版本为 8892d5f，单窗口源码为 f8b9e38。原 18751 与浏览器操控保持原样。打开 build/SL-Preview/index.html 可离线试用二级目录、搜索、模拟选择和切换电脑窗口。build 下文件只保存在本机。

资料库首页固定「随手记」和「远程电脑」。个人项目与 AI 工坊归入「个人与创作」，其他学习工具归入「学习」，当前空间以外的空间归入「空间」。搜索结果可直接打开或摆放。删除原函数实验室后，加载旧布局只移除对应 ID 的引用，旧主按钮改回随手记，保留其他位置，不重建默认布局。已经移除的函数实验室测试由目录、主按钮、重开和旧数据回归替代。

Windows 结构检查、52 项 Python 测试和原手势 9 项通过。单窗口使用本机已安装的 pywin32、OpenCV、NumPy、psutil 和现有私有查看依赖。详见[单窗口说明](Docs/SL-Private-Remote-Viewing.zh-CN.md)。模拟器、真机、端到端延迟和真实私网服务未验收。下文是上轮数据。

## 空间体验工作分支

在正式项目的 .local/SL-space-polish 内使用 codex/sl-space-polish。当前 App 源码 722bbf8。基线 2ddd685 保留在 integration/sl-private-remote-view-r2-20261219。接手时本地 main 为 c6f6e2f，私库 main 为 0bef3d4。两者都不含该候选。未在私库找到候选提交、合并请求或对应的构建。原生产物未生成。

### Windows 验证

- 用浏览器打开工作树内 build/SL-Preview/index.html。试点学习、创作、回家键、资料库、主按钮和外观。右击资料库模拟长按。远程只显示原有合成示例，灰色操作仅作位置参考。预览与测试脚本只在本机 build 下，用现有 E:\SL-Desktop-Preview 渲染器生成。运行 node build/preview.cjs 可刷新，node build/check-preview.cjs 比较现有 18751 与离线页面。不要将本机预览当作 App。
- 最后一次隔离 Chrome 检查在 393 × 852 画幅执行。正式根目录预览与分支快照各加载 5 次，首个组件出现在 DOM 的中位数分别为 27.5 和 21.4 毫秒。前者读取 HTTP 快照，后者内嵌数据，启动耗时不能直接归因于 UI 优化。
- 各跑 24 轮，每轮切换学习、创作、日常，打开资料库，搜索命中、无结果、清空，再关闭并开关设置。脚本和同步布局耗时中位数为 15.9 和 11.8 毫秒，P90 为 19.7 和 14.0 毫秒。面板操作期间替换首页节点的轮数由 24 降至 0。这些数字不含完整绘制、网络或真机触摸延迟。
- 验证了浅深色、长标题、减弱动态效果、主按钮、设置返回、合成组件摆放、换位、隔离、移除及同标签页刷新。浏览器无脚本异常，未请求外部地址。截图在 build/proof。无真实个人数据。
- 结构检查、49 项 Python 和 19 项 Node 测试、Apple 验收脚本语法通过。Engine 内运行 node prepare.mjs 通过 350 道题、四档复习评分、旧内容映射与导入断言。没有动云海、学习引擎、进度格式、配对或浏览器远控。

### Apple 待验

1. 在隔离的 iPhone 15 Pro 模拟器上运行 tools/experience-apple-check.sh，传入已启动模拟器 UUID。补跑 tools/sim.sh 的 SL_VALIDATE 离线检查。新用例覆盖主按钮、搜索、回家、删除后重开、笔记撤销、切点拖动、重复添加、满格、缩放冲突和跨空间隔离。检查浅深色、辅助字号、VoiceOver、键盘收回、离线、照片丢失及已有 Spaces.json 和 PageLayouts-v1.json 的恢复。仅用测试数据。
2. 原生代码需要同一分支的新私有 IPA，App 和 Widget 构建号一致且高于 8。先按项目流程检查实际产物，再以原签名覆盖并核对已有配对、学习记录、个人布局。体验包和电脑内容更新无法交付原生界面。
3. [原生私网只读候选](Docs/SL-Private-Remote-Viewing.zh-CN.md)只调整了帧通知范围。服务端仍逐帧等待回执并暂停 100 毫秒。浏览器操控、真实网卡、端到端延迟和闪屏尚未复测。未经另行授权不要更改服务或接入真实画面。

回退时从 2ddd685 新建独立工作树即可比较旧版。不要重置现有工作树或清除手机数据。

## 在 iPhone 上使用远程电脑

1. 电脑和原 iPhone 都连接 Tailscale。打开 Windows 桌面「SL 远程电脑」，点「开启共享」。出门前先在电脑上开启，需要时用「SL 开发助手」临时防止自动睡眠。共享整个主屏幕，先关闭敏感窗口。锁屏、安全桌面和提权窗口不支持远控。
2. 用 iPhone 相机扫窗口里的二维码。首次打开后可收藏。Build 8 可以在 SL「资料库」新建「网页或项目」，保存窗口显示的完整私网地址。后续源码内置「远程电脑」，读取原电脑配对地址，在浏览器打开。无需重新配对或替换已装的 IPA。
3. 默认仅查看。每次开启共享都要在电脑上勾选允许操控。手机可以点屏幕、长按右键、双指缩放、拖动放大后的画面，或使用触控板。指针先在手机跟手移动，电脑回传实际位置。竖屏右边缘滚动。文字输入后点发送，回车单独点。
4. 手机切到后台即断开，回到前台尝试重连。手机点「断开」只断本次连接，电脑授权仍然有效。取消勾选可恢复只读。电脑点「停止共享」或关闭窗口结束授权与监听。下次开始仍为只读。

仅在本人已连接的 Tailscale 私网使用。页面和 WebSocket 走 HTTP / WS，由 Tailscale 隧道加密，浏览器可能标为不安全。没有公网入口或独立网页密码。只监听电脑的 Tailscale IPv4 地址 TCP 18755，核对原手机地址、设备身份和所属账号。不要映射端口或转发链接。没有修改原 R3 更新服务或防火墙。断线先确认电脑未休眠、两端 Tailscale 在线和共享窗口状态。

点画面下方「放大」切到两倍，单指拖动查看边缘，点「还原」恢复触控板。手机顶部「回执」包含画面发送、解码和回传，未计入电脑采集与压缩。「解码」单独显示浏览器解码和提交绘制耗时。静止时不沿用旧读数。自动画质在中继或回执达到 100 毫秒时降至省流，最近 3 秒无慢回执且直连时恢复。回执达到 140 毫秒后只允许一帧等待确认。可手动选择省流或高清。

本机使用 Python 3.12、Tk、aiohttp、Pillow、qrcode、NumPy、OpenCV、PyAV 和 pywin32，复用开发助手的本机配置。优先用 DXGI 采集，驱动不支持时回退 GDI。运行 `python -B -X utf8 tools/sl_remote_window.py`。更换电脑端代码后关闭窗口再打开，手机刷新页面。校验用 `python -B -X utf8 tools/test_sl_remote.py` 和 `python -B -X utf8 tools/test_sl_device.py`。参考 [Sharkode](https://github.com/challmy/Sharkode) 的屏幕和输入交互，用 [Tailscale](https://tailscale.com/docs/reference/connection-types) 负责直连与中继。画面为按变化发送的 JPEG，适合看代码和基础操作，没有音频或游戏级视频编码。

## 日常使用 SL 开发助手

1. 在本人 Windows 账户登录，打开桌面「SL 开发助手」。电脑和 iPhone 都连接 Tailscale。同一 Wi-Fi 和异地都使用原私网地址。出门前可以勾选临时阻止自动睡眠，保持窗口打开。合盖、手动休眠或关机会中断连接。
2. 等待显示电脑服务已监听、手机有响应。在 iPhone「设置」的「电脑更新」点「从电脑更新」。如果失败，在助手点「恢复连接」。助手会重新探测手机，端口未监听时尝试原有登录入口，仍受原服务的停用标记和身份校验限制。稍后点「检查连接」。无需重新配对。直连或中继耗时只反映网络状态，以手机返回的更新结果为准。
3. 获取新安装包时，点「私有构建」，用本人浏览器下载已通过检查的构建产物。点「选择 ZIP / IPA」，直接选择原始 ZIP，或选择旁边有同名 `.sha256` 的 IPA。助手核对版本、摘要、应用和扩展标识、内容源与签名兼容性，缓存原包，重开优先选最高构建号。摘要仅校验文件一致性，始终使用本人私有构建来源。
4. 核对构建号后点「发到 iPhone」。在手机 Tailscale 接收文件，按原全能签身份和标识覆盖，保留 Widget。若要求卸载、修改标识或移除 Widget，请停止。电脑更新只同步受信内容，不能替换 App。

### 本机维护与回退

桌面入口运行 `tools/sl_device_window.py`。连接检查和传送逻辑在 `tools/sl_device.py`。忽略目录中的 `.local/sl-device.json` 保存本机程序位置、私有缓存路径、初始包位置和本人 iPhone 的 Tailscale 稳定 ID 摘要。禁止提交该文件或分享本机缓存。原 R3 登录项独立运行。关闭助手即可停止定时探测和临时唤醒。删除快捷方式不会停用 R3。需要撤回分支改动时，保留安装包、配对和学习备份，在独立分支回退对应提交。

后续经批准的 macOS 构建沿用 `tools/build.sh`。需要干净检出、原始 LF 配置文件和 OpenSSL 3，可用 `SL_TEST_OPENSSL` 指定路径。构建号可用 `SL_BUILD_NUMBER` 显式设置，须高于 8 且未使用。默认取 8 加工作流运行序号，本地默认 9。版本化产物保存在 `build/SL-Build<编号>/`，验包成功后再复制到既有交付路径。不会自动创建标签或发布。以下内测 4 材料保留作历史参考。

给第一次打开这个项目的 AI 和人。按需要选读即可。这是对当前实现的说明和可复用的操作示例。用户的新要求优先，未明确要做的示例不属于待办。

## 直接复制给接手 AI

完整提示词保存在 [HANDOFF.zh-CN.md](HANDOFF.zh-CN.md)。可直接发给新的 AI，再附上当次任务。简短交接可用下面这段。

> 请在 `E:\AI\AI_Storage\01_Projects\跨Agent\SL` 继续 SL 的开发。本机从这里打开 Git 和原生 SwiftUI 工程。先阅读 HANDOFF.zh-CN.md、AGENTS.md、PROJECT_MEMORY.md 和开发指南，检查最新提交与未提交改动。主工程看 App、Engine、Media。本机的 Prototypes/CloudWeb 是独立网页实验，.local/Archive 是历史资料。保留原 ZSB、Claude 工程及个人数据。按本轮目标实施并验证，区分模拟器和真机证据。仓库保持私有。

## 第一步　认清工程，约两分钟

在本机 PowerShell 7 中执行。其他机器从自己的 SL 克隆目录开始。用下方说明核对输出。

```powershell
Set-Location -LiteralPath 'E:\AI\AI_Storage\01_Projects\跨Agent\SL'
git rev-parse --show-toplevel
git remote get-url origin
git status --short --branch
git log -3 --oneline
Get-Content -LiteralPath .\PROJECT_MEMORY.md
```

- 根目录应指向独立的 SL 工程，包含 `App/SL.swift`、`project.yml` 和 `Engine/prepare.mjs`。本机的 SL 与 Zsb 目录平级。若终端仍指向 Zsb、归档或网页原型，先切回 SL 根目录。
- 远端应为 [li2nengnai/SL](https://github.com/li2nengnai/SL)，支持同仓库的 HTTPS 或 SSH 地址。上传前在仓库页看见 **Private**，再检查目标分支。原 ZSB 的发布流不会构建 SL。
- 工作树有修改时先用 `git diff -- 文件名` 和 `git diff --cached -- 文件名` 分清来源。保留他人的未提交改动。无需清库、删除旧安装、覆盖 Claude 目录或把其他项目移进来。
- 只改文档时核对链接和命令即可。改界面时重点看实际截图与交互。改数据或判分时先保留一份非个人测试样本，验证新装、旧版升级、恢复。

### 本机目录分工

| 目录 | 用途 |
| --- | --- |
| `App/`、`Engine/`、`Media/`、`Math/` | 正式 iPhone 应用、学习逻辑、素材与排版 |
| `Tests/`、`tools/`、`.github/`、`project.yml` | 原生交互测试、构建和发布配置 |
| `Docs/screens/`、`Examples/` | 模拟器参考图和可导入的练习样本 |
| `build/` | 本机 IPA、校验文件、交接压缩包和模拟器结果 |
| `Prototypes/CloudWeb/` | 本地独立网页原型，含自己的 docs、media、output 和 tools |
| `.local/Archive/` | 旧试验文件、原交接快照与原型校验清单 |

最后三项不在 Git 中。网页原型的 `index.html` 和 `tools/serve.mjs` 只服务于原型。要检查原型动效，在 SL 根目录执行 `node Prototypes/CloudWeb/tools/motion.test.mjs`。新交接使用根目录提示词和当前 Git 版本的源码包。不要把本地目录整体压缩上传。

## 第二步　先在脑中走通一次使用

| 想做的动作 | 现在从哪里开始 | 对应代码 |
| --- | --- | --- |
| 切换项目场景 | 左上角空间名，或在空白处左右轻扫。新建空间后长按云面 | [Home](App/SL.swift)、[Panel](App/Panel.swift) |
| 接着上次做 | 底部的「继续」或右上角最近。上次项目与主按钮相同时只显示主按钮 | `Library.touch` 保存当前空间最近 24 项，`Home.footer` 决定显示 |
| 调整入口 | 编辑时拖动，右下角变尺寸，左上角移除，底部更换主按钮 | [Pin 和 Desk](App/Library.swift)、[PinFace](App/Tools.swift) |
| 组织新工具 | 右下角资料库，搜索已有工具或「新建并放到桌面」 | `Panel.catalog`、`Panel.row`、`ToolEditor.save` |
| 去学习 | 切到学习空间。主按钮刷题，桌面有背卡、模考、记录、错题 | [StudyPage](App/Study.swift)、[Learning](App/Learning.swift) |
| 查看项目、发给 AI | 现有网页链接、系统快捷指令、AI 工坊的复制与分享 | [Tools](App/Tools.swift)、[PromptLab](App/StudyTools.swift) |

先分清两个「上次」。桌面最近入口属于某个空间。学习总览用 `ProgressData.lastTask`，只跟踪刷题、背卡、模考和知识库。具体题号、草稿、复习计划、未交的卷子分别由各自的数据字段恢复。一次打开某个工具，不保证能恢复工具里所有临时弹窗。

当前版本没有电脑配对、远程控制、Agent 执行、跨设备同步或整套 ZSB 历史迁移。请不要把外链打开或复制提示词描述成已执行远程任务。

## 第三步　根据需求选最短路径

### 例一　用户要把一个项目放在创作空间

1. 若已有项目网页，进入「创作」，打开资料库，选「新建并放到桌面」里的「网页或项目」。
2. 填项目名和可打开的 HTTPS 地址，保存。也可以选「快捷指令」，输入手机上现有指令的准确名称。
3. 长按空白处拖动入口，调成小图标或宽卡。长按入口可设为主按钮。试着从桌面打开并返回，检查最近记录。
4. 若需要的是在手机里直接读取电脑的构建进度、发指令和看到回执，就另开一个明确的功能任务。先确认数据来源、设备配对和撤销方式。从只读状态开始，验证离线、超时、取消后再考虑能改变电脑状态的操作。当前版本没有可调用的电脑服务接口。

### 例二　开发一个新学习页，以「各科题量」为例

下面是练习示例，仓库没有默认启用此页。它能检验接手人是否弄清路由、真实数据、资料库和返回手势。

1. 打开 [App/Library.swift](App/Library.swift)，在 `Tool.builtins` 的学习工具中增加一行。路由要唯一，已经发布的路由保留原值。显示名称可以改。

```swift
.study("/subject-counts", "各科题量", "chart.bar"),
```

2. 在 `App` 下新建 `SubjectCounts.swift`。从现有环境读取数据，避免新建第二份 Learning。下面的计数包含用户已合并的题目。

```swift
import SwiftUI

struct SubjectCounts: View {
    @EnvironmentObject private var study: Learning

    var body: some View {
        let counts = Dictionary(grouping: study.questions, by: \.subject)
        List(study.seed.subjects) { subject in
            LabeledContent(subject.name, value: String(counts[subject.id]?.count ?? 0))
        }
        .scrollContentBackground(.hidden)
    }
}
```

3. 打开 [App/Study.swift](App/Study.swift)，在 `StudyPage` 的 `switch route` 中，放到 `default` 之前。

```swift
case "/subject-counts": SubjectCounts()
```

4. 重新生成工程后运行。到资料库搜索「题量」，确认出现一次。点进去看到四行，原始题库合计 350。合并下文的单题样本后，英语增加一道，重复合并没有第二次增长。
5. 返回后把入口加到桌面，移动它、退出重开、从最近打开、再从桌面移除。资料库应仍能搜索到它。只注册而没有接路由时，默认分支会打开学习总览。
6. 此类统计页通常不需要成为「继续学习」的目标。若确有恢复需求，另外决定 `lastTask` 要保存什么。默认布局只影响新建的初始数据，别在启动时强行往已摆好的桌面塞卡片。

### 例三　加一个可摆放的个人组件

拿已有计数器做参照，用 `git grep -n -F '.counter' -- App` 查完整路径。

1. **存什么**。看 `Kind` 和 `Tool`。现有名字、图标、内容、日期够用时直接复用。新建实例使用新的 ID，编辑已有实例保留原 ID。新增类型需考虑旧版不能解码未知枚举值。
2. **从哪建**。在 `Panel.catalog` 的 Menu 增加创建入口，传入初始 Tool。到 `ToolEditor` 设置编辑字段、保存前校验和保存动作。用户点取消时检查数据没有变化。
3. **放上去什么样**。在 `PinFace` 查看三种尺寸。小号图标、中号短标题、大号附正文或实时信息。长内容截行，勿让长项目名挤出屏幕。时间类组件用合适的 TimelineView 刷新频率。
4. **点下去怎么办**。跟进 `Home.launch`。完成动作后调用 `desk.data.touch`。外链按系统返回的成功结果更新最近。资料库先退出再弹编辑页，沿用 `pending` 与 `afterPanel`，避免两个弹层争用展示时机。
5. **持久化**。查看 `Library.save`、`addPin`、`remove` 和 `Desk.persist`。只移除当前位置应保留工具本体，删除本体才清理跨空间引用。测试主按钮指向该工具时删除后的回退。
6. **验证**。在两个空间放同一工具，分别移动、换尺寸、切主按钮。重启后核对各自的位置和最近列表。将一个空间中的入口移除，另一个空间和资料库仍应可用。

## 第四步　改学习功能时沿着真实数据走

### 判分和复习

- [Practice.swift](App/Practice.swift) 的 `AnswerForm` 收集选择或填空，`Practice` 保存草稿、题号与作答结果，`ReviewAnswer` 展示解析及主观题自评。题号按科目保存为数组位置，草稿和历史按题目 ID 关联。调整题库顺序时两者都要检查。
- [Learning.swift](App/Learning.swift) 的 `grade` 将选择题、判断题和文字输入分别转成 JS 参数。它调用 [bridge.js](Engine/bridge.js) 的 `evaluateAnswer` 和 [grading.ts](Engine/grading.ts)。先用同一道题与同一份作答复现，分别查看界面收集值、转换后的值、判分输出。不要为修显示问题直接改标准答案。
- 错题按每题最新结果计算，并考虑手动收藏。做错后再做对、手动收藏再取消、模考交卷后进入错题本，三种情况分别检查。
- 背卡在 [Cards.swift](App/Cards.swift)。`Learning.review` 把 1 至 4 档评价传给 [fsrs5.ts](Engine/fsrs5.ts)，`dueCards` 根据到期时间筛选。测试时固定用于判断的时间，检查重启后同一张卡及其下次复习时间。
- [Exams.swift](App/Exams.swift) 处理自由组卷、分科模考、成绩单和历史。四科配置取自 `exam_profiles` 默认项。科内每题先用得分除以题目满分，再取平均、乘该科权重。例如某科占 100 分，两题分别得满分和一半，合计 75 分。主观题有待自评状态。当前权重属于练习设定，不能拿来声称与某年官方卷面完全一致。
- 分科交卷后检查上一科已锁定、下一科从用户开始时计时。切到后台、关闭再打开、越过截止时间、提前结束以及最后一科交卷都值得验证。检查报告条目数量，防止一次交卷记两次。
- [StudyTools.swift](App/StudyTools.swift) 包含专注、院校参考、信息演练、AI 工坊、备份和学习偏好。院校样本带有年份，涉及决策时另核验当年来源。

### 单题导入实操

使用 [one-question.zsb.json](Examples/one-question.zsb.json) 做练习。它只放一道英文单选题，未加入内置题库。仅在测试设备或临时模拟器试用，合并后会写学习数据。

1. 将文件保存到「文件」App。SL 资料库里打开「导入与导出」，点「导入 ZSB 题库包」。选择样本。首次预览应为 1 题、0 卡、0 笔记。
2. 先点取消，确认题数不变。再次选择再合并。初始英语 85 道，合并后应有 86 道。切英语刷题，到新增题选 A 应判错，选 B 应判对。
3. 再导入同一份，预期 0 题、跳过 1 项。遇到问题，从 `Backup` 的文件选择、`importedContent`、`zsbPackage`、`questionRow`、UID 去重，一直查到 `Learning.add`。不要通过改 UID 反复导入来掩盖去重问题。
4. 更换样本时保留 schema_version、meta.title 及三个数组。现有 subject_code 为 politics、english、math1、it_intro。待审、未知科目、缺答案等条目可能被跳过。题目、卡片、笔记分别按 UID 判断重复，合并时分配本地负整数 ID。
5. 新增内置内容才需要改 [Engine/Study.json](Engine/Study.json)。同步核对 [prepare.mjs](Engine/prepare.mjs) 和 [check_ipa.py](tools/check_ipa.py) 的数量断言。保留来源和已有 ID，抽查题意、选项、正确答案与解析。自动测试只能证明当前规则对已录入答案的一致性。

### 数据文件和升级

根目录在应用沙盒的 `Library/Application Support/SL/`。三个用途分开处理。

| 文件 | 保存内容 | 更新时的注意点 |
| --- | --- | --- |
| `Spaces.json` | 空间、工具、位置、最近、外观、随手记 | 由 `Desk` 读写。改默认值不会自动更换用户已保存的桌面 |
| `<工具ID>.jpg` | 用户放入的照片 | 由 `Desk.photo` 定位。删入口不要删原图 |
| `StudyProgress.json` | 作答、评分、试卷、卡片、笔记、导入内容和偏好 | 由 `Learning` 读写。SL 恢复经过确认后替换这份文件 |

「导入 ZSB 题库包」合并内容。「从 SL 备份恢复」会替换学习进度。导出的学习备份不包含桌面、照片和随手记。不要靠卸载重装修复读档问题。

如果要改可保存的结构，先用上一个发布版在测试设备创建两个空间、拖动入口、做一道题、评一张卡、留一份未完成模考。保留这些测试数据的副本。给新增字段安排旧数据缺失时的解码逻辑，注意 Swift 的非可选属性即使写了初始值，合成的 Codable 也可能要求旧 JSON 含该键。原程序和备份恢复各有一条读取路径，两条都测。读档失败时原文件要保留。用新版本覆盖安装、打开旧记录、新写入、重启、再次导出恢复，最后对照原内容。

## 第五步　改视觉和动效

下图来自内测 4 的 iPhone 15 Pro 模拟器，缩小供对照。新设计可以超出这套构图，优先保留信息清晰度和拇指可达性。

| 日常 | 深色 | 刷题 |
| --- | --- | --- |
| ![日常](Docs/screens/home.png) | ![深色](Docs/screens/night.png) | ![刷题](Docs/screens/practice.png) |

1. 先看主屏上能否认出当前空间、下一步点什么和去哪里找其他工具。底部保留一个显眼主动作，资料库用独立次按钮。云和图标属于 SL，避免回到旧前端的排版或复刻别人的标志和文案。
2. 从 [Home](App/SL.swift) 的 header、canvas、footer 三段分别改。左上空间标题，中央留给自由布置，底部安全区内保留操作。初始检查用 393 × 852 点的 iPhone 15 Pro，补看小屏、大字、深色、键盘弹出时的挡位。
3. 拖动时用固定坐标空间。卡片自身也会移动，用它的局部坐标量位移会少走一截。历史问题是拖 180 点只走约 90 点。现在用 `.global`，落点限制在有效区域，位置按画布比例保存。测试在重启后量实走的距离。
4. [Cloud.swift](App/Cloud.swift) 用本地 `Media/Cloud.mp4`、AVQueuePlayer 和 AVPlayerLooper。首帧及减弱动态效果用 `Media/Still.jpg`。前后台与弹层对播放状态有影响。换素材要一起核对首帧、裁切、循环接点、文本对比度。菜单中能调速度。建议真机连续看至少三轮，检查黑帧、突跳和发热。
5. 图标源为 [Media/Icon.png](Media/Icon.png)，1024 × 1024 RGB 单朵黑白积云，主屏图标是静态的。脚本生成 AppIcon 目录，改源文件再打包。缩小观察轮廓和暗部层次。
6. 正文和公式分开看。[StudyText](App/Study.swift) 的普通文本走原生排版，含数学表达式时局部加载本地 KaTeX。长公式、换行、字号和暗色分别检查。保持资料本地可读，别把整页旧 Web UI 搬回来。

## 第六步　从本地检查到手机安装包

### Windows 可跑的部分

从 SL 根目录运行。项目现有构建使用 Node 24 和 Python 3。这里不需要启动旧后端、装 React 或安装 npm 依赖。

```powershell
node -v
Push-Location Engine
try {
    node prepare.mjs
    if ($LASTEXITCODE -ne 0) { throw '学习资源构建失败' }
} finally {
    Pop-Location
}
git diff --check
```

预期有两行关键信息。

```text
Verified all 350 answers and four FSRS review ratings
Verified ZSB 1.0 content mapping
```

生成物位于 `build/Study.json` 与 `build/Grading.js`。这些文件每次都会重建。要更改内容或判分，改 Engine 中的源文件。下面这段可选自检用同一份生成脚本读取本指南的导入样本。在根目录运行，断言不通过时命令会报错。

```powershell
@'
const fs = require('node:fs')
const vm = require('node:vm')
const assert = require('node:assert/strict')
const api = vm.createContext({})
vm.runInContext(fs.readFileSync('build/Grading.js','utf8'), api)
const input = fs.readFileSync('Examples/one-question.zsb.json','utf8')
const seed = JSON.parse(fs.readFileSync('build/Study.json','utf8'))
const codes = Object.fromEntries(seed.subjects.map(x => [x.code, x.id]))
const items = JSON.parse(api.zsbPackage(input, codes, {}))
assert.equal(items.questions.length, 1)
const question = items.questions[0]
assert.equal(question.subject, codes.english)
for (const [selected, expected] of [['A','wrong'],['B','correct']]) {
  const result = JSON.parse(api.evaluateAnswer(question.rule, JSON.stringify({selected})))
  assert.equal(result.grading_status, expected)
}
console.log('Sample import and grading OK')
'@ | node
```

### 有 Mac 时

安装好 Xcode 和 iOS 模拟器运行时，确保命令行当前使用完整的 Xcode。准备 XcodeGen、Node 24 和 Python 3。先在 SL 根目录运行下面这些命令。

```bash
xcodebuild -version
xcodegen --version
node -v
xcrun simctl list runtimes
bash tools/build.sh
python3 tools/check_ipa.py build/SL-ios-unsigned.ipa
bash tools/sim.sh
```

- [build.sh](tools/build.sh) 会准备资源和图标、运行 XcodeGen、编译 iPhone 真机 Release 二进制、制作 Payload 并计算 SHA-256。仅运行第一段学习检查不足以生成 Xcode 工程。
- 若要单步调试，在生成后打开 `SL.xcodeproj`，选 SL scheme 和 iPhone 15 Pro 模拟器，使用 Run。工程配置改 [project.yml](project.yml)，再生成。不要手改自动生成的工程文件。
- [sim.sh](tools/sim.sh) 每次创建测试模拟器，截图、执行内部检查并运行 XCUITest。这个脚本适合隔离测试。日常调布局可复用 Xcode 里已有的模拟器。升级读档测试要复用同一测试设备和容器。
- [App/Check.swift](App/Check.swift) 的检查在 Debug 模拟器条件下运行。它会写入并恢复测试数据。不要拿用户真机的资料当测试样本。

### 只有 Windows 时

1. 本机先做上一节的 Node 检查。确认已获本次提交和上传授权，目标仓库显示 Private。只暂存本次改动的文件，查看 `git diff --cached --stat` 与 `git diff --cached --check`，排除个人文件、备份和密钥。
2. 提交到当前授权分支并推送，记下 `git rev-parse HEAD` 的完整值。已有分支保留原来的工作。新开分支可用 `codex/任务短名`。本仓库的 [iphone.yml](.github/workflows/iphone.yml) 采用手动触发，普通推送不会自动打包。
3. 进入 [SL iPhone 工作流](https://github.com/li2nengnai/SL/actions/workflows/iphone.yml)，点击 **Run workflow**，选择刚推送的分支，保留 **Run iPhone simulator checks**。运行开始后核对提交值，避免拿另一个工作流的包。
4. 等到 **Build arm64 application** 和 **Check iPhone experience** 都成功。前一步完成时 IPA 可能已经上传，后面的交互检查仍会失败。查看本次运行的日志和两个产物。
5. 下载 `SL-iphone` 和 `SL-checks` 两个压缩包。把前者解压到本次构建专用目录，让 IPA 和同名 .sha256 相邻。把后者解压到单独的检查目录。使用同一提交的源文件做校验，尤其是视频和静帧。
6. 以下命令假设已经将本次的 IPA 和校验文件解压到 `build`。本机若只有 Python Launcher，把 python 换成 `py -3`。

```powershell
python tools/check_ipa.py build/SL-ios-unsigned.ipa
Get-FileHash -Algorithm SHA256 -LiteralPath .\build\SL-ios-unsigned.ipa
```

[check_ipa.py](tools/check_ipa.py) 检查 ZIP 完整性、iPhoneOS arm64、标识、资源、数量、签名状态和摘要。更换素材后用旧包跑校验可能失败。先核对构建提交，别删校验来绕过报错。

## 第七步　验收时对照证据

| 要回答的问题 | 去哪里看 | 通过表现 |
| --- | --- | --- |
| 是否真的跑了目标机型 | `device.txt` | 显示 iPhone 15 Pro 模拟器 |
| 界面是否能操作 | [SLUITests.swift](Tests/SLUITests.swift) 和 `ui.txt` | `testSpaceAndStudy` 显示 passed |
| 是否实际写入、解码、恢复 | `checks.txt`、[Check.swift](App/Check.swift) | 判分、错题、FSRS、四科交卷、重读、导入和恢复的断言完成 |
| 页面布局 | home、cloud、night、practice、cards、exam、knowledge 对应的 PNG | 日夜都清晰、云层发生变化、主动作可见、正文没有被悬浮按钮压住 |
| 真机效果 | 用户设备上签名安装后的操作记录 | 实际启动，触感、播放流畅、内存和功耗另测 |

**接手者可以亲手重做的五次操作**

1. 日常打开学习，底部刷题。内测 4 首题是英语单选，选 A，提交，看见「正确」。退出重启再看学习记录。未来替换第一题时连同测试样本一起核实。
2. 翻开一张卡，点「良好」。检查待背数量和该卡下一次到期状态。进模考答一题，关掉页面再进入，检查作答和计时。
3. 新建空间，把一个入口拖到中下部，改三种尺寸，完成并重启。再拖动后取消，对照上次完成时的位置。
4. 新建中文随手记，输入两行，保存。检查「继续」和资料库搜索。换空间再回来检查相互独立的最近列表。
5. 断网刷题、查看含公式的解析、背卡。再试深浅色、减弱动态效果、后台返回、键盘收起。发现问题记录机型、系统、复现步骤、前后截图和提交值。

**失败时先找第一条真正的错误**

| 现象 | 优先定位 |
| --- | --- |
| `stripTypeScriptTypes` 不存在 | 确认终端实际使用的 Node 版本。此项目 CI 使用 24 |
| 新页点开回到总览 | 对照 Tool.id、value 和 StudyPage 的 switch。确认代码文件进入生成的目标 |
| 拖动跟手差 | 看 DragGesture 的坐标空间，核对编辑前后同一控件的中心位置与可移动边界 |
| 关闭重开后恢复默认 | 查原始 JSON 是否能解码和是否出现只读提示。先留副本，再定位新增字段或类型 |
| simulator 步骤失败 | 找第一条 error、失败测试行、失败截图及 `build/uitest.log`。缺 checks.txt 时先看 Debug 启动和断言。模拟器不可用时先查运行时列表 |
| 图标仍是旧的 | 看 Media/Icon.png、AppIcon 生成目录、本次提交、包内编译资源和设备构建号。先不要卸载有数据的应用 |
| IPA 打不开 | 先区分下载到的是 Actions 压缩包、真实 IPA 还是 GitHub 登录页。校验通过后再查签名和设备安装状态 |

## 第八步　私有发布与回退

1. 用户只让开发时，到本地或已授权的验证范围即可。得到发包授权后，确认目标仍为 `li2nengnai/SL` 且可见性为 Private。不要把构建放进旧 ZSB、公共网盘或其他外部服务。
2. 进入 [SL Releases](https://github.com/li2nengnai/SL/releases)，按构建编号给新包取独立标签，例如 `iphone-build-4` 已被占用。标签指向测试通过的确切提交。若分支有后续改动，先定位对应提交再建标签。
3. 创建草稿，上传 `SL-ios-unsigned.ipa` 和 `SL-ios-unsigned.ipa.sha256`，写明系统最低版本、改动、测试范围、已知限制、SHA-256 和未签名状态。核对附件名字、大小、摘要，再作为预发布发布。私密性取决于仓库本身，预发布标记只说明阶段。
4. 回读标签和附件，用登录过的账号验证下载地址。交付时给直接链接、本地文件、校验值、使用限制。当前 IPA 需用自己的签名工具签名安装。自签后的摘要会变化，发布摘要校验在签名前做。不要要求用户把 Apple 密码、证书或私钥发到对话里。
5. 如果改坏了，先备份用户数据。在独立修复分支用 `git revert` 加具体提交号 生成可审查的回退，或只修复出错的那一处。验证兼容后发新编号。保留原发布和历史，勿强推。旧程序可能读不懂新版存档，未验证前不要直接降级覆盖。原 ZSB 使用独立标识，无需重装。
6. 下次交接写明已交付的提交、构建号、证据和真机尚未验证项。维护 [PROJECT_MEMORY.md](PROJECT_MEMORY.md) 的文件索引，长期有效的信息放这里。不要将个人内容、原始日志或私钥放进文档。

### 实际可用的基准

内测 4 的应用代码为 [3917746](https://github.com/li2nengnai/SL/commit/3917746097e7d83ef508b1a4d9dbb0b6dc69d105)，[本次构建与测试](https://github.com/li2nengnai/SL/actions/runs/50200693288) 和 [私有发布页](https://github.com/li2nengnai/SL/releases/tag/iphone-build-4) 可交叉核对。当前指南、截图与示例随仓库单独提供，不会进入 App。

- SL 1.0.0 (4)，`com.li2nengnai.sl`，iOS 17+，arm64，未签名，4,946,509 字节。
- SHA-256 为 `5e5a941d520430b12bd7ee302aa7fefff8eb2a1079e20f85dca1e29cd563a2ce`。
- 已通过原生编译、学习引擎、自检、iPhone 15 Pro 模拟器交互和包校验。尚无实体 iPhone 安装和能耗测试证据。
