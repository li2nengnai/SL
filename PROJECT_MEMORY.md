# SL 项目记忆

2026-12-19 的空间打磨工作在 codex/sl-space-polish，App 源码 722bbf8，基于本地 2ddd685 原生只读远程候选。未合入、未发布、未签装。请先看[最新交接](HANDOFF.zh-CN.md)和[验证范围](DEVELOPMENT.zh-CN.md)。Windows 预览保持离线合成。下方为历史记录。

用户确认手机可以看到 Windows 主屏，电脑勾选允许后可操控。初版窗口的手机画面回执约 100 到 300 毫秒，当时 Tailscale 直连约 33 毫秒。已按用户授权重启「SL 远程电脑」，启用 DXGI、手机跟手指针和慢网降画质。相同自动画质、每次采集后间隔 24 毫秒，本机 GDI 与 DXGI 采集加压缩中位数分别为 38.3 和 6.4 毫秒，不含网络和手机渲染。24 项 Python 测试和隔离回环测试通过。新版流畅度、外网切换和新资料库入口仍需独立验收。详见[开发指南](DEVELOPMENT.zh-CN.md)。

2026-12-19 更新。独立工作树 `.local/SL-device-link` 接入了 Build 8 产品源码。本人真机已安装 Build 8 并成功从电脑更新。Windows 桌面「SL 开发助手」已验证私有 ZIP 与 IPA 得到同一份包，本人已确认 iPhone 收到 Taildrop 传送的 Build 8 IPA。同一 Wi-Fi 和外出网络未分别完成长期测试。iPhone 自动重试改动尚未编译或安装。当前交付方式见[开发指南](DEVELOPMENT.zh-CN.md)，下文内测 4 为历史记录。

SL 想让个人、学习和创作共用一个可以自由布置的空间。Sharkode 是质感参考。SL 拥有独立的页面和交互。用户指定使用 v5 亮色循环云海，名称为 SL。

## 工作目录

2026-12-18 起，SL 在 `E:\AI\AI_Storage\01_Projects\跨Agent\SL` 独立开发，与 Zsb 平级。保留原有 Git 历史和私有远端。进入本机项目先看[交接提示词](HANDOFF.zh-CN.md)。原有网页素材整套归到 `Prototypes/CloudWeb/`，保留相对路径。旧预览和迁移前的源码包留在 `.local/Archive/ios-7332b6f/`。本地目录整理没有改变内测 4 的应用代码、数据格式或 IPA。

## 文件

- [开发指南](DEVELOPMENT.zh-CN.md) 记录了接手顺序、代码示例、数据兼容、检查、私有发包和回退。指南中的练习按需选用。
- 内测 4 使用提交 `3917746`。工作流 `50200693288` 已通过 iPhone 15 Pro 模拟器交互与学习自检。拖动手势使用全局坐标，避免组件跟手时位移减半。真机体验仍待验证。
- `Media/Cloud.mp4` 为本地视频素材，`Still.jpg` 用于首帧和减弱动态效果，应用图标是独立创作的单朵黑白涌云。
- `App/SL.swift` 负责桌面、编辑和工具启动。空间模型在 `App/Library.swift`。资料库在 `App/Panel.swift`。主操作默认在底部，长按空白进入编辑。位置用相对坐标保存。
- `App/Learning.swift` 负责本地学习进度与 JavaScriptCore 调用。原有判分和 FSRS 来自 ZSB 的 e641fdd 版本。只有公式排版使用随包 KaTeX，页面与交互使用 SwiftUI。
- `Engine/Study.json` 为内置学习资料。来自旧应用的分享包手动选取后才合并，按唯一标识跳过重复条目。
- `Tests/SLUITests.swift` 通过 iOS 控件完成操作。`App/Check.swift` 只在调试用模拟器编译。启动检查请运行私有工作流 SL iPhone。

## 交付边界

SL 使用独立的应用标识。旧版学习记录保留在原应用中。ZSB 分享包的内容与 SL 自己的进度备份是两种文件。前者合并，后者经过确认后替换学习进度。空间布局、照片和随手记保存在应用沙盒内，移除应用前请先另行保留重要内容。

后续先依据 iPhone 真机反馈调整布局与播放功耗，再单独规划电脑配对、Agent 通信和学习记录迁移。任何联网发送都需要用户主动操作。
