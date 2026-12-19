# 给 Antigravity 的 SL 前端交接提示词

请直接接手我的私有 iPhone App「SL」，在现有 SwiftUI 里打磨样式和交互，完成修改、验证与交接。SL 是个人数字空间，核心是「随心变换，自由生长」。日常、学习、创作都有自己的空间，学习只是其中之一。

## 先接对版本

- Windows 请直接打开工作树 `E:\AI\AI_Storage\01_Projects\跨Agent\SL\.local\SL-space-polish`。目录名沿用旧名称，当前分支是 `codex/sl-window-picker`。正式根目录的 main 和旧的 18751 网页都不是本轮效果。不要从私库重新克隆后直接开工，本轮只在本地。
- 在该工作树先看 AGENTS.md、HANDOFF.zh-CN.md 顶部、project.yml、git status -sb、git log -5 --oneline、git worktree list。用 `git merge-base --is-ancestor 93687cf HEAD` 验证包含这次 UI。记录当前 HEAD，保留本地修改和之前的所有成果。干净时从当前 HEAD 新建自己的本地样式分支，避免覆盖他人工作。不要切回 main、强制重置、清理 build 或改其他工作树。
- 基线依次是 8892d5f（撤下函数实验室、资料库二级目录）、f8b9e38（独立只读单窗候选）、93687cf（本轮远程入口和首页展开）。项目仍未合到 main，手机上的 Build 8 没有 App 内远程。不要把候选说成已装机。

## 最新交互要求 · 主屏幕原地打开

点击「查看主屏幕」（用户说的「查看主页面」）后，直接在当前远程页用电脑桌面替换点阵区域。从首页组件展开时，沿用已经打开的面板。不要再弹一层窗口、跳转新页面或要求二次点击。连接中、失败和重试都在原位显示。断开后回到当前远程页的待机状态。

原生和 Windows 预览都按此验收。预览只显示合成画面，「查看主屏幕」不要再复用「体验缩放」的跳转。保留「选择窗口」的独立列表和必要的配对核对。

## 先看效果，再改原生

直接打开本工作树的 build/SL-Preview/index.html。在资料库点远程电脑，或给地址加 #remote。点资料库「远程电脑」右侧的加号，回到首页再点组件，可比较两种打开方式。看 build/proof 下的 remote.png、remote-home.png、windows.png、device.png、remote-dark.png，以及 home.png、settings.png、library.png。它们是 Windows 网页截图，电脑、窗口和画面都是合成的。模拟的是已配对布局，真实首次打开应显示「核对电脑」。

- 优先打磨远程页。参考我给的三张 Sharkode 截图里的空间感、细腻材质、动效节奏、拇指够得到的圆角底部面板。保持 SL 原创，沿用暖白、黑白、少量玻璃、点阵飘带和现有云海。不要搬运鲨鱼、标志或文案。保持主操作突出、次操作安静，没实现的功能不要放假按钮。
- 接着统一首页、各空间、设置和资料库的行高、字号、对齐、留白、按压反馈、过渡和返回。减少误触与闪跳。保留原生导航、系统图标和个人桌面，不堆卡片。不要把 SL 改回 ZSB，不恢复函数实验室。
- 首页已放置的远程和学习工具、主按钮和「继续」可以在当前空间上方展开，再拉高。学习用「返回空间」退出，避免误滑丢失操作。随手记支持半屏和展开。资料库仍可全屏打开远程和学习。保留长按编辑、计数、链接、空间切换原有语义，收起后回到原空间原位置。不能覆盖用户布局或让删除的组件回来。
- 重点文件为 App/SL.swift、App/Tools.swift、App/SLGlass.swift、App/Panel.swift、App/SLPageLayout.swift、App/SLRemotePreview.swift、App/SLPrivateRemotePanel.swift、App/SLRemoteRibbon.swift。只改需要变动的展示层。点阵仅在闲置入口活动，弹面板、进入后台或减弱动态时暂停。实况画面已有独立刷新范围，别让帧更新重绘整页。
- 本机预览适配源在 build/preview.cjs、build/remote-landing.js、build/remote-landing.css，验证脚本是 build/check-preview.cjs。这些文件仅本机保留，依赖已有的 E:/SL-Desktop-Preview。改源后在当前工作树运行 node build/preview.cjs 重新生成，别直接编辑生成的 HTML 或修改外部旧预览服务。实际交付必须包含对应的 SwiftUI。

## 保留边界

不启动真实共享，不改浏览器远控、Windows 服务、Tailscale、远程协议、配对、权限或输入。不连接真实画面到网页，不做自动连接。只读单窗只能选电脑允许的窗口，失败不得退回整桌面。保留核对、移除确认、离开和后台断开。遇冲突优先保留远控基线。详见 Docs/SL-Private-Remote-Viewing.zh-CN.md。

保留云海素材、学习数据、原配对、备份、签名身份和现有发布流程。原生界面更新需要新 IPA，「电脑更新」和体验包只能更新受信内容。完成开发和验收后按下方流程交付。只执行用户已授权的私库推送、构建和传送，缺少授权时一次说明待确认的分支、提交和操作。不得付费、公开、合入 main、打标签或创建 Release。

