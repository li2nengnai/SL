# SL 内私网远程查看候选

## 单窗口候选 f8b9e38

参考 Sharkode 的[窗口选择](https://github.com/challmy/Sharkode/blob/ed9a4f624f1165409e0ef5bc7ab6dfbff173deaa/Phone/PhoneApp.swift#L1795)及[Windows 采集](https://github.com/challmy/Sharkode/blob/ed9a4f624f1165409e0ef5bc7ab6dfbff173deaa/Windows/desktop_windows.go#L105)，按 SL 本地只读授权模型独立实现，没有引入其代码、服务或资源。参考项目有[个人非商业许可](https://github.com/challmy/Sharkode/blob/ed9a4f624f1165409e0ef5bc7ab6dfbff173deaa/LICENSE.md)。

本地入口是 tools/sl_window_share.py。只在本人明确启动时使用。需要原设备设置文件、独立远程查看根证书、叶证书链、对应私钥，证书与私钥均为 PEM。参数分别为 --settings、--root、--chain、--key。程序不生成证书，不更改原配对，不读取电脑更新的签名材料。缺少独立远程凭据时无法启用。不要使用测试证书。

1. Windows 端本地列出已有的普通窗口，本人选择允许的序号并明确确认。只共享选定窗口。终端关闭或 Ctrl+C 即停止。与旧原生查看候选共用专用 18756，不能同时占用。浏览器操控继续独立运行。
2. 已核对电脑的原生 App 选择「远程电脑」里的「选择电脑窗口」。手机只看到获准窗口的应用名、标题和最小化状态。按名称或标题筛选，点选后还原最小化窗口。只接收该窗口图像，可换窗、缩放和断开。没有鼠标键盘控制，也不会启动新应用。
3. 新协议 sl.remote.windows.v1 复用旧版身份、TLS 和单连接校验，要求精确协商。列表只发送临时 ID，刷新作废。选择后按帧应答，换窗命令代替下一帧应答。窗口流帧间暂停为 30 毫秒，旧固定源仍为 100 毫秒。暂停值不等于实际延迟。选窗等待上限 120 秒。
4. PrintWindow 按窗口句柄绘制，失败不回退整屏。测试使用两扇已绘制、完全遮挡的自建窗口，取色、关闭和最小化恢复通过。离屏 Tk 窗口曾返回白色内容。硬件加速、受保护或无响应窗口可能空白或断开。切换用合成图像和本地隔离 TLS 回环验证。没有传送真实桌面，未在 Apple 设备或真实网络运行。以下内容为原先的固定源查看候选。

目标：资料库中的「远程电脑」仍是普通桌面组件，能放到选定空间、拖动和移除，不自动出现。远程页由原生 SwiftUI 显示，不依赖 Safari。真实查看与离线缩放示例分开。

## 现在可审的能力

- App：手动粘贴远程专用配对资料，然后输入电脑窗口独立显示的 12 位核对码。只保存公开证书资料；用 iOS 本机 Keychain（不随 iCloud 同步），有独立的重新核对和移除。按「连接电脑 · 仅查看」才尝试连接；切后台、离页、超时、信任失败都会断开并清空应用持有画面，无自动重连、无录屏保存、不发送控制指令。「大画面」扩大实际取景框并保持「仅查看」与顶栏断开；退出恢复切换前的缩放和位置。
- 协议：仅目标为所配对 Tailscale IPv4 的 TCP 18756，固定 WSS 路径；Apple 握手结果须实际选中固定子协议，缺失或不同则不标连接、不收图、不发 ACK。iOS 原生 TLS 使用单一专用根、IP 证书验证、精准叶证书 pin，禁止系统根回退和证书网络拉取。配对投影只接收 6 个严格规范字段，拒绝借用「电脑更新」或普通地址。证书失效须明确重新核对；没有静默换证。
- Windows：隔离组件只提供查看协议与公开配对资料生成函数，不启动端口、不抓屏、不许输入。真实接入时同时要求原批准 iPhone 的 stable ID、账号、真实 socket 对端、原配同一 Tailnet /32 与已选 Windows Tailscale 网卡。Windows 身份回调复验失败即断开；只会取得用户明确选的一个显示来源，撤回共享立即断开。不相信 HTTP 转发头或同账号中的其他设备。读包只有单帧回执，现阶段不实现控制。
- 不改旧 18755 浏览器远控、18754「从电脑更新」、旧配对/密钥、Git 主分支和学习文件。新候选没有真实捕获、真实密钥、启动器、自启、防火墙/Tailnet 管理变更或用于真实节点的监听记录。

## 可重复的检查

在干净隔离工作树执行：

```text
python -B -X utf8 tools/test_sl_private_remote_view.py
python -B -X utf8 tools/test_sl_private_remote_loopback.py
node --test tools/test_sl_remote_viewport.mjs
python -B -X utf8 tools/test_sl_remote.py
```

新试验只用随机生成的合成证书、127.0.0.1 随机端口和本机内存 JPEG。检查持续三帧与逐帧应答、授权/设备/网卡的结构门禁、未启用/错设备/主机/路径/协议/明文/错证书、已连接期间撤回、仅一个显示源和二客户端互斥、异常指令拒绝、超大帧、保持兼容旧样本。两套 WSS 本机测试不等于 Apple Network.framework、真实网卡或本人真机。Apple 原生 UI 有未配对/错误校验/重开仍无连接的用例，需在新建 iPhone 模拟器、无真实配对环境运行既有体验验收入口；Apple 验收包含同入口合成画面的大画面几何、返回前的倍率及顶栏断开、纯策略与真实 Apple Network.framework 回环的准确/缺失/错误子协议（后者仅验证握手，不替代 TLS 真机）。切后台中断/真 TLS、原生手势和 App 切换器遮蔽要在 macOS/iPhone 验证，本 Windows 无 Xcode/Swift。

## 上真机前还缺的步骤

1. 另做 Windows 正常本人前台入口，绑定已审原 iPhone 配置但不改旧服务；先选显示来源、明确开始查看。读取真实身份、使用实际屏幕与部署都是单独审批。把隔离服务接到已获授权的本机画面提供者，不自动切换画面，不把测试用布尔准许当真实设备证明。Windows 发布前必须从实际指定的受保护 TLS 文件句柄证明证书链/叶与配对投影一致，证书及绑定初始化来源待独审。
2. 以全新远程观看专用 CA/叶证书在 Windows 本机受保护目录离线准备该端口，不使用原更新签名密钥或现网域名。电脑本机显示 12 位核对码；配对资料可单独给本人。同名专用证书不是信任凭证，必须真实采用手动核对后的精确根和叶。不给用户安装系统 CA 或忽略警告。
3. 用私有免费受审 Apple 流程编译、本人全能签基于相同 App 身份覆盖，保留既有 SL 数据。打开「远程电脑」，核对后由本人真正点击连接；端到端验证本人 iPhone 与电脑共享同一经过授权的选定源，验证离页、撤权、锁屏后再开这条路。现有 Build 8 的内容热更新不能引入这个新的原生界面。此候选未打包、不替代手机现装版本。
4. 只看闭环稳定后再评估现有手动操控许可如何安全复用。当前候选没有触控、键盘、远程执行或无人值守入口，不把旧浏览器控制伪装成已内嵌原生。

原生 API：[Apple Network.framework WebSocket](https://developer.apple.com/documentation/network/nwprotocolwebsocket/options) · [Apple Keychain device-only storage](https://developer.apple.com/documentation/security/ksecattraccessiblewhenunlockedthisdeviceonly)。
