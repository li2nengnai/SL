# SL 电脑更新候选：私网桥接

这是隔离 Build 6 源码，不是已签名 IPA。原生「电脑更新」单独在设置中，已有 GitHub「体验更新」/间距不改。数据只写 Application Support 下排除设备备份的 SLPrivateBridge/State-v1.json；不读写学习记录。先导入 Windows 生成的配对文件，并核对 Windows 独立显示的配对码，以后点一次「从电脑更新」。显示真实布局与推荐各自是否更新；缓存记录损坏时不覆盖，报不可读；正常失联保上次通过的卡片。当前版本只支持内置左右/上下两种合成学习总览和两种服务器建议，不收发个人资料、不下载或执行 Swift、网页或脚本、不更新 IPA。正式新界面/系统代码仍需签装。

## 边界

原生 Network.framework 只向配对配置中的 Tailscale IPv4（100.64.0.0/10）及高位 TCP 端口发一次固定 HTTPS GET。没有 URLSession/全局 ATS 或系统信任改动；由系统 Security 框架验证私有根到叶的两级证书、IP SAN、证书生效时间；还固定叶证书 DER SHA-256，TLS 最低 1.2，不允许系统默认 CA、网络补证书、HTTP、重定向或跨源。首次导入只接受严格格式，用户从可信 Windows 屏幕输入代码；不是从和配置同一来源复制。更新包的 Ed25519 公钥在配对文件中，签名覆盖精确字节与协议域，版本单调；服务器回退用新递增版本重新签发，旧号无条件拒绝。 TLS 证书过期、轮转或设备重注册时，先由本人更新 Windows 配置，然后可在 SL 重新核对配对文件；仅允许同一发布签名公钥，保留上次已验卡片和版本上限。签名身份改变时不自动接纳。没有自动续签或绕过权限。日志不含密钥。

Windows 电源和 Tailscale 需在线。临时服务只在确认允许后，使用独立本机、权限受限、不同步的目录中预先准备的值，运行 tools/sl-bridge-private-run.mjs --start-private-window <本机绝对配置路径> <已审核运行指纹>。实际 socket 来源必须是用户确认 iPhone /32；每条连接和每次请求都与本机 Tailscale 身份表核对稳定 ID、节点钥、归属、在线状态和到期时间。HTTP 头不能提供设备身份。只允许此节点通过匹配接口向一个端口发单一路径，不更改现有防火墙、共享 tailnet ACL、Serve/Funnel、Exit Node、系统启动或网站，不开放公网。Windows 防火墙拦截时停报，不能点系统的宽放行。临时运行自动 15 分钟关闭，当前没有常驻或自动启动。严禁把配置文件、生产私钥、证书和真实数据提交仓库。没有使用先前的 GitHub Ed25519 私钥。

## 受控准备/每个文件的固定格式

- 配对 JSON：规范排序的无空格 UTF-8，字段 host / leafSHA256 / port / rootDER / signingKey / version；签名公钥为 32 字节 Base64，CA 为 DER Base64，叶指纹小写 SHA-256。配对码为此文件规范字节 SHA-256 的前 12 位，只由本人在自己 Windows 屏幕核对，不能把它当密码或代替手机节点门禁。配置不携带任何私钥。
- Windows 临时服务的本机配置：规范排序 JSON，仅 host / phone / port / tsExecutable / nodeID / nodeKey / owner / signingKey。nodeID / nodeKey / owner / signingKey 分别与 Tailscale 节点稳定 ID、节点公钥、本人和专用签名公钥匹配；不要抄其他设备。
- 同目录 server-chain.pem 是包含 IP SAN 的叶+根（两级）、server-key.pem 是测试/正式专用 TLS 密钥；发布签名钥独立持有，禁止挂在进程上或复用旧钥。真正生成、保管、配对和开始对 iPhone 运行需另行给出本机确认；本轮未做。可用 service 模块的 canonical / seal 在单独可信签署工具中生成 current-release.json（仅 layout / mode / revision / signed 字段），signed 是整个二进制/UTF-8 规范信封的 Base64。原子换这个文件即可部署，应用中的推荐由当前后端算法重新核对，不把纯 HTML/代码塞进包。