## 验收与交付

1. 在 iPhone 15 Pro 画幅对比明暗、长标题、大字体、减弱动态、空列表、刷新失败、键盘和单手触达。检查切换空间、随手记、学习返回、设置、资料库搜索、组件增删移动与重开恢复，确保不同空间互不影响。
2. 执行 git diff --check、python tools/experience-structure-check.py。Windows 可运行 node build/preview.cjs 和 node build/check-preview.cjs，后者依赖原有本机预览与 Chrome。涉及缩放时跑 node --test tools/test_sl_remote_viewport.mjs。原生测试在 Tests/SLExperienceUITests.swift，本轮新增首页打开、收起与位置检查，仍未运行。有授权的本地 Mac 和隔离模拟器可按 tools/experience-apple-check.sh 验证。私库构建遵循下方费用限制。
3. 请给出实际改动、前后截图、可复现检查、剩余风险和回退点。区分 Windows 离线演示、iPhone 模拟器、iPhone 15 Pro 实机。没有原生帧率、网络延迟和真机证据就注明未测。

## 完工后推送 GitHub 私库并更新 IPA

1. **锁定交付版本。** 本地检查通过后，核实 origin 的推送目标是 `li2nengnai/SL`，并在 GitHub 确认仓库仍为 Private。用 `git branch --show-current` 确认当前是本次独立开发分支。只暂存本次文件，检查 `git diff --cached --stat` 和 `git diff --cached --check` 后提交。记录 `git rev-parse HEAD` 的完整 SHA。首次推送还要审查此前仅在本地、会一同上传的提交和文件。排除个人数据、密钥、签名材料、配对资料、设备备份、build 产物和 IPA。
2. **只推送该分支。** 将下文占位符替换为实际值。执行 `git push -u origin HEAD:refs/heads/<本次分支>`，再用 `git ls-remote origin refs/heads/<本次分支>` 确认远端 SHA 与交付提交一致。禁止强推或覆盖他人更新。提交冲突、目标或可见性不符时暂停推送并报告。推送成功后给出私库分支和提交链接。普通推送不会触发当前的 iPhone 工作流。
3. **从同一 SHA 构建。** 先查已安装版本和历史构建号。新包的 App 与 SLFocusWidget 构建号必须一致、高于 8 和现有安装版本且未用过。沿用 `tools/build.sh`，它先检查干净检出和内容源，再在 Engine 目录运行 `node prepare.mjs`，最后构建并验包。不要直接改生成工程或复用 Build 8。以下路径选一条即可。
   - **本地 Mac** 有授权且环境可用时，在该 SHA 的干净检出中使用 Xcode、XcodeGen 和 OpenSSL 3。执行 `SL_BUILD_NUMBER=<新编号> bash tools/build.sh`，再执行 `bash tools/sim.sh`。版本化产物在 `build/SL-Build<新编号>/`，模拟器记录在 `build/checks/`。
   - **Windows 配合 GitHub Actions** 仅在确认本次私有 macOS 运行不会产生费用时，打开 [SL iPhone 工作流](https://github.com/li2nengnai/SL/actions/workflows/iphone.yml)，手动选择刚推送的分支，勾选 **Run iPhone simulator checks**。核对运行的 HEAD SHA。现有工作流仅提供模拟器开关，脚本默认用 8 加工作流运行序号生成构建号，按产物核实。无法确认免费且没有可用的授权 Mac 时，保留已完成的源码交付并写明 IPA 尚未构建。
4. **验证后再交付。** 等待 arm64 构建和 iPhone 15 Pro 模拟器检查都成功。工作流会先上传 IPA，后跑模拟器，不能只看见附件就发包。下载同一次运行的 `SL-iphone` 和 `SL-checks`，分别解压到独立目录。核对测试日志、实际执行用例和截图。保留 `SL-ios-unsigned.ipa` 与同名 `.ipa.sha256` 文件相邻，在同一 SHA 的源码根目录执行 `python tools/check_ipa.py "<产物目录>/SL-ios-unsigned.ipa"`。签名前记录 SHA-256、大小、构建号。用「SL 开发助手」的「选择 ZIP / IPA」再核对原始 ZIP 或 IPA、App 与 Widget 标识和内容源。任何检查失败都停止发包，修复后从新提交重新验证。
5. **更新手机。** 已获本次传送授权时，用「SL 开发助手」点「发到 iPhone」，通过 Taildrop 传送已验过的那一份。保留旧包并先备份学习记录。手机收到的是未签名 IPA，由本人在全能签沿用原签名身份、原应用标识及 Widget 覆盖安装。不要卸载旧版，不要移除扩展，不索取证书、私钥或密码。遇到要求卸载、改标识或丢弃数据的提示立即停止。
6. **回报交付与真机结果。** 给出私库分支、完整 SHA、构建运行链接或本地构建记录、IPA 路径、Build 号、签名前 SHA-256 和检查结果。分别标明已推送、已构建、已验包、已传送、已安装和真机已验证的状态。安装后核对旧配对、学习记录、桌面布局、云海、首页组件展开和返回。主屏幕原地显示与单窗切换只在获准的真机共享环境验证。未验项目明确标出，保留上一个可用版本和备份。
