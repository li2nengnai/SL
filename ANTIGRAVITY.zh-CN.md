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

不碰云海素材、学习数据、原配对、备份、签名和发布流程。不推送、不公开、不付费、不自行打包。内容包更新不替换原生代码。新版界面需要另行构建高于 Build 8 的同签 IPA，保留原应用覆盖安装。

## 验收与交付

1. 在 iPhone 15 Pro 画幅对比明暗、长标题、大字体、减弱动态、空列表、刷新失败、键盘和单手触达。检查切换空间、随手记、学习返回、设置、资料库搜索、组件增删移动与重开恢复，确保不同空间互不影响。
2. 执行 git diff --check、python tools/experience-structure-check.py。Windows 可运行 node build/preview.cjs 和 node build/check-preview.cjs，后者依赖原有本机预览与 Chrome。涉及缩放时跑 node --test tools/test_sl_remote_viewport.mjs。原生测试在 Tests/SLExperienceUITests.swift，本轮新增首页打开、收起与位置检查，仍未运行。仅在有授权的本地 Mac 和隔离模拟器时按 tools/experience-apple-check.sh 验证，不触发付费 CI。
3. 请给出实际改动、前后截图、可复现检查、剩余风险和回退点。区分 Windows 离线演示、iPhone 模拟器、iPhone 15 Pro 实机。没有原生帧率、网络延迟和真机证据就注明未测。
