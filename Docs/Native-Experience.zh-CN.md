# SL 原生体验 · 本地候选

这是 **Build 8 的隔离合入候选，尚未编译成可安装的 IPA**。以当前手机使用的 Build 7 源 `ea8402cef2bbb381aaf51ddae1ca8c6f9e348cab` 为父，复用夜间 R2 的动效、专注和编排。正式工作树、线上主分支、目前手机、学习记录、电脑更新配对/服务和原云海素材均未改。编排新增独立文件；专注复用原来的学习字段。系统活动扩展与主 App 同为 1.0.0(8)，主包 ID 不变。

## 在 Windows 先看

从这份工作区双击 `tools/experience-preview/index.html`。没有服务器，不会连 GitHub 或读取实际学习档案。可切换手机尺寸、日夜、大字体、减弱动效和降低透明度。从页面右上进入「编排」，用鼠标拖放或箭头移动，用下拉框改大小/位置，最后保存；可以撤销一步、取消或复原本页。以 JS 自己的本地空间保存，不能和手机同步。这是交互样片，灵动岛、玻璃折射、系统字体和滚动手感不是真机证据。沿用 SL 的原画静帧，不用新云海。

Windows 验证命令：

    node tools/experience-preview/check.mjs
    python -X utf8 tools/experience-structure-check.py
    Push-Location Engine; try { node prepare.mjs } finally { Pop-Location }

浏览器 QA 的截图和结果位于 `build/experience-preview-qa`。其 Chrome 实际文件 URL、进程管道、隔离测试浏览器资料夹均不连接常用浏览器，也不启动调试网络端口。最后一条学习引擎命令在本候选的 Engine/ 目录内执行；输出在忽略的 build/，不接触个人学习记录。

## 本次原生改变

- 首页按钮、桌面组件、次要操作与布局进入/落位动效有统一质感。iOS 26 + 支持 API 的编译器用 SwiftUI Liquid Glass；旧 iOS 用系统材质；降低透明度/加强对比有不透明底，减少动态取消位移和弹跳。以导航和操作用玻璃，不给长文本和列表铺玻璃。
- 「计划与专注」通过真实 ActivityKit 与内嵌 WidgetKit 扩展请求系统实时活动。App 内计时继续可用，系统窗口清零由日期驱动；进程被挂起时不能保证准秒收尾，回到 App 用同一个完成时刻只补记一次。主动提前停止不记完成。无网络、无远程推送、不申请额外 Apple 账号。
- 「万物可变」为现有页面加可编排区块：主页页头、原自由桌面、主操作；面板和学习页的页眉、原功能内容、快捷去处。允许移动、调整宽度、靠左/居中/靠右、松手落位、撤销上一步、取消、保存与复原。这是**参与布局的功能组件块**，目前不支持自由覆盖、拆散任一答题控件，系统表单选择器/警告框仍由系统管理。首页原来能自由摆的单个组件保留。大字号时自动用全宽以避免遮挡；原来的页面数据不移除。编排时看得到真实内容如何落位，但普通内容输入与业务保存先暂停；取消后原文字草稿仍在。
- 在页面已打开的情况下编排本身不调用学习/导航业务动作。设置独立写本机 `PageLayouts-v1.json`，单页复原不清空其他页；坏文件保留，正在编辑的内容明确不落盘。正常打开学习功能原有的历史/进度行为不改变。新 XCUITest 仅在 DEBUG 模拟器以随机 UUID 使用隔离演示目录。

### 路由覆盖

| 所在位置 | 作用范围 |
| --- | --- |
| 首页 | 每个空间分别保存；版式编辑不替代已有单组件编辑 |
| 面板 | 最近、空间设置、资料库、全部空间、添加到桌面、主按钮 |
| 学习 | 学习总览、刷题、背卡、模考、学习记录、错题本、知识库、计划与专注、信息演练、AI 工坊、导入与导出、院校参考、学习偏好 |
| 内容/编辑子页 | 随手记/工具、记忆卡编辑、知识详情/编辑/关联练习、院校详情、模考报告、历史答案/重练、错题组选练/单道重练、函数实验室 |
| 不变 | iOS 自带文件/照片选择器、权限弹窗、确认对话框、外部网页 |

## 下一次 Apple 原生验收（本次未运行）

在获准的 Mac 和仅测试的模拟器运行 `bash tools/experience-apple-check.sh <iOS simulator UDID>`。这会跑 Swift 模型、生成 Xcode 项目、无签名构建、确认已嵌入活动扩展，再跑新增与原有学习回归 XCUITest；不签名、不产 IPA、不上传。用 iPhone 15 Pro 与一个小屏设备再验 iOS 原生光玻璃、稳定/低动态、深浅/增强对比、长文本、大字号和 VoiceOver。进入专注→回桌面/锁屏→看系统实时活动和过期→回 App，只记一次；系统关闭实时活动仍能在 App 内完整使用。真实 iPhone 安装须使用能保留并重新签名所嵌 Widget 扩展的安装方式；当前全能签是否确实保留扩展、能否正确签装尚未验证。

官方参考：[自定义 Liquid Glass](https://developer.apple.com/documentation/SwiftUI/Applying-Liquid-Glass-to-custom-views)、[动效](https://developer.apple.com/design/human-interface-guidelines/motion)、[无障碍](https://developer.apple.com/design/human-interface-guidelines/accessibility)、[ActivityKit](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities)、[WidgetKit 日期倒计时](https://developer.apple.com/documentation/widgetkit/displaying-dynamic-dates)。

## 私有 Build 8 编译与用户验收

- 私有工作流保持一个手动入口，固定到专用 release ref；最多一个标准 macOS 26 作业、24 分钟、禁止复跑同次运行，不推送主分支。只有用户批准且现场确认无付费、免费算力和存储够才运行。先跑隔离的 Foundation 配对持久化、Swift 模型和模拟器测试，通过后才构建和上传两个文件（未签名 IPA + SHA256，一天）。同一个脚本检查私钥、签名、配对与自定义数据不被打包，并验证主 App 和唯一的专注扩展均为预期的无签名 iOS arm64、版本一致。既有的脚本仍禁止嵌套代码；只有独立 Build 8 审计允许固定 Widget。
- 手机端需像以前一样使用本人原来的兼容签名和覆盖安装方式，主应用 ID/签名团队必须一致，先保留 Build 7 和学习备份，不卸载、不先恢复备份。iOS 需要分别正确签名专注扩展和主 App；只签主 App、删掉扩展或换团队不可视作验收通过。当前未证明全能签能正确处理本扩展，若不支持先保持 Build 7。
- 安装后只在原 iPhone 上确认：学习记录还在；「电脑更新」显示已配对、原按钮仍可用；首页能进入编排、缩放/移位并重新打开仍保留；开启「计划与专注」，切回桌面或锁屏看灵动岛/锁屏活动。再看浅色、深色、减弱动态效果和大字号。浏览器预览未证明实体机的玻璃、系统活动或签装。
- 无 GitHub 的备份路径：授权 Apple Silicon Mac 上用 Xcode 26、XcodeGen 2.49.1、Node 24 和 OpenSSL 3，运行上面的隔离模拟器脚本，使用相同 arm64/iOS device 构建参数，并对新产物运行 `tools/sl_bridge_build8_focus.py` 的 precheck/pack/verify，按组织者批准的本机签装流程交付。软件可在本地编译，不依赖对 GitHub 发布或公开仓库；这里尚未在实体 Mac 上运行。
