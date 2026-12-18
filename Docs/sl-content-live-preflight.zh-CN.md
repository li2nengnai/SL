# SL 私有热更发行预检（本地）

本目录不是线上版；只在已验候选 91e017b0 的隔离副本新增两个预检脚本和本文，不改 Swift、正式项目、发布 workflow 或云海。真实 GitHub App 已安装到本人账号且仅 SL 只读（不重新授权，不读取票据）；工具使用本人批准提供的公开 Client ID 和已核实的数字 Repo/Owner ID。不会请求 GitHub，不自动生成私钥，不写 Git，也不会构建/签装 IPA。开发测试只创建并清掉加密的假密钥和不可安装的 zip 元数据样本。

## 用户获批后一次设置，不把密码给助手

- 内容签名钥不是 GitHub App 私钥，也不是全能签证书。用 OpenSSL 建一对 Ed25519 内容密钥。私钥仅作为加密的 PKCS#8 PEM，保存在本人 Windows 的非同步、非项目专用目录。建立明示的仅本人和 SYSTEM 权限，核验 ACL 未继承 Users/Authenticated Users/Everyone，并选择另一个本人掌控的离线加密介质备一份；两个副本均保持加密，口令由本人另存密码管理器或离线保存。检验备份能提取出相同公钥指纹（不打印私钥），遗失钥或口令会需要新 IPA 轮换公钥，不能靠还原旧包解决。管理员仍可控制系统，不以 ACL 替代加密。
- 首次透明地请用户确认三个范围：①由本人在本机输入并保管签名口令，允许辅助手续和公钥核对；②只向私有 SL 的固定路径发布一份验签资料库间距包，不合并其他代码；③用现有免费额度批准一次隔离分支私有未签名 IPA 构建，产物仅供本人使用、无公开 Release。三项仍未执行。若词句未涵盖其中一项，就停在对应边界。
- 一个真实公钥、一份首包和一个真实构建号才可拼发行配置。不要把调试代号或构建号 5 的测试值当成下一版真实版本。实际号须明确大于现用 Build 4，最终从 IPA 的 Info.plist 读回。若现有工作流用 run number，先在私有分支把实际构建号明确固定为已审批值；不猜流水线号。

## 本地命令流程（占位路径、构建号与修订号须替换；不包含私钥生成命令）

OpenSSL 需支持 Ed25519，例如本机现有 Git 附带 OpenSSL 3.5.6。PowerShell 下先把它的实际路径放到 $OpenSsl；Python 3.12 已本地验证。以下仅示例工作目录中应该已有的、经本人创建的加密 signing.encrypted.pem 和独立的暂存目录；不要把私钥放进暂存产物。加密钥口令只在用户可见的 OpenSSL 提示中输入；不得用命令行参数、环境变量、管道、聊天或日志传。正式工具不打开私钥，仅接收公钥 DER、待签字节和签名字节。

    & $OpenSsl pkey -in "<本机私有区域>\signing.encrypted.pem" -pubout -outform DER -out "<暂存>\public.der"
    python -B tools/sl_content_release.py configure --public-der "<暂存>\public.der" --floor 1 --out "<暂存>\SLContent.plist"
    python -B tools/sl_content_release.py prepare --revision 1 --minimum-build <已审批的真实构建号> --density spacious --out "<暂存>\to-sign.bin"
    & $OpenSsl pkeyutl -sign -inkey "<本机私有区域>\signing.encrypted.pem" -rawin -in "<暂存>\to-sign.bin" -out "<暂存>\signature.bin"
    python -B tools/sl_content_release.py --openssl $OpenSsl assemble --initial --prepared "<暂存>\to-sign.bin" --signature "<暂存>\signature.bin" --config "<暂存>\SLContent.plist" --build <真实构建号> --out "<暂存>\latest.slx"

实际私库只写 main:ExperienceUpdates/latest.slx 一项，连同包摘要、修订号与是否通过签名的审计记录。除经过确认的这一个封包，不推签名中间物、配置、明文钥、任何生产代码或私人数据。该 .slx 只有资料库间距，签名损坏、不兼容、太旧或同版本不同内容均不应用，撤回硬要求用新的修订号发布原密度，不把旧包回滚重放。达到安全可恢复的冷启动状态后，才能另行讨论正式代码的永久合并。

