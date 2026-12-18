# SL 项目记忆

SL 想让个人、学习和创作共用一个可以自由布置的空间。Sharkode 是质感参考。SL 拥有独立的页面和交互。用户指定使用 v5 亮色循环云海，名称为 SL。

## 文件

- `Media/Cloud.mp4` 为本地视频素材，`Still.jpg` 用于首帧和减弱动态效果，应用图标是独立创作的单朵黑白涌云。
- `App/SL.swift` 负责桌面、编辑和工具启动。空间模型在 `App/Library.swift`。资料库在 `App/Panel.swift`。主操作默认在底部，长按空白进入编辑。位置用相对坐标保存。
- `App/Learning.swift` 负责本地学习进度与 JavaScriptCore 调用。原有判分和 FSRS 来自 ZSB 的 e641fdd 版本。只有公式排版使用随包 KaTeX，页面与交互使用 SwiftUI。
- `Engine/Study.json` 为内置学习资料。来自旧应用的分享包手动选取后才合并，按唯一标识跳过重复条目。
- `Tests/SLUITests.swift` 通过 iOS 控件完成操作。`App/Check.swift` 只在调试用模拟器编译。启动检查请运行私有工作流 SL iPhone。

## 交付边界

SL 使用独立的应用标识。旧版学习记录保留在原应用中。ZSB 分享包的内容与 SL 自己的进度备份是两种文件。前者合并，后者经过确认后替换学习进度。空间布局、照片和随手记保存在应用沙盒内，移除应用前请先另行保留重要内容。

后续先依据 iPhone 真机反馈调整布局与播放功耗，再单独规划电脑配对、Agent 通信和学习记录迁移。任何联网发送都需要用户主动操作。