## 自验与下一步

Windows 运行 Node 24 tools/sl-bridge-service.test.mjs；断网和其他失败用私有临时 CA 的真正 TLS 回环复现。Python 3.12/cryptography 仅用于生成合成测试证书，无生产用途，不安装依赖。测试实际完成 A(左右，r1) → A(上下，r2，推荐原样) → B(上下，r3，改推荐) → 停服保住 r3 → 原端口 A(上下，r4) → B(左右，r5，两个同时改)。还验假身份、错主机/IP SAN、错根、错针、错签、低号/同号异包。Windows 测的是传输协议/后端及独立参考客户端，不等于 Apple 端已编译，未出 IPA，未上真机。可在已授权的 Mac 用 swiftc App/SLBridgeContract.swift App/SLBridgeHTTPS.swift tools/sl-bridge-apple-check.swift -o <临时文件> 然后实际运行该文件，接着编译 iOS App，实体 iPhone 对同一已签装 Build 6 复测。核对首次本地网络许可，Wi-Fi/蜂窝均可在本人 Tailscale 中验证。最后做 A/版式/B/停服/恢复的完整手动验收，记录 App build、缓存回退和服务日志，不做倚赖 GitHub Actions 的后端发布。

## Build 6 前置，与旧的 GitHub 包分开

现有 Build 5 在线的已签 rev1/minimumBuild5 不变。Build 6 运行时仍接受这份旧包，且保持原 GitHub App、仓库、公钥、版本地板及回退逻辑，但严格的 IPA 封装门不接受用 minimumBuild5 作为 Build 6 的首包。未来得到明确签包授权后，只在单独私有发行候选的 Release/BridgeBootstrap.build6.slx 准备 rev1 / minimumBuild6 / spacious，由本人 Windows 入口用已有 GitHub 更新签名身份离线签（不解锁给别人，不把口令、密钥送到云端）。以同一个已可信公开钥验签，并让新发行脚本的 Build 6 预检选择该路径、锁定产物 SHA 和精确提交；保留原封装门与原发行脚本，不能推这个包到 main 当 latest.slx。首包是发行预检输入，不替换在线 feed。tools/test_sl_bridge_bootstrap.py 的假钥双包已测试这两条轨道。

## 本人电脑配对与测试状态

真实部署前把已审运行器和最少配置/证书拷贝进本人 Windows 的独立非同步 NTFS 目录，普通用户不能读写这个目录及文件，也不能通过上层权限置换；不要直接从共享开发目录运行。本人证实当前批准的 iPhone 与 Windows Tailscale 地址后，以审定工具 sl-bridge-pair.mjs --make-public-pair <受保护的本机绝对配置路径> <已审核运行指纹> 只生成 SL-pair.json（含公钥，不含秘密）；它严格检查根/叶、IP 和当前 OS 适配器，只输出在本人 Windows 现场核对的 12 位码。仅将文件送到自己的 iPhone「文件」，不把短信/聊天中的短码和配对文件一起转发。手机导入是保存，首次点更新才验证电脑。
Windows 安全自验可运行 tools/sl-bridge-win-guard.test.ps1，仅创建自己一次性的假文件，检验实有网卡、错 IP、开放文件读权限、可被置换的上层目录；未查询任何其他未授权设备。真实重启回归使用两个不同 Node 子进程在同一回环端口读出不同推荐结果，Layout 相同；它验证进程更新/原端口对接，算法仍是当前 A/B 两套内置策略，不代表把全新的后端代码部署到生产。
授权 Mac 可运行 bash tools/sl-bridge-apple-check.sh，使用已有 Swift 编译器及 Python cryptography，先检查同一 Swift 存储/签包/响应解析以及合成学情 canary 原字节，然后让 Apple Network.framework 与本机假证书服务做真 TLS（再测错指纹拒绝）。不连接真实 Windows/手机，不生成或发布 IPA。Windows/Linux 这轮没有 Apple 工具链，所以上述 Apple 入口未执行，实体 iPhone 仍要单测。