## 合入私有构建时最小变化（待审核/批准）

现有项目保持默认不联网。更安全的方式是在另一个**单独的私有发行分支**用已验证产品代码以及**主分支正常发行流程**组装；不能把 r3 的模拟器专用 .github/workflows/iphone.yml 整体并入，也不改 main 的发布流程。仅在自己的私有定向 build 中启用这些五个字符串：

- SLContentGitHubClientID（已授权并核对）
- SLContentGitHubRepositoryID（固定为现有私有 SL）
- SLContentGitHubOwnerID（固定为本人）
- SLContentMinimumRevision（此次审批的首包 revision）
- SLContentSigningPublicKey（经核验的生产公钥，非假钥）

在新构建拷到 unsigned staging 之后、生成 IPA 之前，确认应用未签名，再调用 merge-unsigned-plist-copy。该工具写**不同路径的 plist 副本**，保留原参数；它不能自行证明输入文件来自未签名 app，也不会直接改真机或包。Mac 发行 recipe 要先确认未签名（现有 CODE_SIGNING_ALLOWED=NO，加 codesign -dv/没有已有签名的守卫，再用临时 plist 替换自己的 unsigned staging 文件；不碰已签装文件）。保留已有云、资源、Bundle ID 与学习功能。原 tools/check_ipa.py 仍须通过；本工具 verify-ipa-config 只补核最终归档路径/指定设备平台与 Bundle ID、实际 build、五项与已批准公钥和包签名、是否已出现签名目录，不代替真实 Mach-O/发行核验。CI 不可读取本机内容私钥或任何真实 OAuth token；如需联动验包，将**公钥和已签非秘密的封包**仅交私有分支，或由构建下载者本机对 IPA 验证。无需给 GitHub App 写权限，不授权读其它仓库。

    python -B tools/sl_content_release.py merge-unsigned-plist-copy --info "<unsigned 原 plist>" --config "<暂存>\SLContent.plist" --build <真实构建号> --out "<不同路径>\Info.plist"
    python -B tools/sl_content_release.py --openssl $OpenSsl verify-ipa-config --ipa "<私有归档 IPA>" --config "<暂存>\SLContent.plist" --package "<暂存>\latest.slx" --build <真实构建号>

## 真机保数据与回退

- 先在旧 SL 的「空间设置 → 学习备份 → 导出学习备份」保存“文件”，确认文件存在；导出包含答题、模考、背卡、错题、知识笔记与学习偏好，不包含个人空间布局和照片。布局/照片重要则保留旧版和本人原始照片，另做备份；可用 [Apple 设备的 Windows 本机加密备份](https://support.apple.com/en-us/108967) 作为整机保护，但未确认全能签侧载容器能从该备份取回，不承诺。现装具体签名身份未查读，不需分享签名证书或 Apple 账号。
- 全能签签新版时保持当前旧版的相同 app identifier（应用 ID 前缀/同签名身份及 Bundle ID，若全能签当初重写了应用 ID，则以真正已安装身份为准）与受信条件。**不卸载旧 App**。覆盖时如果出现不同身份、无法覆盖、要求先卸载或变成两个 App，立即停止。Apple 的[更新测试](https://developer.apple.com/documentation/Xcode/testing-a-release-build)及[安装失败说明](https://developer.apple.com/library/archive/technotes/tn2319/)说明身份改变可能被拒；同一 Bundle ID 单独不是保证。不要绕过 iOS 的签装与信任限制。
- 新版获批签装后，先检查已有学习记录和布局再连 GitHub。SL 体验更新 → 连接 GitHub → 本人去官方页输入短码，回来点击一次。验证新密度、重复检查提示“已是最新版”、杀进程后的冷启、正确回退、断网仍保留样式。授权清除故障、真实撤权与外部服务边界只在获准测试并说明证据时验收。无需分享短码、token、密码；尚未在用户手机验证。
