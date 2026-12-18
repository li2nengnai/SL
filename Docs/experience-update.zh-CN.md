# SL 体验更新（本地候选）

- 入口：桌面右上「选项」→「体验更新」。从「文件」选 `Examples/experience-update.v1.json`，先对照当前和将应用的资料库间距，再确认。回资料库可见宽松间距，重启后保留。选「退回上一版体验」会显示目标体验版本或 App 内置样式；确认才退回。
- 这是离线体验数据更新，不是 IPA 更新器。没有联网源、不查网络，也不接收原生代码、网页、脚本、链接、云视频或学习内容。已有 Build 4 没有入口，仍需一次经验证的新签名 IPA。改 Swift、增加系统能力或扩展继续走签名 IPA。未来启用联网源前，需要确认服务及授权，并验证真实来源（例如用 App 内置公钥验签）；JSON 格式检查不是签名。
- 数据包最大 4 KB，只接受 `format`、`schema`、`revision`、`minimumBuild`、`density` 五个键。密度只有 `standard`、`spacious` 两个内置选项。严格检查字面 ASCII 且无转义的字符串、单层结构、无前导零的十进制整数；拒绝重复或转义字段、额外键、嵌套、尾随内容、旧版或不兼容版本。输入只能描述已有展示选项。
- 数据只写应用沙盒 `Library/Application Support/SL/ExperienceUpdateState.json`。确认后原子写入；写失败保留当前体验。正常回退会保留已接受的最高版本，同版或更旧的包不能重用。遇到损坏或不兼容缓存，会使用内置样式并告知无法核实曾用版本；不会覆盖原缓存，直到用户主动应用下一份有效体验包才重新记版本。
- 文件读取与写入只在用户主动操作时执行，不改 `Spaces.json`、照片、学习记录、系统外观、云海或任何正式发布设置。

## macOS 验证

在候选工作树根运行（不会写项目文件）：

```sh
scratch="$(mktemp -d)"
swiftc App/ExperienceUpdates.swift tools/test_experience_update.swift -o "$scratch/sl-experience-update-probe"
"$scratch/sl-experience-update-probe" Examples/experience-update.v1.json
```

接着在 iPhone 15 Pro 模拟器或真机从「文件」导入同一样本：取消预览不变；应用后资料库变宽松；退出重启仍保留；退回前能看到目标；确认后恢复；再导入相同版本会提示旧版本。另试损坏包、离线、辅助大字号、VoiceOver 的成功与错误回执，以及深色。检查原桌面布局、云海和学习数据不变。Windows 的结构检查与脚本行为对照不能替代 Swift/iOS 实测。