## 同一配置、同一证书与独立完整性核对

浏览器/聊天消息不能替代安装者核对代码。真实试用时先把已经双审的 5 个运行模块按版本清单复制到只允许本人/SYSTEM/Admin 的本机根目录，再从独立 PowerShell 对实际文件算 SHA（不用这些待运行的模块来作第一次自证）。文件名 ordinal 顺序是 sl-bridge-pair.mjs、sl-bridge-preflight.mjs、sl-bridge-private-run.mjs、sl-bridge-service.mjs、sl-bridge-win-guard.mjs；每行「实际小写 SHA256 + 一个空格 + 文件名 + LF」的 UTF-8 再求 SHA256，应与交付给本人的运行指纹相同。该运行指纹是命令必需参数，不能从待启机器旁的未验证文本里抄。受保护目录不能是同步盘，不用仓库开发目录直接运行。运行器额外核实际启用的 Tailscale 服务/桌面客户端同目录及官方签名，拒绝被普通用户读写替换的配置、未取得批准的 /32 或私网地址缺失，不启任何网络策略。

配对工具调用 sl-bridge-pair.mjs --make-public-pair <绝对本机 server 配置> <已独立核对的运行指纹>。从和运行器完全相同的配置与实际 server-chain.pem 派生 host、port、根 DER、叶指纹和发布公钥，不需要使用生产签名钥。它生成手机只读用的 SL-pair.json，加上只留本机的 SL-pair-receipt.json（绑定手机节点、配置、证书、签名者和配对字节）。先单独把 12 位码在 Windows 屏幕给本人核对。正式窗口参数是同一 server 配置和运行指纹；已有配对和回执从不自动覆盖，值过期/换端口/设备重注册/换证书都先停，需本人在新的受限 staging 下重新核对并生成一对文件。真实启动会再次校验手机当前公开节点信息与受保护回执。Windows 本机测试已先拒错端口、换签名公钥、换叶证书以及换 iPhone 节点/地址，再通过 exact 配对；没有开启真机窗口或读取生产钥。

## 独立 Build 6 本地发行入口

tools/build_sl_private_bridge_local.sh 只允许本地、无 remotes、显式审批提交的 release/sl-private-bridge-build6-* 干净分支；CI 明确拒绝。它独立于旧 workflow。先由本人在 Windows 的离线签署工具确认单独首包（rev1 / min6 / spacious，同原 GitHub signer），在私有发行分支加且仅加 Release/BridgeBootstrap.build6.slx，旧线上 latest.slx 保持不变。固定新首包与沿用的 Release/SLContent.plist 两个 SHA，不传账户、生产私钥、口令。
从这个干净私有分支执行：

    bash tools/build_sl_private_bridge_local.sh preflight <完整提交SHA> Release/BridgeBootstrap.build6.slx <首包SHA256> <公开配置SHA256> <本机OpenSSL3绝对路径>

只有真正获授权的 Mac 已装 Xcode/XcodeGen/Node 时，才把 preflight 换成 unsigned 并再添加仓库外规范化的全新本地输出目录。它从已审核提交创建无网络 scratch checkout，不安装工具，保持 Mach-O 真未签严格校验、签名包/build/op 原门、IPA 内容核对和实际产物 SHA；仍输出未签 IPA，需要本人用原方式签装验收。Linux 已用同一脚本、临时 fake key 与两个假的隔离包执行 preflight 正例；替换成旧源、错误 SHA、checkout 漂移及 CI 均拒绝。没有执行 xcodebuild、真实签包、打包或发布。
