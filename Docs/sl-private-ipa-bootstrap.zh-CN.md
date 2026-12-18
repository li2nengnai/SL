# SL 一次性私有 IPA 构建预案（未上线）

发行候选从 91e017b0a62e4379ac7a32ecddc04e55c51ec58b 分离；该基线此前 Swift 和 iPhone 模拟器已通过，但本次新打包流程没有在 Xcode 或真机运行。本流程只供已批准的私有发行分支，不覆盖 main，不用 r3 只跑假源的 CI 冒充打包。首装后的热更仅切换资料库内置标准/宽松间距，不改云海、代码、学习进度、空间布局或签名权限。

## 一次同意三个范围

1. 本人在 Windows 非同步私人目录生成／备份加密的内容签名钥。口令由本人在 Git Bash 现场输入，助手不得代输或读取；只输出或传输公钥、内容包和摘要。
2. 只将审过的“资料库间距”签名包写入 li2nengnai/SL 私有 main 的 ExperienceUpdates/latest.slx。发布前核对该路径和实际远端头，不推其他正式代码或文件。私有发行分支才含一份完全同字节的包和五项公钥 plist；不包含私钥、密码、设备码、GitHub App 私钥或长期 token。
3. 仅在以下三件事都核实后批准一次私有作业：仓库的实际读者符合“仅本人”；Actions 本月**免费计算额度**足以覆盖 18 分钟上限，**免费 artifact 存储**也足以覆盖 IPA 和 SHA 留存三天（与 GitHub Packages 共用，账单显示可能延迟）；并确认账号没有有效付款方式，或已有同时覆盖本轮计算和存储的 **0 付费硬停止**。仅邮件预警不算，当前显示 $0 支出也不算；不能确认就不跑，不新增或调整账单/预算设置。[GitHub 用量规则](https://docs.github.com/en/billing/concepts/product-billing/github-actions) · [硬停止说明](https://docs.github.com/en/billing/how-tos/set-up-budgets)。有仓库读权限的人均可读 [Actions 产物](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/download-workflow-artifacts)，不擅自移除读者；通过后只保存上述两件产物三天，链接只给本人。不自动重跑、不改可见性、不签装、不创建 GitHub Release。

## 本人保管签名钥

- 此钥不是 GitHub App 私钥，也不是全能签证书。先选非同步、非项目、非临时的 E 盘空目录，本人确认不在共享盘、Junction、云同步和 Git 下。用 Windows Get-Acl 确认所有者；取 [Security.Principal.WindowsIdentity]::GetCurrent().User.Value 为当前 SID，方可对这个新空目录用 icacls 显式仅给本人 SID 和 SYSTEM（S-1-5-18）继承到文件的访问并关闭宽权限继承，再读回确认。目录已存在、权限未知、还有 Users/Authenticated Users/Everyone 等其他访问时先停，不覆盖旧密钥。管理员可改 ACL，因此还要口令加密。
- 从 Windows 开始菜单打开普通的 **Git Bash** 窗口（不是聊天终端、Codex、录屏或远程共享的窗口）；若启用 trace/xtrace 先关闭（set +x）。运行 test -t 0 && test -t 1，失败就停。先设 umask 077（不能替代上面的 ACL），核实私有目录里目标文件还不存在、不是链接。执行 openssl genpkey -algorithm ED25519 -aes-256-cbc -out '<本人 ACL 私有目录>/signing.encrypted.pem'；在 OpenSSL 窗口两次手输新口令，字应不回显。不得将实口令放参数、变量、管道、剪贴板、聊天或日志。回显、提示不加密/写入失败、没法确认独占目录权限，就取消；不降级为明文。
- 用另一件本人控制的离线加密介质备份加密 PEM，口令和钥分开保存。检验离线备份能在本人终端导出**相同公钥**并核指纹，不输出私钥。丢钥/口令需新 IPA 轮换公钥，不可靠旧包恢复；没核好备份就先不发。
- 本次在 Windows Git Bash/OpenSSL 3.5.6 的交互 PTY 实测了输入、再输入、重新打开临时假钥，合成口令未回显，结果有效且临时钥已清。真实窗口和真实目录 ACL 仍需获批后现场验证。仅用 openssl pkey -in <加密钥> -pubout -outform DER 导出真正公钥；下一步参考[封包指南](sl-content-live-preflight.zh-CN.md)，首包 minimumBuild 必须严格等于这一次 CFBundleVersion 且大于当前 Build 4，不要把本地示例数字 5 当正式值。

## 构建范围和停止条件

- 工作流只接受手动、本人账号、私有 SL、release/sl-private-content-bootstrap-20261218、首次作业；输入是经批准的完整 checkout SHA、实际构建号和首包原始 SHA‑256。工作流名与现有 .github/workflows/iphone.yml 对应，确保未来默认分支已有手动入口；只替换发行分支的 recipe，不合 main。开始前核远端 exact、所有潜在额外 workflow 和只读访问范围。
- 只在新的 DerivedData 内链接。Xcode 禁签加 Apple [链接器 -no_adhoc_codesign](https://github.com/apple-oss-distributions/ld64/blob/main/doc/man/man1/ld-classic.1) 只避免**新产物**带 ad-hoc 签名，不剥离旧签名、不绕开 iOS 正式签装。若 Xcode 实际不支持或 codesign 没能明确确认“未签名”，停止不重跑。Python 在 staging 和归档读取 thin arm64 Mach-O 真设备 iOS 平台、禁止签名装载命令、加密装载、模拟器与其他可执行；不把测试伪头当真机可执行。
- 首包核批准哈希、签名、公钥、恰当构建号与序号；严格要求两个输入与精确 checkout 的已提交文件逐字节同。构建端没有私钥，只在归档副本写五项公开配置，不改变 Xcode 的原 app 文件。ZIP 检查每个路径、重复、别名、链接、异常元数据、本地和中央记录、CRC；真实归档核五项 plist 和构建号。原 tools/check_ipa.py 照样校验源资源与既有学习数据。全过才输出 SL_PRIVATE_UNSIGNED_IPA_PASS、checkout/build/两份摘要并保存两件产物。下载时对照本轮 SHA 与真实文件，不看文件名猜。hook、CI 及真机任何异常都停，不擅自回传或复跑。
- 本轮仅做本地纯验证、合成 Mach-O 和 ZIP 元数据，不生成 IPA、不装机。Swift、正式项目、原检查器与云海未变。后续真配置和签名包需重新冻结，再核验才发起。

## 复验及手机端回退

本地运行 python -B -m unittest discover -s tools -p 'test_sl_*.py' -v，指向本机 OpenSSL3（可设置测试用 SL_TEST_OPENSSL）；node --test tools/test_content_hot_update.mjs；bash -n tools/build_private_content_ipa.sh。普通本机直接运行打包脚本应立即拒绝，不会进入 Xcode。

- 旧 SL 先在「空间设置 → 学习备份」导出，在「文件」确认备份存在。**直接覆盖且数据都在，就不要恢复**；恢复会以备份替换现有学习进度，不是合并。个人空间布局和照片不包含在学习备份。保持旧安装、用同一全能签签名身份与原应用 ID 覆盖；遇到签名不匹配、要求先卸载或出现两个图标就停，不绕过信任限制。新版先查已有学习数据与布局，再连 Github。
- 「断开此设备」只清本机的 GitHub 授权，不等于撤销服务端授权，也不会改变已应用的间距。「退回」只退资料库间距，不恢复学习数据、不自动重放同一线上包；下次生效需要更高的已签 revision。断网或检测到 GitHub 授权失效时不应用新包，保留当前间距。如果是**更新账本损坏且冷启动**，原文件不覆盖、不清除；暂用实际还能读到的本地间距，若没有可用本地记录则用 App 内置标准间距，UI 应标明真实来源并禁用更新、导入、应用和退回。此时不能承诺保留上一回的线上样式。
