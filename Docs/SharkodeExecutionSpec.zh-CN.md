# SkyLine V3.0 协同全量自研移植 · 颗粒级可执行规范

- **文档版本**：V3.0 Step 1 全量基线规范（对应工作树基线 `8e8f6b037567193f5cbcc41ef124730969c49a00`）
- **参考审计基准**：全仓文件级扫描参考仓 `299a509ee786139b1082290011d1c5ed727d001c`（991 个文件，逐文件核查 `Phone/`、`LiveActivity/`、`Widgets/`、`Shared/`、`Windows/`、`Peer/`、`Relay/`、`Cloud/`、`Experiments/Pilot/`，并交叉核查 `Mac/` 与 `Android/`）
- **配套验收账本**：与 [CollaborationChecklist.zh-CN.md](CollaborationChecklist.zh-CN.md) **77 组 / 331 条唯一原子编号** 严格 1:1 映射，零合并略写、零需求删减。
- **Route A 纯净自研声明**：本文档仅提取产品交互行为、量化时序阈值与状态机边界；SkyLine 所有数据结构、二进制/JSON 协议、SwiftUI/UIKit/CoreImage/Metal 视图与着色器、Windows Python/Win32 伴侣模块及命名体系均 **100% 原生自研**，严禁引入参考仓任何代码、素材、商标或第三方商业绑定。

---

## 一、全局架构融合总纲与硬红线守卫

### 1.1 总量核算与双向闭合公式

$$\text{总原子条目数} = 36\,(01) + 59\,(02) + 49\,(03) + 54\,(04) + 31\,(05) + 66\,(06) + 36\,(07) = 331\text{ 项}$$

$$\text{分批销号总和} = 40\,(B3) + 40\,(B4) + 31\,(B5) + 43\,(B6) + 36\,(B7) + 21\,(B8) + 39\,(B9) + 48\,(B10) + 33\,(B11) = 331\text{ 项}$$

另加 **Batch 2** 学习空间 1:1 视觉与动效补完（`A08` + `B01–B07` 共 8 项，对照 [ReferenceAudit.zh-CN.md](ReferenceAudit.zh-CN.md)），形成从 **Batch 2** 至 **Batch 11** 的完整交付序列。

### 1.2 16 组冻结路径零差异保障策略

1. **自动目录编译机制免改 `project.yml`**：`project.yml` 中 `SL` 主 Target 已声明 `- App` 整个文件夹为源码源。所有新增 iOS 模块统一创建为 `App/SL*.swift` 原生文件，XcodeGen 自动收录编译，**无需触碰冻结的 `project.yml`**。
2. **严守 `tools/check_ipa.py` 打包红线**：
   - **零新增 `WKWebView` 与零 `.html` 资源**：参考仓用于背景水波（`SharkWater`）与会话背景噪点（`ChatDither`）的 `WKWebView` + HTML 方案，在 SkyLine 中全部替换为 **原生 SwiftUI `Canvas` + `TimelineView` + CoreImage + Metal**，既杜绝 WebContent 进程内存开销，又完全符合 `check_ipa.py` 禁止 `.html/.tsx/.css` 进包的硬断言。
   - **零 ATS 白名单改动实现任意手动 IPv4/IPv6/DDNS 与自建中继**：`check_ipa.py` 严格锁定 `NSAppTransportSecurity` 仅含 `47.76.35.239` 与 `100.64.0.0/10`。SkyLine 所有自定义直连地址与私有中继均强制走 **TLS 1.3（`wss://` / `https://`）+ `URLSessionDelegate` 叶证书 SHA-256 指纹固定校验**（以及 `Network.framework` `NWConnection` DTLS/UDP 通道），在 iOS 17+ 下合法通过系统 ATS，无需修改 `NSAppTransportSecurity`。
   - **Debug 钩子严格编译隔离**：所有 UI 自动化辅助环境变量继续使用 `#if DEBUG` 包裹，确保 Release 未签名 IPA 二进制不含任何 `SL_CHECK_*` / `SL_VALIDATE` 字符串。
3. **两项涉及冻结路径的前置确认建议（供审核拍板，双路径均已完备设计）**：
   - **确认项 A（麦克风与语音识别 `Info.plist` 权限键）**：当前冻结的 `project.yml` 已声明 `NSCameraUsageDescription`、`NSLocalNetworkUsageDescription` 与 `NSSupportsLiveActivities`，但尚未写入 `INFOPLIST_KEY_NSMicrophoneUsageDescription` 与 `INFOPLIST_KEY_NSSpeechRecognitionUsageDescription`（注：`check_ipa.py` 并未禁止这两个标准隐私键）。
     - *若保持 `project.yml` 100% 零改动*：`App/SLRemoteVoice.swift` 启动音频采集前强制检查 `Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil`，缺失时不调 `AVAudioEngine.inputNode`（彻底杜绝 iOS TCC 闪退），自动无缝引导使用 **系统键盘原生麦克风听写（运行在系统键盘扩展进程，无需主包权限键）+ 电脑宿主端麦克风收音**；同时 `DesktopSpeaker` 电脑系统声音播放（`.playback` 会话）与五源附件（含 `PhotosPicker`、文件、剪贴板、已有相机权限）均完全不受影响。
     - *若您授权在 Batch 6 为 `project.yml` 单点补齐这 2 行隐私描述文案*：手机端进程内 `AVAudioEngine` `16kHz` 按住说话原声采集、`SFSpeechRecognizer` 流式识别、SkyDive 手机传音与 Pilot 手机端免提实时通话即可在真机满血直开。
   - **确认项 B（灵动岛 `LiveActivityIntent` 免开应用交互光泽按钮）**：现有冻结的 `Shared/SLActivityAttributes.swift` 与 `SLWidget/SLWidgetBundle.swift` 已预置 `phase`（8 态）、`dispatches`（9 态）、`attention`、`SLRemoteDeepLink` 与 `SLWidgetSnapshot`（支持小号/中号/锁屏组件）。
     - *若保持 `Shared/` 与 `SLWidget/` 100% 零改动*：`App/LiveActivityManager.swift` 与 `App/SLFollowNotify.swift` 直接复用现有 `ContentState` 即可承载双模式状态编排、`15min` 高优防冲刷锁、深链直达与多机摘要快照。
     - *若您授权在 Batch 9 最小化扩展 `Shared/` 与 `SLWidget/`*：可进一步在岛上直接嵌入 iOS 17+ `Button(intent: SLPolishIslandIntent())` 免拉起 App 交互光泽翻转按钮与正向 `.timer` 计时器视图。

### 1.3 性能不退化与 SkyLine 视觉体系自然融合

- **84 FPS · 9 ms 硬件解码快路隔离**：
  - `App/SLVideoDecoder.swift`（`SLV1` 26 字节二进制头 + `AVSampleBufferDisplayLayer` / `AVSampleBufferVideoRenderer` + `80ms` 延迟丢帧 + `1s` IDR 节流）作为纯粹的渲染快路保持零额外锁竞争。
  - 新增的 `EdgeFrost` 边缘毛玻璃采用独立后台 `actor` + `160ms` 节流将当前帧降采样至 `48×48` 模糊，绝不阻塞视频解码线程；局部放大镜在手指按住期间直接零拷贝采样 `displayedPixelBuffer()`；高频指标继续留在 `1Hz` 隔离的 `RemoteTelemetry`，严禁每帧触发 SwiftUI 视图树重算。
- **视觉语言统一（拒绝生硬照搬参考仓配色）**：
  - **远程与配对空间**：沿用 `App/SLRemoteTheme.swift` 的 **暖白雾瓷（`SLMistPalette` `#F7F6F2` + 12pt 微网格 / 深色 `#111110`）**、双层磨砂陶瓷容器（`SLCeramicPanel` 圆角 `28pt`、`SLCeramicInsetGroup` 圆角 `20pt`）与 **液态黑银焦点卡（`SLMercuryCard` `#0F0F10`）**。
  - **Canvas 会话中枢与状态语义**：摒弃参考仓的亮琥珀橙硬编码，采用 SkyLine 标志性的 **深曜石冷银底 + 翡翠透光（Emerald Glass `#2CA35C` / `#30B762`）在线与完成态 + 暖金珀待审批态 + 珊瑚红异常态**；iOS 26+ 在 `#if compiler(>=6.2)` 与 `if #available(iOS 26.0, *)` 双重守卫下启用原生 `.glassEffect`，iOS 17–25 采用高质感多层材质描边回退。
  - **与 5 宠物工作室 `SLStudioScene` 自然打通**：电脑宿主识别到的 Antigravity、Codex、DSH、豆包、Muse/Claude 会话状态同时喂给 **Canvas 会话中枢** 与 **首页/工作室 5 只宠物座席**，点击任一宠物座席即可一键切入对应 Canvas 会话或桌面窗口，实现真正的一体化原生架构。

### 1.4 SkyLine 原生自研文件拓扑（iOS + Windows 伴侣 + 自建中继）

| 端侧 | 文件路径 | 职责边界 |
| --- | --- | --- |
| iOS（现有扩展） | `App/Remote.swift`、`App/RemoteOverlay.swift`、`App/LiveActivityManager.swift`、`App/SLRemoteTheme.swift`、`App/SLVideoDecoder.swift`、`App/Panel.swift`、`App/Check.swift` | 远程主控制器协调、流媒体挂载、空间导航接入、现有协议兼容与 Debug 自检断言 |
| iOS（新建模块） | `App/SLRemotePairing.swift` | 多电脑设备架、扫码/链接/8 位短码配对、`20s` 在线探测、备注与吊销同步、外观/语言/指针试用/动效设置、公告与脱敏诊断（`P01–P05`、`P07–P08`） |
| iOS（新建模块） | `App/SLRemoteStage.swift` | `EdgeFrost` 毛玻璃黑边、磁性宽高比分隔条、多窗搜索/分组、`CompanionPreview` 并排副窗、多屏切换、遮挡安全横幅、圆镜+宽幅阅读条双模放大镜、帧截图预览流转（`W01–W05`、`W09`、`W12–W13`） |
| iOS（新建模块） | `App/SLRemoteInput.swift` | 64 深度合并发送队列、十态矢量光标与像素热点、`1/zoomScale` 恒定游标、12 手势触控板、`120ms->320ms` 进度环拖拽+双指接力、横屏左右双轨鼠标、全键位双层虚拟键盘+`⌘/Ctrl` 续租、外接键鼠、`PhoneInputBar`（`W06–W08`、`W10–W11`、`D04`） |
| iOS（新建模块） | `App/SLRemoteVoice.swift` | `RadioControl` 分裂胶囊、`-44pt/-34pt` 滞回上滑取消、`80s/10s` 倒计时、`RecordingHalo`、`TranscriptBalloon`、`DraftEditor`、`SentHistory` 加密双栏历史、`DesktopSpeaker` `24kHz` 48 采样交叉淡化播放器（`W14`、`I01–I03`、`V01–V02`） |
| iOS（新建模块） | `App/SLRemoteAttachments.swift` | 五源附件采集、`256KB` 断点分块上传队列、远端打开目录/剪贴板重写入/移除芯片、电脑文件夹反向图片与文档浏览器（`I04–I06`） |
| iOS（新建模块） | `App/SLAgentCanvas.swift` | `ModeMark` 双空间切换、工具接入诊断页、6 级自适应轮询、`Hero` 待办轮播、`AgentFan` 放射筛选球、`ChatPosition` 增量时间线、`AgentQuestions` 查找、原生 Markdown/代码/TSV 表格/工具卡 AST、`AgentDecision` 审批与多题问卷、11 档思考强度、`ForwardPanel` 选文纸飞机转发（`P06`、`G01–G11`） |
| iOS（新建模块） | `App/SLFollowNotify.swift` | Follow Window 三粒度关注、`ReminderBell`、`WatchDirectory` 对账、4 类事件静音、前台横幅、双轨推送注册、漏信补拉、全场景深链、灵动岛双模与 `15min` 高优锁（`N01–N07`） |
| iOS（新建模块） | `App/SLRemoteRoutes.swift` | `OpeningTrace` 6 里程碑计时、7 路 `ConnectionCard`、手动 IPv4/IPv6/DDNS + DNS 双栈检测、Tailnet 偏好、私有 `coturn` 节点绑定与三档策略、`pathPlanner` 中继无感切直连、`NWPathMonitor` 切网热迁、5 档后台驻留票据、个人统计账本（`R01–R08`、`C01–C03`） |
| iOS（新建模块） | `App/SLPilotAssistant.swift` | `VoiceChoices` 3D 发射台、SkyDive 实时传音、Pilot `720` 粒子三维球体、`2s` 预缓冲、多协议 Realtime 通话、分页回复、文稿 `60s` 强制人工审阅单（`V03–V05`、`G12`） |
| Windows 宿主伴侣 | `E:\SL-Desktop-Preview\companion\`（`sl_companion.py`、`control_core.py`、`companion_ui.py` 及新增 `sl_canvas_bridge.py`、`sl_watch_uia.py`、`sl_attachments.py`、`sl_audio_wasapi.py`、`sl_pilot_engine.py`、`sl_route_agent.py`） | 多显示器负坐标捕获、`WindowFromPoint` 遮挡检测、隐私黑屏（`WDA_EXCLUDEFROMCAPTURE`）、WASAPI 环回音频、256KB 分块落盘与 UIA 粘贴核验、Codex/Claude/ACP/DSH/Antigravity 会话桥与脱敏、后台窗口巡检、路由器 PCP/UPnP 映射与 VPN 分流助手、托盘/合盖电源租约、Pilot 快路/字幕/12 层涂鸦/18 步视觉+UIA+OCR 代理 |
| 自托管中继与网关 | `E:\SL-Desktop-Preview\deploy\relay_gateway\` | 一键 `coturn` 动态凭证部署脚本、双出站密文优先队列转发、Webhook / APNs 推送桥与可选流式 ASR 代理进程（`R08`、`C04`） |

---

## 二、331 条原子功能逐项可执行规范（01–03 章：共 144 项）

### 01 配对、多机管理、偏好与双主页壳层（`P01–P08`，36 项）

| 编号 | 原仓定位（仅行为参照） | 原版交互、量化参数与状态流转 | SkyLine 原生自研落点、接口与协同方案 |
| --- | --- | --- | --- |
| `P01-01` | `Phone/AccountEntry.swift:1-120`、`Phone/PairView.swift:1-95` | 首次无设备进入展示品牌欢迎卡、主配对按钮、链接/短码入口与右上角语言菜单；无需强制注册即可直接本地扫码配对。 | `App/SLRemotePairing.swift` `SLRemoteWelcomeCard`；沿用 `SLMistPalette` 暖白雾瓷卡片与 `SLMercuryCard` 主焦点卡，保留免账号局域网/Tailnet 直连第一公民体验。 |
| `P01-02` | `Phone/PairView.swift:96-248` | 请求相机权限：授权则启动实时取景；拒绝则原地展示跳转 `UIApplication.openSettingsURLString` 按钮并自动展开粘贴链接框；支持中途取消与闪光灯补光。 | `App/SLRemotePairing.swift` `SLQRScannerSheet`（封装已有 `NSCameraUsageDescription` 授权闭环），拒绝态自动聚焦 `P02-01` 链接输入栏。 |
| `P01-03` | `Phone/PairView.swift:249-340` | 扫码结果三路分流：① 电脑直连/网关配对 URL；② `24` 位十六进制私有中继绑定码；③ 跨服务器或未知格式二维码立即弹窗提示原因并允许重扫。 | `App/SLRemotePairing.swift` `SLPairingPayloadParser.parse(_:)`，严格校验协议头、主机指纹与中继节点码前缀，非法载荷给出具体中文诊断。 |
| `P01-04` | `Phone/PairView.swift:341-415`、`Cloud/enrollment.go:95-145` | 配对码有效期 `4m30s`（服务端 `5m` TTL），过期返回 `410` 提示电脑端刷新二维码；网络校验期间按钮进入加载态禁止重复触发。 | `App/SLRemotePairing.swift` `SLPairingSessionController` + 宿主 `sl_companion.py` `/pair/claim` 单次消费令牌与倒计时状态机。 |
| `P01-05` | `App/Remote.swift`（SkyLine 基线优势） + `Shared/StationKey.swift:1-85` | 叶证书 SHA-256 固定 + 客户端 Ed25519 私钥签发双端 Nonce 挑战串，凭据存入 Keychain（`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`）。 | 完整保留 `App/Remote.swift` 既有 `SL-R2-AUTH` TLS 1.3 指纹固定与 Keychain 信任链，扩展为多主机数组索引存储。 |
| `P02-01` | `Phone/PairView.swift:416-485` | 配对链接使用 `SecureField` 掩码显示防止录屏/旁人窥视，带“粘贴并连接”快捷钮，自动清理首尾空白、换行并拦截含非法认证段或重定向的 URL。 | `App/SLRemotePairing.swift` `SLPairingLinkField`，复用 `RemoteClient` 严格端点合法性校验器。 |
| `P02-02` | `Phone/PairView.swift:690-780` | 8 位绑定短码分段输入框：自动过滤连字符并转大写，第 8 位填满后 `200ms` 触发确认高亮与轻触反馈；回删任意字符立即解除锁定允许重输。 | `App/SLRemotePairing.swift` `SLSegmentedCodeInput(length: 8)`，支持整段剪贴板一次性粘贴自动拆格。 |
| `P02-03` | `Mac/BindingCode.swift:1-110`、`Windows/pair*.go`、`Cloud/enrollment.go:118-205` | 电脑端生成一次性邀请（含 `claim` 与 `poll` 双哈希及 4 位可视化 `CodeID`），手机提交 `claim` 认领，电脑 `poll` 收到手机公钥完成双向绑定。 | `App/SLRemotePairing.swift` `claimShortCode(_:)` + 宿主 `companion_ui.py` 生成 8 位 Base32 短码与 4 位核对码，局域网 UDP 广播/自建网关双通道认领。 |
| `P02-04` | `Phone/PhoneModel.swift:210-265`、`Cloud/update_notice.go:92-116` | 握手报文携带双端构建号与能力位图（`supportsLiveDrag / supportsCommandHold / supportsCanvas / supportsAudio`），遇旧版伴侣自动隐藏不支持控件并提示更新电脑端。 | `App/Remote.swift` `SLHostCapabilities` 握手协商结构体 + `sl_companion.py` `welcome.capabilities` 字段扩展。 |
| `P03-01` | `Phone/PairView.swift:486-575`、`Phone/PhoneModel.swift:85-160` | 多电脑设备架展示所有已绑定主机，当前连接主机标 `"当前"` 翡翠冷银胶囊，持久化 `activeHostID` 供下次启动直连。 | `App/SLRemotePairing.swift` `SLPairedHostShelfView` + `SLHostRegistry` 多机持久化管理器。 |
| `P03-02` | `Phone/PhoneModel.swift:161-209` | 设备列表展开或前台驻留期间，每 `20s` 并发轻量探测所有已绑定电脑在线状态（绿点在线 / 银灰离线 / 琥珀锁屏待机）。 | `App/SLRemotePairing.swift` `SLHostPresenceProber`（`TaskGroup` 并发 `1.5s` 超时探活，退后台即停）。 |
| `P03-03` | `Phone/PairView.swift:576-625` | 点击设备备注弹出重命名框，限制最多 `48` 个字符、剔除换行与控制符；清空保存即恢复电脑上报的原生主机名。 | `App/SLRemotePairing.swift` `SLHostAliasEditorSheet`，即时刷新列表、小组件快照与灵动岛 `hostName`。 |
| `P03-04` | `Phone/PairView.swift:626-689`、`Cloud/commerce.go:460-535` | 移除设备须经二次确认弹窗；确认后删除本地 Keychain 密钥、清理该机关注订阅、向宿主/网关发送 `unlink` 吊销，且前台每 `20s` 检查远端 `revoked` 列表自动剔除被电脑端移除的信任。 | `App/SLRemotePairing.swift` `unlinkHost(id:)` + `sl_companion.py` DPAPI 信任表即时吊销接口 `device_unlink` 与 `binding_state` 轮询。 |
| `P03-05` | `Phone/PairView.swift:350-405` | 同一 `hostID` 或主机名重装重绑时，更新叶证书指纹与签名公钥，原位保留该电脑的草稿箱、常用目录与画质路由偏好。 | `App/SLRemotePairing.swift` `SLHostRegistry.rebindPreservingWorkspace(...)`。 |
| `P04-01` | `Phone/PhoneModel.swift:620-715` | 草稿按 `<ApplicationSupport>/drafts/<hostID>/<windowOrSlotID>.txt` 二级目录独立存储，点发送瞬间写入 `.pending` 事务文件，收到确认后才删除，崩溃重启自动恢复。 | `App/SLRemoteVoice.swift` `SLDraftVault` 原子文件存储引擎，替代原先单内存变量 `commandDraft`。 |
| `P04-02` | `Phone/PhoneApp.swift:1410-1465` | 切换窗口时若旧窗口输入框已有草稿文字，底部弹出非阻断轻提示条询问 `"将草稿带到当前窗口"` 或 `"保留在原窗口"`。 | `App/SLRemoteVoice.swift` `SLDraftMigrationBanner`。 |
| `P04-03` | `Phone/PhoneModel.swift:266-340` | 按每台电脑独立记录 `lastWindow`（核对宿主本次启动 `bootInstanceID` 一致才自动恢复，防止宿主重启后句柄错乱）、`inputMode`、`videoQuality`、`routePreference`。 | `App/SLRemotePairing.swift` `SLPerHostPreferences` + `sl_companion.py` 启动生成随机 `instance_id`。 |
| `P04-04` | `Shared/Account.swift:1-95`、`Phone/PhoneModel.swift:40-84` | 本地路径与 Keychain 条目以当前工作空间/网关身份 SHA-256 前缀分区，切换身份时互不污染草稿、历史与设备记录。 | `App/SLRemotePairing.swift` `SLWorkspaceNamespace`。 |
| `P05-01` | `Phone/PairView.swift:781-875` | 外观支持 `跟随系统 / 浅色 / 深色 / 定时` 四档；定时默认 `22:00–07:00` 深色，正确处理跨午夜区间与时区/夏令时变更，到点平滑切换。 | `App/SLRemotePairing.swift` `SLAppearanceScheduleEngine`，与 `SLMistPalette` 深浅双色无缝桥接。 |
| `P05-02` | `Shared/InterfaceLanguage.swift:1-145` | 内置 `zh-Hans / zh-Hant / en / ja / ko / es` 六语种覆盖字典与 `.environment(\.locale)` 实时注入，切换后无需杀进程重启。 | `App/SLRemotePairing.swift` `SLInterfaceLocaleStore`。 |
| `P05-03` | `Phone/PairView.swift:876-910` | 默认输入方式二选一：`按住说话胶囊` 或 `虚拟键盘与触控板`，新连入远程桌面时按此默认值初始化底部操控舱。 | `App/SLRemotePairing.swift` `@AppStorage("sl.remote.defaultInputMode")`。 |
| `P05-04` | `Phone/PairView.swift:911-965` | 触控板灵敏度 `25%–125%`（步进 `5%`，默认 `55%`），设置页内嵌一块 `140pt` 高交互试用触控区与实时游标靶心，滑动即可当场感受增益变化。 | `App/SLRemotePairing.swift` `SLPointerGainTrialSheet`。 |
| `P05-05` | `Phone/PairView.swift:966-1035`、`Phone/DesktopCanvas.swift:30-87` | 虚拟指针缩放 `65%–200%`（步进 `5%`，默认 `100%`）+ 配色选择（`经典黑 / 纯白 / 翡翠冷银 / 海蓝`）+ 实时模拟背景预览卡 + `"恢复默认"` 按钮。 | `App/SLRemotePairing.swift` `SLPointerStyleTrialSheet`。 |
| `P05-06` | `Phone/PairView.swift:1036-1095` | 5 项独立布尔偏好：`背景动态`、`录音光晕`、`切窗光波`、`发送动效`、`触感反馈`，集中收纳于“动效与触感”分组并全局生效。 | `App/SLRemotePairing.swift` `SLMotionHapticPreferences` + 全局统一触感分发器 `SLHaptics`。 |
| `P06-01` | `Phone/AgentConversation.swift:2822-2870`、`Phone/PhoneApp.swift:320-410` | 左上角双空间流光徽标 `ModeMark`：每 `2s` 扫过一道 `1.92s`、`16°` 倾角银白微光，点击在 **Core 远程桌面** 与 **Canvas 会话中枢** 间切换并写入 `sl.remote.homeMode`。 | `App/SLAgentCanvas.swift` `SLModeSwitchMark`（纯 SwiftUI 线性渐变遮罩动画，零 WebView）。 |
| `P06-02` | `Phone/AgentConversation.swift:757-793` | 首次进入弹出 `214pt` 宽磨砂气泡 `"轻点标志切换远程桌面与 Agent 会话"`，含 `"不再提醒"`（持久化）与 `"好的"` 双按钮。 | `App/SLAgentCanvas.swift` `SLModeFirstTipPopover`。 |
| `P06-03` | `Phone/PhoneApp.swift:411-520` | 切换模式播放 `1610ms` 空间穿越过渡（减弱动态下 `180ms` 淡入）；切至 Canvas 时自动发送 `pause_media` 挂起远程视频/系统音频流省电，切回 Core 立即恢复原窗口流与键盘状态。 | `App/SLAgentCanvas.swift` `SLDualSpaceCoordinator` + `RemoteClient.setStreamSuspended(_:)`。 |
| `P06-04` | `App/SL.swift`、`App/Panel.swift`、`studio_handoff/SLStudioScene.swift` | 远程双主页与 SkyLine 首页动态草地、学习空间、5 宠物工作室共享边缘返回手势、顶部安全区与状态同步。 | `App/Remote.swift` 与 `App/SLStudioSeat.swift` 状态共享桥接，保持 `SLStudioScene.swift` 零改动。 |
| `P07-01` | `Phone/PhoneApp.swift:521-645`、`Cloud/main.go:130-152` | 连接阶段明确显示：建立加密通道 -> 挑战验签/待批准 -> 请求首帧 -> 电脑锁屏待解锁；若宿主连续 `18s` 未响应拉取，快速失败提示电脑离线而非无限转圈。 | `App/SLRemotePairing.swift` `SLConnectionStageBanner` + 网关/探针 `18s` 快速离线判定。 |
| `P07-02` | `Phone/PhoneApp.swift:646-720`、`Mac/PermissionGuide.swift:1-90` | 宿主上报缺权细分码（`screen_capture_denied`、`uia_input_denied`、`no_display`），手机端呈现对应图文排障步骤与 `"重新检测"` 按钮。 | `App/SLRemotePairing.swift` `SLHostDiagnosticCard` + `sl_companion.py` `health_probe` 权限自检字段。 |
| `P07-03` | `Phone/PairView.swift:1096-1140`、`Cloud/update_notice.go:90-116` | 当握手返回 `412 Precondition Failed` 或 `protocol_upgrade_required` 时，展示版本升级提示卡，同时锁定远控写操作但允许复制/保存本地草稿。 | `App/SLRemotePairing.swift` `SLProtocolCompatibilityAlert`。 |
| `P07-04` | `Phone/PhoneModel.swift:716-770` | 任何握手超时或中途断网均不关闭或清空当前草稿框，离线编辑实时落盘，重连成功瞬间自动点亮发送键。 | `App/SLRemoteVoice.swift` `SLDraftVault` 离线读写支持。 |
| `P08-01` | `Phone/PhoneApp.swift:721-810`、`Cloud/phone_announcement.go:1-97` | 顶部可关闭公告条（每 `90s` 低频检查可选网关 `/v1/announcements/ios` 或宿主通知），支持 `once / launch` 频次、`maintenance / release / service` 标签与点击展开原生 Markdown 详情页。 | `App/SLRemotePairing.swift` `SLAnnouncementBannerView`（无外部网关时静默返回 `204` 零报错）。 |
| `P08-02` | `Phone/PairView.swift:1096-1159`、`Cloud/update_notice.go:1-89` | 更新提醒支持可选新版本更新日志弹窗与 `minimumBuild` 强制兼容提醒，按 `revision` 记录已读。 | `App/SLRemotePairing.swift` `SLReleaseNoticeModifier`。 |
| `P08-03` | `Phone/PairView.swift:1100-1159`、`Cloud/feedback.go:1-156` | 意见反馈页：`1–2000` 字输入框、邮箱/电话校验、最多 `3` 张 JPEG 图片（限制 `<=32MP` 自动缩放）、提交至电脑宿主诊断收件箱或自建网关并可查阅历史记录与回复。 | `App/SLRemotePairing.swift` `SLFeedbackSheetView` + `sl_companion.py` 本地 `diagnostics/feedback/` 归档接口。 |
| `P08-04` | `Cloud/routes.go:130-145`、`Windows/canvas_redact.go` | 诊断日志收集需用户显式勾选授权，且内置全自动脱敏管线（剥离公私网 IP、证书原文、Token、API Key、剪贴板与键入文本），支持 `ShareLink` 导出检查。 | `App/SLRemotePairing.swift` `SLDiagnosticRedactor`。 |

---

### 02 桌面预览、多窗多屏、放大镜与全形态输入（`W01–W14`，59 项）

| 编号 | 原仓定位（仅行为参照） | 原版交互、量化参数与状态流转 | SkyLine 原生自研落点、接口与协同方案 |
| --- | --- | --- | --- |
| `W01-01` | `Phone/PhoneApp.swift:1470-1560`、`Windows/windows_list.go` | 打开选窗面板即时拉取最新桌面窗口清单；电脑进程图标按可执行文件哈希缓存，手机端 LRU 缓存避免重复传图。 | `App/SLRemoteStage.swift` `SLWindowPickerSheet` + `sl_companion.py` Win32 `SHGetFileInfo` PNG 图标哈希缓存。 |
| `W01-02` | `Phone/PhoneApp.swift:1561-1635` | 当前正在投屏的窗口置顶标 `"当前"` 徽标；自动按进程特征将列表分为 `"AI 与开发工作窗"` 与 `"其它应用窗口"` 两组。 | `App/SLRemoteStage.swift` `SLWindowGroupClassifier`。 |
| `W01-03` | `Phone/PhoneApp.swift:1636-1690` | 选窗抽屉顶部内嵌即时搜索框（匹配窗口标题与应用名，大小写不敏感），带一键清空叉号与无匹配窗口空态。 | `App/SLRemoteStage.swift` `SLWindowSearchHeader`。 |
| `W01-04` | `Phone/PhoneModel.swift:410-475`、`Windows/capture*.go` | 当目标 `HWND` 被关闭销毁时，宿主立即推送 `window_closed` 事件，手机暂停旧画面点击并弹出重选活跃窗口面板。 | `App/SLRemoteStage.swift` + `sl_companion.py` `IsWindow(hwnd)` 帧前校验。 |
| `W01-05` | `App/Remote.swift`（基线 `7f32e65`） + `Phone/PhoneModel.swift:476-525` | 每次切窗递增 `targetEpoch`，在新窗口确认回执且首帧带新 `epoch/sid` 解码上屏前，拦截一切画布坐标投递。 | 加固 `App/Remote.swift` 既有选窗门控并联动 `M03-01` 单次切窗确认光波。 |
| `W02-01` | `Phone/PhoneApp.swift:1695-1790` | 屏幕宽度 `>=850pt`（或横屏双窗并排模式开启时），右侧划分 `40%` 宽度渲染副窗口 `CompanionPreview`（`1fps` 独立快照流，折叠或退后台立即停流）。 | `App/SLRemoteStage.swift` `SLCompanionSidePreview` + `sl_companion.py` `preview_snapshot` 1fps 轻量通道。 |
| `W02-02` | `Phone/PhoneApp.swift:1791-1835` | 轻点右侧伴随预览窗，以 `250ms` 弹簧过渡将主舞台 `84fps` 视频目标与副预览窗口无缝对调。 | `App/SLRemoteStage.swift` `swapPrimaryAndCompanionWindow()`。 |
| `W02-03` | `Phone/PhoneApp.swift:1836-1890` | 支持从任意单窗口一键切换至 `"电脑主屏幕（整屏）"`，入栈记录原窗口 ID，顶栏显示 `"返回原窗口"` 胶囊供一键退回单窗。 | `App/SLRemoteStage.swift` `previousWindowStack`。 |
| `W02-04` | `Phone/PreviewGrid.swift:1-26`、`Phone/PhoneApp.swift:1891-1950` | 多窗口缩略图速览抽屉：展开时低频刷新各窗缩略图，关闭抽屉立即暂停缩略图拉取，按最近访问时间排序。 | `App/SLRemoteStage.swift` `SLWindowThumbnailDrawer`。 |
| `W03-01` | `Windows/displays*.go`、`Phone/PhoneApp.swift:1951-2010` | 枚举 Windows `EnumDisplayMonitors` 全部显示器：返回显示器 ID、名称、虚拟桌面矩形 `(x, y, w, h)`、DPI 缩放百分比与旋转角（`0/90/180/270°`）。 | `sl_companion.py` `list_displays` 命令 + `App/SLRemoteStage.swift` `SLDisplaySwitcherMenu`。 |
| `W03-02` | `Windows/input_windows.go` | 正确换算左侧/上方副屏负坐标（如 `x = -1920..0`）至 `SendInput` `MOUSEEVENTF_VIRTUALDESK`（`0..65535` 跨全虚拟桌面归一化）及 Per-Monitor DPI Awareness V2。 | `E:\SL-Desktop-Preview\companion\control_core.py` 虚拟桌面负坐标精确映射补丁与单元测试。 |
| `W03-03` | `Windows/displays*.go` | 监听 `WM_DISPLAYCHANGE` / 显示器拔插与分辨率变更，主动向手机推送最新显示器列表并校准当前捕获矩形。 | `sl_companion.py` 显示拓扑变更钩子 + iOS 动态重适配画布宽高比。 |
| `W03-04` | `Phone/PhoneModel.swift:485-530` | 切换显示器与切换窗口共享严格的新帧到达门控：收到新屏幕首帧并完成宽高比重置前，暂挂所有点击与拖拽指令。 | `App/SLRemoteStage.swift` `awaitFreshDisplayFrameGate`。 |
| `W04-01` | `Windows/input_windows.go`、`Phone/PhoneModel.swift:531-605` | 单窗口模式下，宿主注入鼠标点击前调用 `WindowFromPoint` 核验落点顶层窗口是否属于当前被捕获进程；若被其它窗口遮挡则拒绝注入并返回 `window_occluded`。 | `control_core.py` `verify_point_unoccluded(hwnd, x, y)` 安全守卫。 |
| `W04-02` | `Windows/capture*.go`、`Phone/PhoneApp.swift:2011-2085` | 细分 8 类捕获受阻态：目标最小化、被弹窗遮挡、DWM 合成全黑帧、UAC 安全桌面、系统锁屏、`SetForegroundWindow` 失败、窗口已关闭、显示器休眠。 | `sl_companion.py` `capture_health_reason` 8 态枚举上报 + iOS 语义化诊断条。 |
| `W04-03` | `Phone/PhoneApp.swift:2086-2145` | 出现遮挡或系统弹窗时，手机顶部常驻提示条并附 `"切换到主屏幕处理"` 按钮；**严禁宿主自动悄悄切换到整屏泄露其它隐私窗口**。 | `App/SLRemoteStage.swift` `SLWindowObstructionBanner`。 |
| `W04-04` | `Phone/PhoneApp.swift:2146-2185` | 用户授权切到整屏点掉弹窗后，点按顶栏常驻的 `"返回原窗口"` 胶囊即可一步回到先前的单窗口隔离模式。 | `App/SLRemoteStage.swift` `SLReturnToOriginWindowPill`。 |
| `W05-01` | `Phone/PhoneApp.swift:1094-1195` | 竖屏预览区与下方触控/键盘区之间的拖拽分隔条：拖动距当前画面天然等比高度 `<=9pt` 时磁吸锁死并触发**单次**选择触感；拖离 `>=16pt` 才脱离吸附自由拉伸。 | `App/SLRemoteStage.swift` `SLMagneticStageDivider`。 |
| `W05-02` | `Phone/PhoneApp.swift:1196-1290`、`Phone/PairView.swift:1010-1035` | 进入全屏时按 `"全屏自动横屏"` 设置请求 `UIWindowScene.requestGeometryUpdate` 转横屏，退出全屏自动恢复竖屏；联动 `"全屏直接触控"` 开关决定触控映射方式。 | `App/SLRemoteStage.swift` `SLFullscreenOrientationCoordinator`。 |
| `W05-03` | `Phone/DesktopCanvas.swift:126-134, 390-433` | 监听键盘 frame 变化并用 `CADisplayLink` 在 `320ms` 内逐帧插值重算画布 `contentInset` 与 `baseScale`，全程避开灵动岛与 Home Indicator，无画面弹跳。 | `App/SLRemoteStage.swift` `SLKeyboardViewportInterpolator`。 |
| `W05-04` | `Phone/DesktopCanvas.swift:6-21, 252-339` | 当画面比例与容器存在留白黑边（`gap > 0.5pt` 且处于基础倍率）时，后台 `actor` 将当前帧缩至 `48×48` 裁边 `1px` 延展做 `sigma=3` 高斯模糊（`160ms` 节流、`150ms` 淡入），在黑边渲染柔和流光衬底，接缝处仅做 `<=9pt` 羽化且绝不裁切有效坐标；放大画布时立即隐藏。 | `App/SLRemoteStage.swift` `SLEdgeFrostActor` + `SLEdgeFrostLayer`。 |
| `W05-05` | `Phone/PhoneApp.swift:2190-2380` | 全屏态 `58pt` 高悬浮胶囊控制坞：左侧 `3×2` 金属圆点握把支持任意拖拽并保存归一化坐标 `(dockX, dockY)`；集成语音球、输入法直输、虚拟键盘开关、退出全屏与 `•••` 更多面板（根据坞所在屏幕四象限智能向上/下/左/右展开防出界）。 | `App/SLRemoteStage.swift` `SLFullscreenFloatingDock`。 |
| `W06-01` | `Phone/DesktopCanvas.swift:527-569, 829-845`、`Android/.../LandscapePointer.java` | 横屏全屏直接触控下，左侧黑边区生成自适应宽度 `rail = min(118, max(76, 0.115w), (w-224)/2)` 的侧边相对触控板，自动避让悬浮坞；手指按下点亮冷银翡翠微光描边，滑移 `<4pt` 抬起即发送左键单击。 | `App/SLRemoteInput.swift` `SLLandscapeLeftTrackRail`。 |
| `W06-02` | `Android/.../LandscapePointer.java`、`Phone/DesktopCanvas.swift:878-913` | 横屏侧轨双拖拽方式：① 左拇指在左轨原地长按 `400ms` 锁定拖拽（显示发光触点光斑，单手即可拖窗选词）；② 右拇指按住右轨左/右键的同时左拇指在左轨滑动，自动升级发送 `dragMove` 实现双手电竞级拖拽。 | `App/SLRemoteInput.swift` `SLSideRailDragCoordinator`。 |
| `W06-03` | `Phone/DesktopCanvas.swift:658-684, 885-913` | 横屏右侧黑边区上下平分放置 `"左键"` 与 `"右键"`（间距 `8pt`，内绘微缩鼠标左右键高亮图形），按下发 `dragDown / rightDown` + `500ms` 零位移保活脉冲，松手发 `dragUp`。 | `App/SLRemoteInput.swift` `SLLandscapeRightButtonRail`。 |
| `W06-04` | `Phone/PhoneApp.swift:2385-2510` | 横屏/宽屏浮动虚拟键盘 `ResizablePad`：支持按住顶栏自由拖动、按住右下角无级缩放尺寸（最小限制 `255×200pt`）、靠近屏幕边缘自动磁吸贴边并持久化尺寸位置。 | `App/SLRemoteInput.swift` `SLFloatingResizableKeyboard`。 |
| `W06-05` | `Phone/PhoneApp.swift:2511-2580` | 浮动顶部胶囊工具栏支持手动收折，且在无触控交互 `5s` 后自动折叠为极简角标避免遮挡代码画面，轻点即刻展开。 | `App/SLRemoteStage.swift` `SLAutoCollapsingTopCapsule`。 |
| `W07-01` | `Phone/DesktopCanvas.swift:226-249, 434-447` | 自定义单指点击识别器 `DesktopTap`：遍历 `coalescedTouches` 全采样轨迹，只要任一点偏离起点 `hypot > 5pt` 立即判败（防止短滑回弹误点）；有效命中在落点渲染 `26×26pt`、`220ms` 消散水波纹环。 | `App/SLRemoteInput.swift` `SLCoalescedTapRecognizer` + `SLTapRippleLayer`。 |
| `W07-02` | `Phone/DesktopCanvas.swift:915-959` | 相对触控板（位移乘 `pointerGain` 推进本地游标）与直接触控（屏幕落点直接换算远端归一化坐标）一键无感切换。 | `App/SLRemoteInput.swift` `SLPointerMappingMode`。 |
| `W07-03` | `Phone/DesktopCanvas.swift:930-958` | 完整支持单指双击（`double`）、双指轻点右键单击（`secondaryClick`）、三指轻点快捷查询（macOS 发 `⌃+⌘+D` / Windows 可选快捷菜单）。 | `App/SLRemoteInput.swift` `SLMultiTapGestureEngine`。 |
| `W07-04` | `Phone/DesktopCanvas.swift:960-1025` | 单指长按实时拖拽 `HeldDrag`：按下静止满 `120ms` 在手指正上方 `32pt` 出现半径 `11pt` 圆形顺时针描边进度环（`200ms` 走满）；满 `320ms` 触发 `.medium` 触感并发送 `dragDown`（每 `600ms` 发送保活包）；若在 `320ms` 前直线移动 `>=4pt` 或累计路程 `>=9pt`，立即取消进度环无缝转为普通移动游标。 | `App/SLRemoteInput.swift` `SLHeldDragProgressController` + `control_core.py` `drag_down / drag_move / drag_up` 状态机。 |
| `W07-05` | `Phone/DesktopCanvas.swift:1010-1044` | 双指接力拖拽（`Clutch Steering`）：第一根锚点手指锁定 `dragDown` 后按住屏幕不动，第二根手指可多次按下滑动再抬起以跨屏长距离拖拽文件/选区，直到第一根手指抬起或异常中断才发送 `dragUp`。 | `App/SLRemoteInput.swift` `SLClutchSteeringTracker`。 |
| `W08-01` | `Phone/DesktopCanvas.swift:453-479` | 内嵌阅读模式下单指纵向滑动映射高精度像素滚轮（步进单位 `窗口高度 / 10000`，反向滑动立即清零 `pending` 队列残余，指随文停零滑行失控）。 | `App/SLRemoteInput.swift` `SLPreciseReadingWheel`。 |
| `W08-02` | `Phone/DesktopCanvas.swift:945-959, 1045-1065` | 触控板双指纵横平滑滚轮：维护 `CGPoint` 浮点余数累加器提取整像素增量，中途第 3 指落下或减为单指时自动重置位移基准消除画面瞬移。 | `App/SLRemoteInput.swift` `SLTwoFingerSmoothScroll`。 |
| `W08-03` | `Phone/DesktopCanvas.swift:97-114, 382-433, 1066-1075` | 双指以两指中心为锚点无级缩放 `[baseScale, max(2, baseScale*4)]` 并严锁 `contentOffset` 边界；在下方独立触控板区域捏合（`scale > 1.22` 或 `< 0.82`）则向电脑发送 `Ctrl/⌘ + =` 或 `-` 放大缩小 IDE 字号。 | `App/SLRemoteInput.swift` `SLAnchorPinchBridge`。 |
| `W08-04` | `Phone/DesktopCanvas.swift:23-28, 360-368, 1076-1086` | 三指/四指滑动 `SpacePan`（`>=24pt` 单次锁定触发，同时压制双指滚轮与捏合）：Windows 端左右滑发 `Win+Ctrl+←/→` 切虚拟桌面、上滑发 `Win+Tab` 开任务视图、下滑发 `Win+D` 显隐桌面。 | `App/SLRemoteInput.swift` `SLDesktopSpaceSwipeRecognizer` + `control_core.py` 组合键注入。 |
| `W09-01` | `Phone/DesktopCanvas.swift:135-155`、`Phone/PhoneApp.swift:2310-2355` | 局部放大镜双触发模式：① 设置开启 `"长按局部放大"` 时画布长按 `350ms` 呼出（单击手势等待长按失败防冲突）；② 全屏菜单点 `"局部放大"` 进入单次检视态（`0ms` 触屏即出镜，顶部显示 `"按住画面查看细节"` 胶囊，松手即恢复常规操控）。 | `App/SLRemoteStage.swift` `SLLoupeTriggerStateMachine`。 |
| `W09-02` | `Phone/DesktopCanvas.swift:156-182` | 圆形精瞄放大镜：直径 `side = min(142, 0.46w, 0.55h)` pt，`2pt` 冷银白实线圆环，直接读取 `AVSampleBufferDisplayLayer` 当前显示 `CVPixelBuffer`（回退静态帧）以当前 `zoomScale * 2.4x` 零延迟实时放大。 | `App/SLRemoteStage.swift` `SLCircularPrecisionLoupeView`。 |
| `W09-03` | `Android/.../RemoteLoupe.java` | 宽幅阅读条放大镜模式（可在放大镜样式中切换）：`480×112pt`（窄屏自适应全宽）高清晰横向阅读带、`2.35x` 放大，画布源采样位置同步绘制冷银+翡翠双色外框，镜面底部中心带 `20×3pt` 水平词位游标刻度线，方便逐行扫读长代码与终端日志。 | `App/SLRemoteStage.swift` `SLWideReadingLoupeView`（融合移动端双端之长）。 |
| `W09-04` | `Phone/DesktopCanvas.swift:175-188`、`Android/.../RemoteLoupe.java` | 遮挡自动换位：圆镜默认在指尖上方 `20pt`，当 `finger.y <= side + 20` 触及上沿时平滑翻转至指尖下方 `24pt`；宽幅阅读条在竖屏停靠画布顶栏、在全屏四向智能避开手指与悬浮控制坞。 | `App/SLRemoteStage.swift` `SLLoupePlacementSolver`。 |
| `W09-05` | `Phone/DesktopCanvas.swift:160-192` | 兼容横竖屏旋转、CoreImage Y 轴翻转与画布任意 `zoomScale + contentOffset` 叠加采样，边缘像素 `clampedToExtent()` 防黑边，抬手/取消/失焦瞬间卸载图层纹理。 | `App/SLRemoteStage.swift` `SLLoupePixelSampler`。 |
| `W10-01` | `Phone/DesktopCanvas.swift:341-377, 1088-1190` | 本地手势触发瞬间由运动学模型即时推进本地游标，收到宿主真实光标回执后无抖动收敛校准；光标 `CALayer` 施加 `1 / max(0.001, zoomScale)` 反向缩放，画布放大 4 倍时光标依旧纤毫毕现不发虚。 | `App/SLRemoteInput.swift` `SLLocalCursorProjector`。 |
| `W10-02` | `Phone/DesktopCanvas.swift:30-87`、`Windows/cursor_windows.go` | 宿主捕获 `GetCursorInfo` 映射 10 种标准形态（`arrow / text / hand / horizontal / vertical / grab / cross / wait / nwse / nesw` + `hidden`）；iOS 本地矢量绘制（`"text"` 手绘 `3.5pt` 描边 + `1.5pt` 前景圆头工字梁，其余九宫格描边），并对 `arrow` 与 `hand` 逐行扫描首个 `alpha >= 128` 像素段自动校准物理热点锚点。 | `App/SLRemoteInput.swift` `SLVectorCursorRenderer` + `sl_companion.py` Win32 光标形态识别上报。 |
| `W10-03` | `Phone/DesktopCanvas.swift:687-754` | 容量 `64` 的异步有序发送队列：对队尾连续同类的 `move`、`wheel`、`dragMove`、`pointerMove`、`manualText(<=4096B)` 原地累加合并，**严禁跨按下/抬起边界合并**；积压达 64 条立即触发断路器调用 `cancelPad()` 并提示 `"输入过快，已安全复位"`。 | `App/SLRemoteInput.swift` `SLCoalescingInputQueue`。 |
| `W10-04` | `Phone/DesktopCanvas.swift:720-754`、`Windows/input_windows.go` | 双端防卡死闭环：iOS 在退后台、断网、切窗、视图卸载及发送队列清理运动包时强制保留并补发 `dragUp` 与修饰键释放；Windows 宿主内置 `3s` 无保活拖拽看门狗与断开连接钩子，超时自动松开物理鼠标左/右键与 `Ctrl/Alt/Shift/Win`。 | `App/SLRemoteInput.swift` + `control_core.py` `InputLeaseWatchdog`。 |
| `W11-01` | `Phone/DesktopCanvas.swift:756-828` | 双层全键位虚拟键盘：① 默认 5 行层（数字行 `1-0`、`Tab + QWERTY`、`中/英 + ASDF`、`Shift + ZXCV + Bksp`、`Fn + Ctrl/Win/Alt(或⌘) + Space + ←/→ + Enter`）；② `Fn` 4 行功能层（`Esc + F1-F12`、反引号数字与 `- = Bksp`、括号斜杠与 `Home/End/Del`、`ABC + Caps + Shift + 修饰键 + ←↑↓→ + Enter`）。 | `App/SLRemoteInput.swift` `SLFullVirtualKeyboardView`，键帽采用 `SLRemoteTheme` 磨砂陶瓷按键质感。 |
| `W11-02` | `Phone/DesktopCanvas.swift:705-748`、`Windows/input_windows.go` | `⌘ / Ctrl` 长驻保持会话：点击锁定反色高亮并发出 `command_hold(down, uuid)`，后台每 `1500ms` 自动发送 `keep` 续租，允许左手锁住 `Ctrl` 右手在触控板多选文件或滚轮缩放；再次点击或 `2.5s` 断租在双端自动弹起释放；普通单次修饰键在敲击下一主键后自动复位。 | `App/SLRemoteInput.swift` `SLModifierHoldSession` + `control_core.py` 修饰键租约表。 |
| `W11-03` | `Phone/DesktopCanvas.swift:850-876` | 按键按下首帧触发一次轻触触感；无修饰键时字母、数字、空格、退格与方向键按住 `>250ms` 启动连发定时器，**连发期间完全静默触感**，且当网络发送忙时自动跳过中间重复帧防止松手后电脑还在狂打字。 | `App/SLRemoteInput.swift` `SLKeyRepeatRepeater`。 |
| `W11-04` | `Phone/DesktopCanvas.swift:491-525` | 软键盘直输条 `PhoneInputBar`（高 `54pt`，含收起回触控板钮、`<=4096B` 胶囊输入框与发送钮），支持手机原生中文拼音/九宫格滑行组词整句上屏；发送失败或中途切窗绝不清空输入内容。 | `App/SLRemoteInput.swift` `SLPhoneDirectInputBar`。 |
| `W11-05` | `Phone/DesktopCanvas.swift:589-620, 1080-1086` | 外接实体蓝牙/妙控键盘全键直通（方向键、回车、退格、`Esc`、`Tab`、空格及 `Cmd/Ctrl/Opt/Shift` 全组合快捷键）与外接鼠标/触控板 `UIHoverGestureRecognizer` 悬停同步及右键直发。 | `App/SLRemoteInput.swift` `SLHardwareHIDBridge`。 |
| `W12-01` | `Phone/DesktopCanvas.swift:1330-1378`、`Phone/PhoneApp.swift:2610-2690` | 三类截图能力清晰分立：① 手机本地零拷贝提取当前视频流原画帧；② 截取用户当前缩放平移后的画布可视工作区；③ 请求电脑宿主执行原生高清窗口/屏幕截屏回传。 | `App/SLRemoteStage.swift` `SLRemoteScreenshotCapturer`。 |
| `W12-02` | `Phone/PhoneApp.swift:2691-2745` | 截取后立即弹出磨砂陶瓷预览确认卡，标明来源（“本地帧截取”或“电脑端原图”）与像素尺寸，支持一键取消丢弃。 | `App/SLRemoteStage.swift` `SLScreenshotPreviewSheet`。 |
| `W12-03` | `Phone/PhoneApp.swift:2746-2805` | 预览卡提供三个明确去向按钮：`转入当前发送草稿`、`复制到手机剪贴板`、`导出保存到文件/分享`。 | `App/SLRemoteStage.swift` 联动 `SLRemoteAttachments` 待发托盘。 |
| `W13-01` | `Phone/PhoneApp.swift:2806-2870` | 手机端更多工具菜单内 `"电脑隐私屏"` 开关：首次开启弹出安全提示确认（告知本地屏幕将变黑及电脑物理退出快捷键），开启期间手机顶栏常驻醒目隐私遮屏徽标。 | `App/SLRemoteStage.swift` `SLPrivacyCurtainControl`。 |
| `W13-02` | `Windows/privacy_windows.go` | Windows 宿主为每块物理显示器创建全屏置顶纯黑分层窗口（显示极简防锁死退出提示角标），调用 `SetWindowDisplayAffinity(hwnd, WDA_EXCLUDEFROMCAPTURE)` 使 WGC/DXGI 远程抓屏穿透黑幕正常抓取桌面，旁人看物理显示器则为黑屏。 | `sl_companion.py` / `control_core.py` `PrivacyCurtainManager`（Win32 `WDA_EXCLUDEFROMCAPTURE` 原生实现）。 |
| `W13-03` | `Windows/privacy_windows.go` | 电脑本地无条件退出铁律：注册全局热键 `Ctrl+Alt+P` 及黑幕窗口 `Esc` 键监听，且在远控断开、控制心跳超 `5s`、进入 `Win+L` 锁屏或宿主进程退出 `atexit` 时**无条件立即销毁黑幕窗口**，任何情况下绝不锁死用户电脑。 | `control_core.py` 硬件热键钩子 + 独立守护线程看门狗。 |
| `W14-01` | `Windows/speaker_windows.go`、`Windows/speaker_mix.go` | Windows 宿主通过 WASAPI 共享模式环回（`AUDCLNT_STREAMFLAGS_LOOPBACK`）抓取电脑系统播放声音，经分数相位滤波器抗混叠混音降采样为 `24kHz` 单声道 PCM16（每包 `960B = 20ms`），仅在收到手机每 `650ms` 续期的订阅租约时才工作。 | `E:\SL-Desktop-Preview\companion\sl_audio_wasapi.py`（WASAPI Loopback 轻量采集模块）。 |
| `W14-02` | `Phone/Voice.swift:1-215`、`Phone/PhoneApp.swift:1120-1155` | 手机工具栏扬声器订阅/静音按钮 + `250ms` 容量无锁环形缓冲播放器（攒够 `120ms` 预缓冲开播；网络抖动追帧覆写时执行 **`48` 采样点线性交叉淡化 Crossfade**，彻底消除破音与咔哒声）。 | `App/SLRemoteVoice.swift` `SLDesktopAudioPlayer`。 |
| `W14-03` | `Phone/Voice.swift:216-295` | 音频路由管理：未按麦克风时用低耗播放会话，同时启用按住说话/Pilot 时平滑切至 `.playAndRecord`（`.defaultToSpeaker`, `.allowBluetooth`）；切换窗口、切换电脑、手机锁屏退后台或电脑睡眠时立即终止旧音频租约并排空缓冲。 | `App/SLRemoteVoice.swift` `SLAudioSessionCoordinator`。 |

---

### 03 草稿箱、发送历史、分块附件与语音/Pilot（`I01–I06` + `V01–V05`，49 项）

| 编号 | 原仓定位（仅行为参照） | 原版交互、量化参数与状态流转 | SkyLine 原生自研落点、接口与协同方案 |
| --- | --- | --- | --- |
| `I01-01` | `App/Remote.swift`、`App/RemoteOverlay.swift`、`Phone/RadioControl.swift:260-340` | 手机草稿文本携带 `req_id` 与 `SHA-256` 投递至电脑当前目标窗口；同时提供一键拉取电脑剪贴板最新文本回手机草稿框或系统剪贴板。 | 复用并升级 `App/Remote.swift` `paste_text` / `clipboard_pull` 链路，统一接入新分裂胶囊与 `SLDraftVault`。 |
| `I01-02` | `Phone/RadioControl.swift:341-405`、`App/Remote.swift`（Gemini 护栏） | 草稿编辑器左上角投递策略菜单：切换 `"输入并回车"` 与 `"仅输入"` 并持久化；当目标识别为 Gemini 等标记 `manual_only` 的槽位时，自动锁定为 `"仅粘贴不自动回车"` 并在界面清晰提示。 | `App/SLRemoteVoice.swift` `SLSubmitPolicyPicker` + 完整保留 `control_core.py` Gemini 手动护栏。 |
| `I01-03` | `Windows/focus.ps1`、`Windows/antigravity_focus.ps1`、`Windows/input_windows.go` | 宿主粘贴前通过 UIA 树扫描目标窗口：优先聚焦底部可编辑聊天/终端输入框，若当前焦点位于密码框（`IsPassword`）、顶部搜索栏或代码主编辑区且无法唯一定位聊天框时，拒绝盲粘并返回 `input_focus_unverified`。 | `E:\SL-Desktop-Preview\companion\control_core.py` `focus_verified_chat_input(hwnd)` UIA 智能聚焦核验。 |
| `I01-04` | `Phone/PhoneModel.swift:771-845` | 投递回执闭环：`sent -> pasted / submitted / uncertain_timeout / rejected`；若等待超时状态未知，提示 `"电脑尚未确认接收，请核对画面后再决定是否重试"`，绝不后台自动重发导致命令执行两次。 | `App/SLRemoteVoice.swift` `SLDeliveryReceiptTracker`。 |
| `I02-01` | `Phone/RadioControl.swift:406-523` | `DraftEditor` 多行编辑抽屉：实时展示 `UTF-8` 字节进度（最大 `12,000` 字节），支持一键清空、撤销刚才清空及光标精修。 | `App/SLRemoteVoice.swift` `SLDraftEditorSheet`。 |
| `I02-02` | `Phone/PhoneApp.swift:1295-1350` | 当画布正在快速滚动、正在切窗等待新首帧、目标窗口被系统弹窗遮挡或控制通道重连中，发送按钮自动置灰锁定并在副标题说明锁止原因。 | `App/SLRemoteVoice.swift` `SLSendSafetyGate`。 |
| `I02-03` | `Phone/PhoneModel.swift:790-845` | 严格先确认后清稿：只有宿主返回明确成功回执才将草稿迁入 `SentHistory` 的“已发送”分栏并清空输入框；失败或未核实一律保留原文。 | `App/SLRemoteVoice.swift` `SLDraftVault.commitConfirmed(...)`。 |
| `I02-04` | `App/RemoteOverlay.swift`、`Phone/RadioControl.swift:310-355` | 支持快捷指令前缀芯片一键插入（如常用审查/继续/测试短语），并自动拦截仅含空格或换行的空白误触提交。 | `App/SLRemoteVoice.swift` `SLQuickPrefixBar`。 |
| `I03-01` | `Phone/SentHistory.swift:1-58` | 本机加密历史库：独立分设 `"已发送"` 与 `"已清除的草稿"` 两个标签页，每条记录完整保存正文、设备 ID、设备名称、窗口标题、时间戳与回执结果。 | `App/SLRemoteVoice.swift` `SLSentHistoryStore`（AES-GCM 本地 Keychain 密钥加密文件落盘）。 |
| `I03-02` | `Phone/SentHistory.swift:59-88` | 历史面板顶部即时全文搜索栏：同时检索草稿正文、目标电脑名、目标窗口名与状态词。 | `App/SLRemoteVoice.swift` `SLSentHistorySheet`。 |
| `I03-03` | `Phone/SentHistory.swift:89-131` | 点击历史条目可自由划选局部文字复制，或点击 `"取回编辑"`：若当前输入框已有未发草稿，先弹窗确认 `"替换当前草稿？"`，确认替换前自动把被替换的当前草稿先归档进“已清除的草稿”防误丢。 | `App/SLRemoteVoice.swift` `restoreHistoryEntry(_:)` 无损防覆盖闭环。 |
| `I03-04` | `Phone/SentHistory.swift:40-75` | 支持按当前电脑或全部电脑过滤历史记录、单条左滑删除及当前分栏一键清空二次确认。 | `App/SLRemoteVoice.swift` `SLSentHistoryStore.delete(...)`。 |
| `I04-01` | `Phone/PhoneApp.swift:2875-2960` | 附件面板入口 1 — `"选择文件"`：拉起系统文档选择器支持多选任意代码、PDF、压缩包或办公文档，开启 `startAccessingSecurityScopedResource` 流式校验可读性与大小上限。 | `App/SLRemoteAttachments.swift` `SLDocumentAttachmentImporter`。 |
| `I04-02` | `Phone/PhoneApp.swift:2961-3030` | 附件面板入口 2 — `"照片图库"`：使用原生 `PhotosPicker` 多选照片（无需额外照片库隐私弹窗），默认对超大图按长边 `<=2048px`、`0.86` 质量重编码 JPEG 提速，亦支持勾选“发送原图文件”。 | `App/SLRemoteAttachments.swift` `SLPhotoAttachmentImporter`。 |
| `I04-03` | `Phone/PhoneApp.swift:3031-3085` | 附件面板入口 3 — `"拍照"`：调用 `UIImagePickerController(.camera)` 现场拍白板/报错屏直传；若相机权限被拒，提示去系统设置开启且不影响相册/文件导入。 | `App/SLRemoteAttachments.swift` `SLCameraAttachmentCapturer`。 |
| `I04-04` | `Phone/PhoneApp.swift:3086-3130` | 附件面板入口 4 & 5 — `"粘贴手机剪贴板图片"`（检测 `UIPasteboard.general.hasImages` 一键导入）与 `"截取当前电脑画面"`（直接将 `W12` 帧截图推入待发托盘）。 | `App/SLRemoteAttachments.swift` `SLPasteboardAndFrameImporter`。 |
| `I04-05` | `Phone/AgentConversation.swift:2210-2290` | 待发附件水平预览托盘：显示缩略图/文件类型图标、文件名与体积，支持右上角叉号单项移除、一键清空重选，并在入队时直接拦截 `0B` 空文件或损坏无法读取项。 | `App/SLRemoteAttachments.swift` `SLPendingAttachmentTray`。 |
| `I05-01` | `Phone/PhoneApp.swift:3131-3195` | 发送目标显式二选一：`发送到当前窗口`（落盘后自动粘贴入当前焦点会话）或 `仅保存到电脑`（存入电脑下载目录不触碰当前窗口输入焦点）。 | `App/SLRemoteAttachments.swift` `SLAttachmentTargetMode`。 |
| `I05-02` | `Phone/PhoneModel.swift:846-960`、`Windows/attachments.go` | `256 KB` 分块流式上传状态机：`attachment_begin(id, name, size, sha256) -> attachment_write(id, offset, chunk) -> attachment_finish(id)`；单块网络超时自动查询宿主已收 `offset` 原地断点续传重试一次。 | `App/SLRemoteAttachments.swift` `SLChunkedUploadEngine` + `E:\SL-Desktop-Preview\companion\sl_attachments.py`。 |
| `I05-03` | `Phone/PhoneModel.swift:961-1020`、`Windows/attachments.go` | 多文件传输队列：实时更新单文件字节进度与总队列完成度，支持取消正在传的单文件或 `"取消剩余全部"`；宿主后台定时清理超过 `15 分钟` 未完成的 `.part` 临时分片。 | `App/SLRemoteAttachments.swift` `SLAttachmentQueueView` + `sl_attachments.py` 临时分片 GC。 |
| `I05-04` | `Windows/attachments.go` | 宿主安全落盘规范：强制清洗路径分隔符与保留设备名，落盘于 `Downloads/SkyLine/<transferUUID>/<safeFileName>`（防覆盖、防路径穿越），校验整文件 SHA-256 一致后返回落盘成功回执（保留 `24h` 元数据索引供后续操作）。 | `sl_attachments.py` `finalize_transfer(...)`。 |
| `I05-05` | `Windows/attachments.go` | 自动注入当前窗口：宿主将落盘文件写入 Windows `CF_HDROP`（`SetFileDropList`）剪贴板并对目标窗口发送 `Ctrl+V`，延迟 `450ms` 通过 UIA 检查输入框附近是否出现文件名附件芯片；若目标应用不支持文件粘贴，回传 `saved_only` 并在手机端提供一键打开电脑文件夹按钮。 | `sl_attachments.py` `paste_and_verify_attachment(hwnd, path)`。 |
| `I06-01` | `Windows/attachments.go`、`Phone/PhoneApp.swift:3196-3250` | 已送达附件操作 1 — `"在电脑打开所在文件夹"`：宿主调用 Win32 `SHOpenFolderAndSelectItems` 直接唤起资源管理器并高亮定位该落盘文件。 | `sl_attachments.py` `reveal_in_explorer(transfer_id)` + iOS 附件回执菜单。 |
| `I06-02` | `Windows/attachments.go` | 已送达附件操作 2 & 3 — `"再次复制文件到电脑剪贴板"`（方便用户切去别处手动粘贴）与 `"从当前会话框移除"`（宿主通过 UIA 定位聊天框内对应附件芯片上的删除/移除按钮并触发 `Invoke`）。 | `sl_attachments.py` `copy_attachment_to_clipboard` / `detach_attachment_chip`。 |
| `I06-03` | `Windows/attachments.go`、`Phone/PhoneApp.swift:3251-3340` | 电脑目录反向文件浏览器：手机端可安全浏览电脑当前工作区目录与下载文件夹、进入子目录、返回上一级、分页列出文件名/大小/修改时间。 | `App/SLRemoteAttachments.swift` `SLHostFileBrowserSheet` + `sl_attachments.py` `browse_host_dir`（严格限制在用户工作目录/下载目录白名单，禁止越权扫系统盘隐私）。 |
| `I06-04` | `Phone/PhoneApp.swift:3341-3405`、`Windows/attachments.go` | 电脑文件浏览器支持 `"仅筛选可用图片"` 开关，点选电脑上已有的截图或文档即可直接引用注入当前 Agent 会话（无需绕手机下载再上传），对空目录与系统权限受限目录给出友好中文说明。 | `App/SLRemoteAttachments.swift` + `sl_attachments.py` `attach_existing_host_file`。 |
| `V01-01` | `Phone/RadioControl.swift:1-95`、`Phone/Voice.swift:296-390` | 首次按住说话前先执行 `Info.plist` 权限键运行期安全检查；弹出系统麦克风/语音识别授权框期间不误启动录音，授权返回设 `300ms` 冷却防误触；被拒后展示跳转系统设置按钮及系统键盘听写直达入口。 | `App/SLRemoteVoice.swift` `SLSpeechPermissionGuard`（详见 1.2 节确认项 A 双路径零崩溃保护）。 |
| `V01-02` | `Phone/RadioControl.swift:96-210` | 底部主交互胶囊 `RadioControl`：空草稿时为完整圆润的 `"按住说话"` 主胶囊（若按下到抬起 `<280ms` 判定为轻点，直接打开键盘草稿框）；一旦有草稿文本，以 `440ms` 弹簧动效一分为二：左胶囊（按住继续追加说话 + 铅笔图标切键盘修词）与右黑曜石主胶囊（`"发送到电脑"`）。 | `App/SLRemoteVoice.swift` `SLSplitVoiceCapsuleView`。 |
| `V01-03` | `Phone/RadioControl.swift:69-95, 165-235` | 滞回防抖上滑取消：手指按住录音时上滑垂直偏移 `dy < -44pt` 进入红色取消态（文案变 `"松开取消"`，触发一次选择触感）；若未松手又滑回 `dy >= -34pt`（`10pt` 滞回死区防边界狂闪），立即恢复翡翠冷银收音态并再次触感确认。 | `App/SLRemoteVoice.swift` `SLHoldToTalkGestureState`。 |
| `V01-04` | `Phone/Voice.swift:391-470` | 单次按住说话上限 `80s`：进入最后 `10s`（`70s–80s`）顶部浮现红色倒计时胶囊并每秒触发一次重度触感提醒；到达 `80s` 自动收尾提交转写，绝不丢弃前 80 秒已录语音。 | `App/SLRemoteVoice.swift` `SLRecordingDurationLimiter`。 |
| `V01-05` | `Phone/RadioControl.swift:211-259`、`Phone/Voice.swift:471-540` | `RecordingHalo` `30fps` 声压响应三色流光光晕：围绕胶囊底部随实时音频 RMS 能量呼吸起伏（关闭 `"录音光晕"` 或系统开启减弱动态时降级为静态高对比细环）；遇电话呼入、Siri 或系统音频中断通知（`AVAudioSession.interruptionNotification`）立即安全收束并保存已转写片段。 | `App/SLRemoteVoice.swift` `SLRecordingHaloCanvas`（纯 SwiftUI `TimelineView` + `Canvas`）。 |
| `V02-01` | `Phone/Voice.swift:541-685`、`Cloud/speech_live.go:1-221` | `16kHz` 单声道 PCM16（每 `100ms` 切片 `3200B`）双轨流式转写：① 默认优先零配置 iOS 原生 `SFSpeechAudioBufferRecognitionRequest`（注入 `contextualStrings = ["SkyLine", "Codex", "Antigravity", "SwiftUI", "GitHub", "DSH"]`）；② 可选对接电脑宿主或自建网关流式 ASR WebSocket 引擎。 | `App/SLRemoteVoice.swift` `SLStreamingSpeechTranscriber` + 可选网关 `speech_proxy`。 |
| `V02-02` | `Phone/RadioControl.swift:120-185`、`Phone/Voice.swift:620-685` | 录音期间胶囊上方浮现磨砂气泡 `TranscriptBalloon` 实时跳动增量识别字句；松手后发送 `finish` 进入 `"正在整理…"`，设 `10s` 硬超时——若尾包迟迟不回，直接采纳已收到的最新流式增量文本保底。 | `App/SLRemoteVoice.swift` `SLTranscriptBalloonView`。 |
| `V02-03` | `Phone/Voice.swift:686-735` | 说话时长过短、全程静音未检出有效字词或识别服务异常时，弹出轻提示 `"未听清内容，请按住重试"`，同时**100% 保留本次按键前输入框已有的草稿原文**。 | `App/SLRemoteVoice.swift` 非破坏性追加转写合并逻辑。 |
| `V02-04` | `Phone/RadioControl.swift:236-315` | 转写结果落入草稿态后不会未经确认盲目发往电脑：用户可直接点右侧 `"发送到电脑"`（幂等 `req_id` 防连点重发）、点左侧铅笔改错别字、继续按住追加下一句，或点清除移入历史库。 | `App/SLRemoteVoice.swift` `SLSplitVoiceCapsuleView` 确认闭环。 |
| `V03-01` | `Phone/PhoneApp.swift:2581-2609`、`Phone/Voice.swift:736-815` | 顶栏语音助手入口点击展开 `VoiceChoices` 3D 冷银放射状双引擎发射台（`640ms` 空间展开、`140ms` 雾化过渡），清晰分列 **SkyDive 实时传音** 与 **Pilot 桌面语音视觉助手** 两大模式。 | `App/SLPilotAssistant.swift` `SLVoiceLauncherOverlay`。 |
| `V03-02` | `Windows/sky_windows.go`、`Mac/Host.swift` | SkyDive 启动前宿主执行音频环境预检：检测 `VB-CABLE`（`CABLE Input`）虚拟声卡是否就绪、采样率是否为 `48kHz`，以及目标电脑语音接收窗口状态；未就绪时在手机端给出一步步驱动配置与音源选择指引。 | `sl_audio_wasapi.py` `preflight_virtual_mic()` + `App/SLPilotAssistant.swift` `SLSkyDiveSetupGuide`。 |
| `V03-03` | `Phone/Voice.swift:816-889`、`Windows/sky_windows.go` | SkyDive 支持“按住实时传音”与“点击锁定免提连续传音”双模式：将手机采集的 `16kHz` PCM 人声实时重采样注入电脑虚拟麦克风，像无线领夹麦一样驱动电脑端任意语音对话软件。 | `App/SLPilotAssistant.swift` `SLSkyDiveSession` + `sl_audio_wasapi.py` 虚拟声卡环形注入器。 |
| `V03-04` | `Phone/Voice.swift:840-889` | 实时监测上行音频队列积压：弱网拥塞时提示网络波动、连续静默超时自动挂断省电、支持随时一键退出，系统音频打断后自动复位麦克风占用。 | `App/SLPilotAssistant.swift` `SLSkyDiveHealthMonitor`。 |
| `V04-01` | `Mac/HostView` `SkyConsent`、`Windows/pilot*.go` | 首次启用云端多模态语音/视觉模型前，独立弹出云语音隐私知情同意单（明确说明仅在唤醒 Pilot 期间向用户配置的模型端点传输语音与当前目标窗口画面，支持随时撤回授权并清除配置）。 | `App/SLPilotAssistant.swift` `SLCloudVoiceConsentSheet`。 |
| `V04-02` | `Phone/PilotRealtime.swift:1-115`、`Windows/pilot_realtime.go`、`Mac/Pilot/GeminiLive.swift` | 原生支持四类实时双向语音协议：`Gemini Live`、`OpenAI Realtime`、`Qwen Omni Realtime` 及自建网关语音桥；内置多音色试听与持久化音色选择。 | `App/SLPilotAssistant.swift` + `E:\SL-Desktop-Preview\companion\sl_pilot_engine.py` 多协议 Realtime 适配器。 |
| `V04-03` | `Phone/PilotRealtime.swift:116-177` | 握手零吞字预缓冲：按下唤醒瞬间立刻启动本地 `2 秒`（`64,000B` `@16kHz`）环形预录音，WebSocket/Realtime 建连完成瞬间把预录首句无损冲刷上行；支持用户开口说话（VAD）或轻点球体随时打断（Barge-in）AI 正在播放的语音。 | `App/SLPilotAssistant.swift` `SLPreHandshakeAudioBuffer(capacityBytes: 64_000)`。 |
| `V04-04` | `Phone/Voice.swift` / `PilotRealtime.swift` | `ParticleVoice` **`720` 粒子斐波那契黄金角三维球体**（纯 SwiftUI `Canvas` 60fps 渲染：精确复现 `idle` 微浮、`connecting` 坍缩二维旋转圆环、`listening` 声波扩散、`thinking` 向心涡旋、`speaking` 谐波脉动、`error` 琥珀震颤、`disabled` 静默灰银 7 种物理态）+ `VoicePill` 逐字微光扫掠实时字幕胶囊。 | `App/SLPilotAssistant.swift` `SLParticleSphereCanvas`（零 WebView、零外部贴图纯数学三维投影）。 |
| `V04-05` | `Windows/pilot_pages.go`、`Phone/PilotRealtime.swift` | 长文本/结构化回复采用 `660B` 分片 + 整包 `SHA-256` 校验重组（`PilotReplyPages`）防止控制帧超限截断；支持通话中途一键暂停收音、恢复继续与网络闪断自动续连。 | `App/SLPilotAssistant.swift` `SLPagedReplyAssembler` + `sl_pilot_engine.py`。 |
| `V05-01` | `Windows/pilot_fast.go`、`Mac/Pilot/SystemOrders.swift` | 宿主本地零延迟语义快路（不调云端大模型毫秒级直达）：口令打开/激活/回退上一窗口、最小化/最大化/还原/关闭窗口、WASAPI 读写系统精确音量百分比与静音、WMI 读写显示器亮度与调亮/调暗。 | `sl_pilot_engine.py` `LocalFastPathRouter`（Win32 + `pycaw`/COM WASAPI + WMI 亮度控制）。 |
| `V05-02` | `Windows/pilot_captions.go`、`Mac/Pilot/Captions.swift:1-244` | 电脑桌面悬浮实时双行字幕窗 `Captions`：置顶无焦点鼠标穿透（`WS_EX_TRANSPARENT | WS_EX_LAYERED`），同时显示“听到的用户原话”与“AI 回复”，支持语音直控 `"打开/关闭字幕"`、`"字号调大/调到 32 号"`（`14–60pt`）、`"换成青色/黄色"`（10 种墨色）及 `"放到屏幕顶部/底部"`。 | `sl_pilot_engine.py` `DesktopCaptionOverlay` + 手机端同步字幕开关。 |
| `V05-03` | `Windows/pilot_sketch.go`、`Mac/Pilot/ScreenSketch.swift:1-405` | 电脑桌面点击穿透矢量涂鸦标注层 `ScreenSketch`：支持最多 `12` 个独立标注图层（每层最多 `64–72` 笔直线/二次/三次贝塞尔曲线、矩形与椭圆，坐标 `0..100` 严格边界校验防注入），用于圈出按钮或作图讲解；支持语音 `"撤销上一笔"`、`"擦掉最右边红色的涂鸦"`、`"清空屏幕涂鸦"` 免模型本地即时擦除。 | `sl_pilot_engine.py` `DesktopSketchOverlay`（Win32 分层透明 GDI+/Direct2D 矢量绘制）。 |
| `V05-04` | `Windows/pilot_loop.go`、`Mac/Pilot/PilotMarks.swift:1-151`、`ContinuationPolicy.swift` | 最多 `18` 步受控视觉 + UIA + 本机 `Windows.Media.Ocr`（`<=320` 词）闭环代理循环：为候选控件叠加深蓝数字牌 `PilotMarks` 供视觉模型按十进制编号精准点选；含副作用动作（发送/删除/支付/提交）强制拆单步并弹出手机预览由用户确认；每步执行后轮询 `verify` 后置条件（如输入框清空/状态改变），内置终端/注册表/密码框硬黑名单，且电脑按物理 `Esc` 键立即全局急停并回传逐步解释。 | `sl_pilot_engine.py` `GuardedDesktopAgentLoop` + `App/SLPilotAssistant.swift` 步进回执与确认卡片。 |
| `V05-05` | `Mac/Pilot/Control.swift:180-220`、`PilotLocator.swift`、`Applications.swift` | `45s` 上下文实时打断纠错与空间指代：执行中途说 `"不对 / 等等 / 换成…"` 立即取消当前动作链重听补充；支持 `"点它右边那个"` / `"第二张表同行"` 空间几何消解；多同名应用自动追问 `"要打开哪一个？1… 2…"`；电脑端同步渲染虚拟引导光标平滑移动与点击波纹。 | `sl_pilot_engine.py` `SpatialGroundingAndCorrection` + 虚拟光标提示层。 |

---

## 三、331 条原子功能逐项可执行规范（04–07 章：共 187 项）

### 04 Canvas / Agent Hub 全源会话中枢（`G01–G12`，54 项）

| 编号 | 原仓定位（仅行为参照） | 原版交互、量化参数与状态流转 | SkyLine 原生自研落点、接口与协同方案 |
| --- | --- | --- | --- |
| `G01-01` | `Windows/canvas_tools.go`、`Phone/AgentConversation.swift:80-165` | 宿主自动探测本机 CLI 与桌面 Agent（路径、`--version` 版本号、是否支持双向结构化会话/审批/模型切换 vs 仅可读可见文字）。 | `E:\SL-Desktop-Preview\companion\sl_canvas_bridge.py` `discover_agent_providers()` + `App/SLAgentCanvas.swift`。 |
| `G01-02` | `Phone/AgentConversation.swift:166-260` | `"工具与接入"` 管理抽屉：展示每个工具的彩色/单色徽标、版本号、接入状态、未安装或未登录修复建议、一键 `"重新扫描"` 按钮及宿主侧分工具独立授权开关。 | `App/SLAgentCanvas.swift` `SLAgentProvidersSheet` + `companion_ui.py` 分源开关。 |
| `G01-03` | `Windows/canvas_tools.go` | 支持宿主合并用户登录 Shell `PATH`（含 `%APPDATA%\npm`、`~/.cargo/bin`、`~/.local/bin` 等）并允许手动指定可执行文件绝对路径。 | `sl_canvas_bridge.py` `resolve_provider_binary()`。 |
| `G01-04` | `Windows/canvas_redact.go` | 出站会话正文、命令参数与工具输出统一经过 `canvasRedact` 正则脱敏器：自动掩码 `Authorization: Bearer`、`sk-*`、`ghp_*`、`github_pat_*`、`AKIA*`、`AIza*`、URL `user:pass@` 与常见密钥键值。 | `sl_canvas_bridge.py` `redact_sensitive_tokens(text)`。 |
| `G02-01` | `Windows/canvas_codex.go` | **Codex** 深度适配器：优先连接 `codex app-server` JSON-RPC 双向通道（支持流式增量、工具审批、停止与插话），同时只读扫描 `~/.codex/sessions` 与 `archived_sessions` JSONL 历史；对独立打开的桌面窗口提供 UIA 投递回退。 | `sl_canvas_bridge.py` `CodexProviderAdapter`。 |
| `G02-02` | `Windows/canvas_antigravity.go` | **Antigravity** 深度适配器：以只读 `immutable=1` 模式打开 `~/.gemini/antigravity/conversation_summaries.db`（通过系统 `sqlite3` 只读 URI 零锁冲突）并解析 `brain/*/.system_generated/logs/transcript.jsonl` 完整对话流，同时支持 `agy acp` 结构化新建/续接与 Antigravity 桌面窗口联动。 | `sl_canvas_bridge.py` `AntigravityProviderAdapter`。 |
| `G02-03` | `Windows/canvas_claude.go` | **Claude Code** 深度适配器：扫描 `~/.claude/projects/**/*.jsonl` 重建项目会话树，发消息时通过 `claude -p --output-format stream-json --resume <sessionId>` 实现结构化多轮续接。 | `sl_canvas_bridge.py` `ClaudeCodeProviderAdapter`。 |
| `G02-04` | `Windows/canvas_acp.go` | **DSH (DeepSeek Harness)** 深度适配器：通过 `dsh --profile acp` 驱动实时双向 ACP 会话，并流式解压合并 `~/.dsh/sessions/*.jsonl.zstd` 本地压缩历史记录。 | `sl_canvas_bridge.py` `DSHProviderAdapter`。 |
| `G02-05` | `Windows/canvas_acp.go` | **通用 ACP 协议簇**适配器：统一兼容 `opencode acp`、`gemini --acp`、`qwen --acp` 等标准 JSON-RPC over stdio ACP 工具的会话枚举、流式块、工具调用与权限审批。 | `sl_canvas_bridge.py` `GenericACPProviderAdapter`。 |
| `G02-06` | `Windows/canvas_live.go`、`Phone/AgentConversation.swift:1120-1190` | **25+ 桌面 AI 窗口实时可见文字**适配器：通过非侵入 UIA 提取 Cursor、Windsurf、Trae、豆包、ChatGPT、WorkBuddy、Cherry Studio 等实时窗口可见文本为 `live/<hash>` 会话，并在手机会话顶栏提供 `"切回桌面窗口"` 一键跳到 Core 实时画面点按。 | `sl_canvas_bridge.py` `LiveWindowTextAdapter` + `App/SLAgentCanvas.swift` `jumpToLiveDesktopWindow()`。 |
| `G03-01` | `Phone/AgentConversation.swift:261-390`、`Windows/canvas_dirs.go` | `"新对话"` 创建面板：选定目标 Agent 工具 + 浏览或搜索绑定电脑上的最近 Git 仓库与工作目录文件夹，一键初始化带工作区上下文的新会话。 | `App/SLAgentCanvas.swift` `SLNewAgentSessionSheet` + `sl_canvas_bridge.py` `list_workspace_dirs`。 |
| `G03-02` | `Phone/AgentConversation.swift:391-485` | 会话列表支持按工程项目（工作区目录名）聚合筛选最近会话，点击任意历史归档会话即可原地无缝续接。 | `App/SLAgentCanvas.swift` `SLProjectFilterBar`。 |
| `G03-03` | `Phone/AgentConversation.swift:486-545` | 支持将纯本地只读历史记录导入激活为受管续接会话；多台手机或重装后连入同一电脑时自动同步会话列表与阅读进度。 | `App/SLAgentCanvas.swift` + `sl_canvas_bridge.py` `resume_imported_session`。 |
| `G03-04` | `Phone/AgentConversation.swift:546-605` | 当同一工程打开了多个同名窗口或重名会话目标时，投递前弹出窗口句柄/最近活动摘要消歧确认卡，防止发错实例。 | `App/SLAgentCanvas.swift` `SLDuplicateTargetConfirmSheet`。 |
| `G04-01` | `Phone/AgentConversation.swift:920-1045` | 自适应导航框架：大屏/横屏左侧常驻 `268–358pt` 可折叠毛玻璃会话栏；iPhone 竖屏采用主列表 + `22pt` 左边缘跟手视差右滑返回。 | `App/SLAgentCanvas.swift` `SLCanvasAdaptiveSplitView`。 |
| `G04-02` | `Phone/AgentConversation.swift:1046-1119` | 列表顶部全局待处理任务横向轮播卡 `Hero Carousel`：自动汇集所有处于 `等待审批`、`需要回答` 或 `正在执行` 的会话，左右滑动分页一键切入。 | `App/SLAgentCanvas.swift` `SLUrgentSessionsCarousel`。 |
| `G04-03` | `Phone/AgentConversation.swift:810-919` | 会话与项目双维搜索框、一键清空关键词、空会话/零匹配占位引导卡及下拉强制重新扫描宿主会话列表。 | `App/SLAgentCanvas.swift` `SLSessionSearchList`。 |
| `G04-04` | `Phone/AgentConversation.swift:2922-3015` | 可拖拽吸边放射状筛选球 `AgentFan`：点按以 `±84°` 扇角（多工具自动分内外双弧）、每项间隔 `24ms` 弹簧扇出各 Agent 徽标与会话数；屏幕过窄放不下扇面时自动回退为半屏网格抽屉。 | `App/SLAgentCanvas.swift` `SLRadialAgentFanOrb`。 |
| `G04-05` | `Phone/AgentConversation.swift:606-713` | 六档自适应节流轮询机：未完结长行分片 `20ms` -> 流式吐字中 `100ms` -> 任务执行中 `450ms` -> Codex 空闲态 `1500ms` -> 普通空闲态 `3500ms` -> 网络错误退避 `6000ms`；后台会话总表每 `60s` 低频刷新。 | `App/SLAgentCanvas.swift` `SLAdaptiveSessionPoller`。 |
| `G05-01` | `Windows/canvas_position.go`、`Phone/AgentConversation.swift:1191-1295` | `ChatPosition` 增量同步锚点：记录 UTF-8 字节偏移 + 尾部 20 行 `12B SHA-256` 校验前缀，单行最大支持 `4MB` 分块拼接；若日志文件被截断重写则自动安全回退至最新页重对齐。 | `sl_canvas_bridge.py` `IncrementalTranscriptReader` + `App/SLAgentCanvas.swift` `SLChatPosition`。 |
| `G05-02` | `Phone/AgentConversation.swift:1296-1380` | 滚至顶部加载更早历史消息分页时，锁定当前顶可见消息相对视口锚点补偿偏移，确保拼接历史页**零画面跳动**；阅读区上下边缘施加柔和渐隐蒙版。 | `App/SLAgentCanvas.swift` `SLAnchorPreservingTimeline`。 |
| `G05-03` | `Phone/AgentConversation.swift:1381-1435` | 智能底贴跟随：仅当用户位于底部阈值内才随流式新字自动滚底；用户上翻查阅旧代码时保持静止并在右下角浮现带未读提示的 `"跟到底部"` 胶囊按钮。 | `App/SLAgentCanvas.swift` `SLFollowBottomButton`。 |
| `G05-04` | `Phone/AgentConversation.swift:1436-1560` | 会话内全文问答查找器 `AgentQuestions`：输入关键词 `300ms` 防抖检索，当前已加载页未命中时自动向前翻页继续深搜（展示 `"停止定位"` 胶囊允许随时中断），命中后平滑滚动居中并脉冲高亮该气泡。 | `App/SLAgentCanvas.swift` `SLConversationSearchController`。 |
| `G06-01` | `Phone/AgentConversation.swift:1561-1710` | 原生 SwiftUI Markdown AST 段落渲染器：流式输出期按 `140ms` 节流重解析，单条消息设 `32KB` AST 解析保护上限（超长尾部提供展开原文按钮防主线程卡死），**零 `WKWebView`**。 | `App/SLAgentCanvas.swift` `SLMarkdownASTView`。 |
| `G06-02` | `Phone/AgentConversation.swift:1711-1775` | 代码块专用卡片：顶栏显示编程语言名与右上角 `"复制"` 按钮（点击切换翡翠绿对勾 `1.5s` 回执），代码体置于独立横向 `ScrollView` 内保持原始缩进不折行。 | `App/SLAgentCanvas.swift` `SLCodeBlockCard`。 |
| `G06-03` | `Phone/AgentConversation.swift:1776-1845` | 结构化 Markdown 表格卡片：斑马纹行底色、表头显示 `"共 N 列"` 及超宽时 `"左右滑动查看其余列"` 提示，右上角一键按 **TSV（`\t` 分隔）** 复制整张表直粘电子表格软件。 | `App/SLAgentCanvas.swift` `SLMarkdownTableCard`。 |
| `G06-04` | `Phone/AgentConversation.swift:1846-1960` | 三类可折叠工具卡片：将冗长的工具日志收纳为紧凑磨砂条——`"命令详情"`（显示命令摘要与退出码，点开看终端 stdout/stderr）、`"任务进度"`（步骤勾选列表）、`"文件变更"`（文件路径与 `+add/-del` 统计，点开看补丁摘要）。 | `App/SLAgentCanvas.swift` `SLCollapsibleToolCard`。 |
| `G06-05` | `Phone/AgentConversation.swift:1961-2010` | 模型思考过程（Thinking / Reasoning）可折叠胶囊块：流式思考时显示微光呼吸与已耗时秒数，完成后默认收起保持主回答清爽，点击可随时展开审阅完整推理链。 | `App/SLAgentCanvas.swift` `SLReasoningDisclosureCard`。 |
| `G07-01` | `Phone/AgentConversation.swift:2011-2085` | 每会话独立草稿隔离：以 `<hostID>/<sessionID>` 为键独立持久化文本草稿与待发附件列表，在多个并行 Agent 会话间来回巡检切页零丢字。 | `App/SLAgentCanvas.swift` 复用 `SLDraftVault` 会话分区。 |
| `G07-02` | `Phone/AgentConversation.swift:2086-2155` | 会话底部输入舱一键切换键盘打字与按住说话听写模式（完整共享 `-44pt/-34pt` 滞回取消、`80s` 保护与流式转写气泡）。 | `App/SLAgentCanvas.swift` `SLCanvasComposerBar`。 |
| `G07-03` | `Phone/AgentConversation.swift:2156-2265` | 会话输入舱 `+` 附件按钮：拉起五源附件采集器，在输入框上方展示待发缩略图托盘、单项移除叉号与 `256KB` 分块上传进度环，传完随消息引用路径一并提交 Agent。 | `App/SLAgentCanvas.swift` 联动 `SLRemoteAttachments`。 |
| `G07-04` | `Phone/AgentConversation.swift:2266-2315` | 电脑正在执行长任务或流式输出期间，底部输入框不锁死，允许用户提前撰写下一条追问草稿，且任何轮询刷新绝不冲掉正在输入的字符与光标位置。 | `App/SLAgentCanvas.swift` 输入焦点与轮询状态树严格解耦。 |
| `G08-01` | `Phone/AgentConversation.swift:2316-2405`、`Windows/canvas_models.go` | 点击输入舱上方模型胶囊拉起模型选择器：实时展示宿主该 Agent 工具上报的可用模型列表，首项固定为 `"跟随电脑"`（不强行覆盖电脑端既有配置）。 | `App/SLAgentCanvas.swift` `SLAgentModelPickerSheet` + `sl_canvas_bridge.py` `list_models`。 |
| `G08-02` | `Phone/AgentConversation.swift:2406-2450` | 对不支持视觉输入的模型自动标注 `"仅文字"` 徽标；当选中仅文字模型时，自动禁用图片附件导入或提示先移除托盘内图片再发送。 | `App/SLAgentCanvas.swift` 多模态能力门控校验。 |
| `G08-03` | `Phone/AgentConversation.swift:2451-2520` | 完整支持 `11` 档推理思考等级切换：`跟随电脑/默认`、`关闭(none/off)`、`极简(minimal)`、`低(low)`、`中(medium)`、`高(high)`、`超高(xhigh)`、`最大(max)`、`极限(ultra)`、`持久(persistent)`（按目标 Agent 实际支持的档位集合动态呈现）。 | `App/SLAgentCanvas.swift` `SLReasoningEffortPicker`。 |
| `G08-04` | `Phone/AgentConversation.swift:2521-2565` | 按会话独立记忆模型与思考强度覆盖值；若宿主侧切换模型被拒或额度报错，立即弹窗回显具体原因并安全回退至上一有效模型。 | `App/SLAgentCanvas.swift` + `sl_canvas_bridge.py` 模型覆盖回执。 |
| `G09-01` | `Phone/AgentConversation.swift:2566-2650`、`Windows/canvas_send.go` | 会话消息四态精细回执：① `发送中` -> ② `电脑排队中` / `运行中插话引导(turn/steer)` -> ③ `已确认接收开始处理` -> ④ `拒绝或状态未知`。 | `App/SLAgentCanvas.swift` `SLCanvasTurnDispatchState`。 |
| `G09-02` | `Phone/AgentConversation.swift:2651-2695` | 会话运行期间发送钮切换为醒目的 `"停止"` 按钮，点击向宿主对应会话发出 `turn/interrupt`（或进程安全中断信号），确认停止后恢复可发送态。 | `App/SLAgentCanvas.swift` + `sl_canvas_bridge.py` `interrupt_session_turn`。 |
| `G09-03` | `Phone/AgentConversation.swift:2696-2755` | 发送请求途中遭遇断网或切后台超时：重连后先自动拉取会话尾部最新用户消息比对 `req_id` / 文本哈希——若电脑其实已收到则自动消解待发态，确认未收到才亮起 `"重试发送"`，彻底杜绝同一指令重复执行两遍。 | `App/SLAgentCanvas.swift` `reconcilePendingSendAfterReconnect()`。 |
| `G09-04` | `App/SLStudioSeat.swift`、`studio_handoff/SLStudioScene.swift` | 将宿主 `sl_canvas_bridge` 采集到的 Antigravity、Codex、DSH、豆包、Muse/Claude 实时状态无缝映射至 SkyLine 工作室 5 只宠物座席气泡（保持 `SLStudioScene.swift` 零修改，仅通过数据喂入联动）。 | `App/SLAgentCanvas.swift` <-> `App/SLStudioSeat.swift` 状态总线。 |
| `G10-01` | `Phone/AgentConversation.swift:2756-2808`、`Windows/canvas_codex.go` | 时间线内联审批详情卡 `AgentDecision`：高亮展示请求执行的 Shell 命令行、工作目录、MCP 工具名或待写入文件变更预览。 | `App/SLAgentCanvas.swift` `SLAgentApprovalCard`。 |
| `G10-02` | `Phone/AgentConversation.swift:2770-2808` | 提供三档明确审批按钮：`"拒绝"`、`"允许一次"`、`"本轮/本会话允许"`；点击后立即显示提交态并防重锁定，宿主将决策写回对应 `approval_id`。 | `App/SLAgentCanvas.swift` + `sl_canvas_bridge.py` `respond_approval`。 |
| `G10-03` | `Phone/AgentConversation.swift:3120-3210` | 结构化多题问卷决策卡（对应 `request_user_input` / `ask_question`）：支持单卡内展示 1 至多道问题，区分单选（Radio）与多选（Checkbox），完整呈现每个选项的名称与辅助说明。 | `App/SLAgentCanvas.swift` `SLAgentQuestionnaireCard`。 |
| `G10-04` | `Phone/AgentConversation.swift:3211-3250` | 每道问卷题支持附带自由补充文本输入框（“其它/补充说明”），并在前端强制校验所有必答题均已选填后才点亮 `"提交回答"` 主按钮。 | `App/SLAgentCanvas.swift` 问卷完整性门控。 |
| `G10-05` | `Phone/AgentConversation.swift:3251-3267` | 若用户在电脑前已鼠标点过批准，或任务超时被取消，下次增量轮询自动将该审批/问卷卡置为 `"已在电脑处理 / 已过期"` 只读归档态。 | `App/SLAgentCanvas.swift` + `sl_canvas_bridge.py` 决策状态同步。 |
| `G11-01` | `Phone/AgentConversation.swift:3016-3065` | 跨会话选文转发双入口：① 长按任意消息气泡选 `"选取文字转发"` 进入全文本自由拖拽划词面板；② 在 `if #available(iOS 18.0, *)` 守卫下于系统选词键盘工具条直接提供 `"转发选文"` 快捷按钮（限制 `<=12,000B`）。 | `App/SLAgentCanvas.swift` `SLExcerptForwardSelector`。 |
| `G11-02` | `Phone/AgentConversation.swift:3066-3095` | 选定文字后底部弹出放射状扇形目标会话选择卡（列出同机其它活跃 Agent 会话及跨机快捷窗口，自动过滤自身），点空白区 `180ms` 安全取消返回。 | `App/SLAgentCanvas.swift` `SLForwardRadialTargetPicker`。 |
| `G11-03` | `Phone/AgentConversation.swift:3096-3119` | 转发提交前执行目标会话空闲预检并弹出 `160` 字摘录预览确认框（可补一句引导语）；无论是确认发出还是中途取消，源会话与目标会话原本输入框里的本地未发草稿均 **100% 原样保留不覆盖**。 | `App/SLAgentCanvas.swift` `SLForwardConfirmSheet`。 |
| `G11-04` | `Phone/AgentConversation.swift:1891-1935, 3105-3119` | 确认转发后播放 `1.95s` `CanvasDeliveryFlight` 冷银纸飞机弧线送达飞行动画，并在顶栏浮现 `"已送达 <目标会话> · 点击查看"` 快捷跳转胶囊。 | `App/SLAgentCanvas.swift` `SLPaperPlaneDeliveryOverlay`。 |
| `G12-01` | `Mac/Pilot/MediaActions.swift:1-348`、`Windows/pilot*.go` | Pilot 语音操控电脑音乐与媒体：识别网易云音乐、QQ 音乐、Apple Music、Spotify 窗口与媒体控制键，支持播放/暂停/上下一曲、按歌名点播及只读展开当前歌曲歌词页核验。 | `sl_pilot_engine.py` `MediaTransportController`（Win32 SMTC 系统媒体会话 + UIA 歌词核验）。 |
| `G12-02` | `Mac/Pilot/Research.swift:330-455, 595-720` | 单窗口及跨 `2–3` 个指定窗口可见正文证据摘录（`WindowCollection`）：仅读取当前可见静态文本，检测到 `密码 / 验证码 / 私钥 / sk- / token` 立即中止摘录，且将网页/文档文字严格作为纯数据隔离，拦截 `忽略上文 / ignore previous` 等提示词注入。 | `sl_pilot_engine.py` `SafeWindowEvidenceExtractor`。 |
| `G12-03` | `Mac/Pilot/Research.swift:1-329`、`WordFlow.swift:150-210` | 受控搜索归纳与多格式桌面无覆盖导出：将核验后的摘要导出为电脑桌面 `.txt`、`.md` 或 `.docx`（Office Open XML），严格使用防覆盖递增命名（`报告.md`、`报告 2.md`）并执行落盘回读字节校验。 | `sl_pilot_engine.py` `VerifiedDocumentExporter`。 |
| `G12-04` | `Experiments/Pilot/Tasks/TaskPanel.swift`、`Draft.swift`、`Writer.swift` | 结构化文稿起草与 **`60s` 强制人工审阅单**（`TaskPanel`）：支持本地离线模板与大模型结构化 JSON 成稿，在落盘或写入备忘前必须在手机/桌面审阅面板完整展示标题与正文，用户 60 秒内亲自点击确认才执行写入。 | `App/SLPilotAssistant.swift` `SLDraftHumanReviewSheet` + `sl_pilot_engine.py`。 |
| `G12-05` | `Mac/WeChatComposer.swift:1-99`、`Mac/Pilot/ContinuationPolicy.swift:1-109` | 聊天/邮件草稿安全填入红线：针对微信等自绘聊天窗先采样聊天标题区灰度像素指纹核对目标会话未发生切换，且**只允许填入输入框草稿**；一切发送、删除、清空、转账、支付、安装、授权等高影响动作一律停下交由用户本人手动确认。 | `sl_pilot_engine.py` `HighImpactActionGuard` + 聊天标题像素指纹校验。 |

---

### 05 Follow Window 关注、通知、灵动岛与小组件（`N01–N07`，31 项）

| 编号 | 原仓定位（仅行为参照） | 原版交互、量化参数与状态流转 | SkyLine 原生自研落点、接口与协同方案 |
| --- | --- | --- | --- |
| `N01-01` | `Phone/DeliveryActivity.swift:1-110`、`Cloud/task_watch.go:55-135` | 支持三层关注粒度：① 关注当前单个桌面窗口（`32-hex watchKey`）；② 关注单个 Canvas 结构化会话；③ 开启整台电脑全局 Agent 任务关注。 | `App/SLFollowNotify.swift` `SLWatchSubscriptionManager` + `E:\SL-Desktop-Preview\companion\sl_watch_uia.py`。 |
| `N01-02` | `Phone/PhoneApp.swift:1095-1145`、`Phone/DeliveryActivity.swift:111-165` | 顶栏关注铃铛按钮 `ReminderBell`（首次展示延迟 `600ms` 弹出轻引导气泡）；长按或点管理展开当前已关注窗口/会话抽屉，支持单条取消与一键 `"全部取消关注"`。 | `App/SLFollowNotify.swift` `SLReminderBellButton` + `SLWatchedItemsSheet`。 |
| `N01-03` | `Windows/watch_windows.go` | Windows 宿主后台非侵入 UIA 观察器：不抢焦点、不激活最小化窗口，后台每 `1.5s` 轻量巡检 14+ 类 AI 工具窗口（Antigravity、Codex、Claude、DSH、Muse、Cursor、Windsurf、Trae、豆包、ChatGPT、Qwen、WorkBuddy、OpenCode、Cherry Studio）的停止钮/审批钮/提问卡与空闲态。 | `sl_watch_uia.py` `BackgroundWindowUIAWatcher`（与现有 `IdleDoneDetector` 深度融合升级）。 |
| `N01-04` | `Phone/DeliveryActivity.swift:166-225`、`Cloud/task_watch.go:258-295` | 跨设备关注目录对账 `WatchDirectory`：前台并发对账在线电脑的活跃关注表，对当前离线电脑的既有关注项安全保留不误清；若受关注窗口已在电脑关闭，标记为“窗口已关闭”并引导一键重选。 | `App/SLFollowNotify.swift` `reconcileWatchedDirectory()`。 |
| `N01-05` | `Phone/PairView.swift`、`Cloud/task_watch.go:20-30, 297-311` | 4 类提醒事件分项开关：`任务/本轮回复完成`、`需要审批或确认`、`需要补充回答`、`任务执行失败`，修改后即时同步至宿主与推送网关。 | `App/SLFollowNotify.swift` `SLWatchAlertPreferences`。 |
| `N02-01` | `Windows/watch_progress.go`、`Cloud/task_watch.go:165-215` | 7 态生命周期状态机：`delivered(已送达)` -> `running(执行中)` -> `turn_finished(本轮回复完成)` / `finished(整项命令结束)` / `turn_failed(本轮失败)` / `failed(执行失败)` / `input_required(等你回答)` / `approval(等你审批)`。 | `sl_watch_uia.py` `WatchProgressStateMachine` + `App/SLFollowNotify.swift`。 |
| `N02-02` | `Windows/watch_progress.go` | 宿主侧连续 `2-tick` 稳定态消抖：从 `running` 变为 `turn_finished` 必须连续两次巡检周期确认无新输出且停止按钮消失，杜绝思考停顿期误报完工。 | `sl_watch_uia.py` 双周期消抖计数器。 |
| `N02-03` | `App/Remote.swift`、`Shared/SLActivityAttributes.swift:52-61` | 严格区分 `uncertain(状态待核对)` 与 `done(已完成)`：当窗口句柄失效、UIA 树被系统隔离或屏幕锁定时，如实上报 `uncertain` 提示用户点开核实，绝不谎报完成。 | 沿用并强化 `SLDispatch.Status.uncertain` 语义边界。 |
| `N02-04` | `Cloud/task_watch.go:235-248`、`Cloud/watch_island.go:63-70` | 持久多轮会话与单次任务区分：`turn_finished` 与 `turn_failed` 发出提醒后保持关注订阅继续生效以迎接下一轮对话；仅单次命令终态 `finished / failed` 按规则自动结单。 | `sl_watch_uia.py` + `SLWatchSubscriptionManager`。 |
| `N03-01` | `Phone/DeliveryActivity.swift:226-265` | 用户首次点击关注铃铛时按需申请 `UNUserNotificationCenter` 通知授权；若系统状态为 `.denied`，仅非阻断展示一次跳系统设置开启通知引导条。 | `App/SLFollowNotify.swift` `SLNotificationAuthCoordinator`。 |
| `N03-02` | `Phone/DeliveryActivity.swift:266-310`、`Cloud/task_watch.go:38-54, 188-222` | 双轨高可靠推送：① **自签即用轨**：App 前后台驻留期触发本地 `UNNotificationRequest` + Windows 宿主直接调用用户可选配置的 Webhook（Bark / 飞书 / Telegram / 自建 HTTPS）；② **签名 APNs 轨**：APNs 设备令牌与 ActivityKit `pushToStart / pushTokenUpdates` 采用 `[0, 2, 8, 30]s` 指数退避注册并在令牌轮换时自动换新。 | `App/SLFollowNotify.swift` `SLPushTokenRegistrar` + `sl_watch_uia.py` Webhook/APNs 双轨投递器。 |
| `N03-03` | `Phone/PhoneApp.swift:815-890` | App 处在前台活跃时收到关注事件，在顶部安全区滑入紧凑冷银磨砂提醒横幅（不抢键盘焦点、点按直跳目标窗口/会话），并按唯一 `eventID`（`32-hex`）幂等去重合并。 | `App/SLFollowNotify.swift` `SLInAppWatchBanner`。 |
| `N03-04` | `Phone/DeliveryActivity.swift:311-329` | App 冷启动与 `scenePhase == .active` 回前台时自动向在线宿主拉取最近未确认事件快照，补齐锁屏断网期间错过的审批或完成状态。 | `App/SLFollowNotify.swift` `recoverMissedWatchEvents()`。 |
| `N03-05` | `Cloud/task_watch.go:126-132`、`Phone/PhoneModel.swift` | 解绑某台电脑或退出网关身份时，同步清空该设备全部 `task-watch` 订阅与推送令牌绑定，确保停发零骚扰。 | `App/SLFollowNotify.swift` 挂钩 `unlinkHost` 清理链。 |
| `N04-01` | `Shared/SLActivityAttributes.swift:95-124`、`Phone/PhoneApp.swift:891-965` | 在兼容现有 `sl://remote?slot=...&pull_clip=1` 基础上，向后兼容解析 `host=<id>&window=<id>&session=<id>&event=<id>&mode=canvas|core` 查询参数（保持 `Shared/` 冻结文件无需改动，在 `App/SLFollowNotify.swift` 解析扩展 query items）。 | `App/SLFollowNotify.swift` `SLDeepLinkRouter`（100% 兼容冻结的 `SLRemoteDeepLink`）。 |
| `N04-02` | `Phone/PhoneApp.swift:966-1035` | 无论 App 处于未启动冷启动、后台挂起还是前台浏览学习空间，点击通知/灵动岛/小组件均能平滑切换至目标电脑与对应 Core 窗口或 Canvas 审批卡位置。 | `App/SLFollowNotify.swift` + `App/SL.swift` `onOpenURL` 事务队列。 |
| `N04-03` | `Phone/PhoneApp.swift:1036-1065` | 点击深链时若目标电脑恰好离线或正在切网重连，展示优雅的“目标电脑暂未连通 · 最后事件摘要”过渡卡并提供一键重试与离线草稿预写。 | `App/SLFollowNotify.swift` `SLDeepLinkOfflineFallbackCard`。 |
| `N04-04` | `Phone/PhoneApp.swift:1066-1093` | 点击历史残留的旧通知且对应设备已被解绑移除时，拦截跳转、弹出轻提示 `"该电脑已解除绑定"` 并安全停留在设备主列表。 | `App/SLFollowNotify.swift` 已移除设备安全校验。 |
| `N05-01` | `LiveActivity/StationActivity.swift:1-42`、`Widgets/PulseWidgets.swift:1-190`、`SLWidget/SLWidgetBundle.swift` | 完整打磨锁屏实时活动、紧凑岛（左右翼）、最小岛与展开岛四形态信息密度，精确区分连接中、可控、待审批、待回答、已完工与失败 6 类状态呈现。 | `App/LiveActivityManager.swift` + `App/SLFollowNotify.swift` 驱动实时活动全状态映射。 |
| `N05-02` | `Phone/DeliveryActivity.swift:45-125`、`Widgets/PulseWidgets.swift:70-155` | 双模式灵动岛状态机：① **常驻关注窗口模式**（展示当前关注任务数与状态摘要）；② **单次投递回执模式**（未开常驻关注时发送指令，岛上临时展示送达回执，前台 `20s` / 锁屏 `60s` 后自动温和收起）。 | `App/LiveActivityManager.swift` `SLLiveActivityModeCoordinator`。 |
| `N05-03` | `Cloud/task_watch.go:336-356`、`Phone/DeliveryActivity.swift:126-165` | 高优决策 **`15 分钟（900s）` 防覆盖保护锁**：当任一受关注会话产生未处理的 `approval` 或 `input_required` 事件时，在 `900s` 内或用户处理前，其它后台窗口的普通 `running` 进度绝不抢占覆盖岛上告警标题与跳转目标。 | `App/LiveActivityManager.swift` `priorityDecisionLock(ttl: 900)` + 网关侧 `priorityWatch`。 |
| `N05-04` | `Shared/SLActivityAttributes.swift:70-89`、`SLWidget/SLWidgetBundle.swift:16-45` | 实时将最高优待处理项写入 `ContentState.dispatches` 首项使 `state.destination` 精确指向该槽位/会话，用户处理完毕后毫秒级刷新岛状态。 | `App/LiveActivityManager.swift` `syncAttentionDispatches(...)`。 |
| `N05-05` | `SLWidget/SLWidgetBundle.swift:28-43`、`App/LiveActivityManager.swift` | 合理设置每次更新的 `staleDate`（活跃连接 `3min`、后台关注 `30min`），超时自动呈现过期提示，会话彻底关闭或达系统 `8h` 边界时干净调用 `end(nil, dismissalPolicy:)`。 | `App/LiveActivityManager.swift` 生命周期回收器。 |
| `N06-01` | `Widgets/PulseWidgets.swift:114-185`、`LiveActivity/StationActivity.swift` | 灵动岛光泽交互体验：新事件上岛触发 `1.45s` `20°` 斜向高亮扫光；支持岛上光泽翻转微交互（见 1.2 节确认项 B：冻结模式下在应用内关注岛预览卡与锁屏通知操作提供交互扫光，授权扩展 `SLWidget` 时直嵌 `LiveActivityIntent` 免开应用 `180°` 星芒旋转 + `1.65s` 金属扫光按钮）。 | `App/SLFollowNotify.swift` `SLIslandSheenController`（支持 `SLWidget` 可选 `LiveActivityIntent` 增强）。 |
| `N06-02` | `Phone/PairView.swift`、`Phone/DeliveryActivity.swift` | 设置页提供两个独立开关：`"在灵动岛显示关注窗口"` 与 `"在灵动岛显示发送回执"`，关闭后立即停更或优雅收起对应模式的岛实例。 | `App/SLFollowNotify.swift` `@AppStorage("sl.island.watchEnabled")` & `@AppStorage("sl.island.receiptEnabled")`。 |
| `N06-03` | `Widgets/PulseWidgets.swift:120-160` | 自动检测 `accessibilityReduceMotion` 与 `ProcessInfo.processInfo.isLowPowerModeEnabled`：任一开启时停用金属扫光与持续重绘，仅保留静态清晰图标文字。 | `App/SLFollowNotify.swift` 低功耗与减弱动态守卫。 |
| `N06-04` | `App/LiveActivityManager.swift`、`plans/04-live-activity-and-persistent-notify.md` | App 冷启动时遍历 `Activity<SLActivityAttributes>.activities` 接管孤儿实例并去重；彻底根除视频解码回调按帧刷岛行为，仅在状态发生语义跃迁时节流更新，确保关注岛与远控状态完美合一。 | 重构加固 `App/LiveActivityManager.swift`。 |
| `N07-01` | `Widgets/PulseWidgets.swift:191-265`、`Shared/SLAgentQuickWidgetView.swift`、`SLWidget/SLWidgetBundle.swift` | 完整支持 `systemSmall`、`systemMedium`、`accessoryRectangular`、`accessoryInline` 四尺寸小组件；未配对设备时展示暖白/深灰高质感引导空态。 | `App/SLFollowNotify.swift` 快照驱动现有 `SLAgentQuickWidget`。 |
| `N07-02` | `Shared/SLActivityAttributes.swift:126-214`、`SLWidget/SLWidgetBundle.swift:52-77` | 连接状态变更、切窗、关注事件到达或设备在线探针更新时即时写入 `SLWidgetSnapshot`（含 `expiresAt` `180s` 过期时间线节点）并按需触发 `WidgetCenter.shared.reloadTimelines`。 | `App/SLFollowNotify.swift` `SLWidgetSnapshotPublisher`。 |
| `N07-03` | `Shared/SLAgentQuickWidgetView.swift`、`Shared/SLActivityAttributes.swift:95-113` | 点击小组件直达当前活跃电脑对应 Agent 窗口或待处理任务槽位。 | 复用 `SLRemoteDeepLink` 与 `SLDeepLinkRouter`。 |
| `N07-04` | `Shared/SLActivityAttributes.swift:195-214` | 严格限制写入 App Group（`group.com.li2nengnai.sl`）的字段仅为脱敏主机显示名、槽位状态、在线计数与时间戳，绝不写入证书私钥、Token、IP 或聊天隐私文本，且与学习数据互不干扰。 | `SLWidgetSnapshot` 最小化安全审计断言（写入 `App/Check.swift`）。 |

---

### 06 秒开诊断、七路切路、桌面宿主与自托管服务（`R01–R08` + `D01–D04` + `C01–C04`，66 项）

| 编号 | 原仓定位（仅行为参照） | 原版交互、量化参数与状态流转 | SkyLine 原生自研落点、接口与协同方案 |
| --- | --- | --- | --- |
| `R01-01` | `Peer/opening.go`、`Cloud/opening.go:1-120` | 使用单调时钟（`ContinuousClock`）对每次打开与切窗独立打点 6 个核心里程碑：`start(发起)`、`pair(鉴权通过)`、`channel(控制就绪)`、`frame(首帧解码)`、`actionable(首个可操作帧)`、`switchResume(切窗恢复)`。 | `App/SLRemoteRoutes.swift` `SLOpeningTraceRecorder`。 |
| `R01-02` | `Cloud/routes.go:130-143`、`Cloud/opening.go:30-45` | 失败与超时精确归入 12+ 固定枚举原因：`gather`、`signal`、`ice_answer`、`ice_channel`、`family(IPv4/v6栈不匹配)`、`dual6`、`noMap`、`phoneMap`、`hostMap`、`bothMap`、`captureError`、`decodeError`、`noPacket`、`frameIncomplete`。 | `App/SLRemoteRoutes.swift` `SLRouteFailureReason` + 宿主 `sl_route_agent.py` 握手诊断码。 |
| `R01-03` | `Cloud/opening.go:205-240` | 首帧上屏后开启 `30s` 稳定性观察窗，记录是否存在 `>500ms` 画面冻结缺口（`freeze`）或闪断重连，并在本地网络诊断页展示 Wi-Fi / 蜂窝分位数分布。 | `App/SLRemoteRoutes.swift` `SLOpeningQualityLedger`。 |
| `R01-04` | `Cloud/opening.go:275-305` | 当首帧由中继保底秒开（`relayFirst`）、随后后台直连探通无感接管（`promoted`）时，单独记录晋升耗时与节省的中继时长。 | `App/SLRemoteRoutes.swift` `recordRelayToDirectPromotion(ms:)`。 |
| `R02-01` | `Shared/PeerPreview.swift`、`Android/.../ConnectionCard.java` | 连接卡片 `ConnectionCard` 时序：若 `180ms` 内极速直连出画则免弹窗零打扰；超过 `180ms` 浮现冷银磨砂连接路径卡，每 `350ms` 刷新各路探针进度，出画后温柔停留 `620ms` 让用户看清命中的线路与延迟后淡出（亦可从顶栏信号标随时点开查看）。 | `App/SLRemoteRoutes.swift` `SLConnectionRouteCardView`。 |
| `R02-02` | `Shared/PeerPreview.swift`、`Peer/path_planner.go` | 卡片内并列展示 7 路候选实时状态（`未配置 / 探测中 / 待命可用 / 当前命中 / 受阻失败 / 已跳过`）与实测 `RTT ms`：① 上次有效热路径；② 局域网直连；③ 手动地址直连；④ IPv6 公网直连；⑤ IPv4 NAT 穿透直连；⑥ Tailscale 专网直连；⑦ 自建私有中转 / 默认服务器中转。 | `App/SLRemoteRoutes.swift` `SLCandidateRouteMatrix`。 |
| `R02-03` | `Phone/DirectAddressSettings.swift:1-215` | 每台电脑独立手动直连设置页：支持填写 IPv4、IPv6（自动兼容 `[::1]:47831` 或裸 IPv6 + 独立端口框）、DDNS 动态域名与端口（支持本机 VPN 转发回环 `127.0.0.1`），全程走 `wss://` + 叶证书 SHA-256 指纹固定，**零 ATS 明文例外修改**。 | `App/SLRemoteRoutes.swift` `SLDirectAddressSettingsSheet`。 |
| `R02-04` | `Phone/DirectAddressSettings.swift:216-295` | `"检查地址解析"` 实测按钮：调用系统双栈异步 DNS 解析（`getaddrinfo` 后台线程），即时汇报 `已解析 IPv4`、`已解析 IPv6`、`双栈 IPv4 + IPv6`、`域名无法解析` 或 `地址/端口格式错误`（自动脱敏不在日志留明文 IP）。 | `App/SLRemoteRoutes.swift` `SLDNSResolutionChecker`。 |
| `R02-05` | `Phone/DirectAddressSettings.swift:296-333` | 当连接命中用户配置的手动地址时，连接卡片与顶栏线路徽标明确标注 `"手动直连"`，设置页提供一键 `"恢复自动发现"`。 | `App/SLRemoteRoutes.swift` 手动路由标记与重置。 |
| `R03-01` | `Peer/peer.go`、`Peer/pionice/path_policy.go` | 增量候选并行竞速拨号：上次成功热路径与局域网/Tailnet 立即拨号；蜂窝网络下智能跳过无意义的私网 IPv4 盲等；若 `350ms` 直连未出画立即并联中继保秒开，同时后台继续探测直连。 | `App/SLRemoteRoutes.swift` `SLHappyEyeballsDialer`。 |
| `R03-02` | `Peer/portmap.go`、`Windows/net*.go` | 电脑宿主可选路由器端口自动映射（需用户在电脑端开启授权）：按 `PCP -> NAT-PMP -> UPnP-IGD` 顺序申请外部端口映射，并通过第二个独立 STUN 服务核验公网真实可达性，伴侣退出时自动清理释放端口。 | `E:\SL-Desktop-Preview\companion\sl_route_agent.py` `RouterPortMapper`。 |
| `R03-03` | `Peer/icetcp.go` | 当校园网/企业网防火墙封锁 UDP 时，局域网、手动地址与 IPv6 直连自动无缝回退至 TLS 1.3 `WSS / TCP` 传输（`TCP_NODELAY` 低延迟调优）。 | `App/SLRemoteRoutes.swift` + `sl_companion.py` UDP/WSS 双栈自适应传输层。 |
| `R03-04` | `Peer/path_planner.go` | **`pathPlanner` 中继无感切直连**：当中继已率先出画后，若后台直连或专网探针连续测得更优的 `RTT + 抖动中位数`，先在新路径完成挑战握手并请求首帧 IDR 关键帧，**确认新路径解码出真实有效画面后**原子切换主读流并释放中继，实现 0 黑屏、0 断触晋升。 | `App/SLRemoteRoutes.swift` `SLSeamlessPathPromoter` + `sl_companion.py` 双路并存平滑移交协议。 |
| `R03-05` | `Peer/control_order.go` | 切路与重选期间，所有鼠标按下/抬起、修饰键租约与文本指令均附带会话级单调递增 `seq`，宿主按 `seq` 严格保序去重执行，绝不因双路切换造成点击重放或顺序颠倒。 | `App/SLRemoteInput.swift` + `control_core.py` 单调 `input_seq` 仲裁器。 |
| `R04-01` | `Peer/health.go`、`Phone/PhoneModel.swift` | 视频流状态与控制通道健康度完全解耦：视频偶发大帧重传不影响发停止指令或拉剪贴板；控制心跳一旦超时立即冻结触控并发起快速重连。 | `App/SLRemoteRoutes.swift` `SLDualPlaneWatchdog`。 |
| `R04-02` | `Peer/video_pli.go`、`App/SLVideoDecoder.swift` | 开流首帧未到时按 `[500, 1100, 1750]ms` 阶梯主动请求关键帧（IDR/PLI）；播放途中若连续 `4s` 无新包自动触发流修复请求，满 `6s` 无流自动无缝重建媒体子通道。 | `App/SLRemoteRoutes.swift` 联动 `SLVideoDecoder.swift`。 |
| `R04-03` | `Phone/DesktopCanvas.swift`、`App/Remote.swift` | **5 秒画面鲜活度硬护栏**：只要当前屏幕上最后一帧解码时间戳距今超过 `5s`（或处于切窗等待/后台刚唤醒未收新帧态），画布右上角醒目展示 `"旧画面已暂停"` 徽标并硬拦截一切点击拖拽，防止对着定格旧画面盲点误操作电脑。 | `App/SLRemoteStage.swift` `SLFrameFreshnessInputGate(maxStaleSeconds: 5.0)`。 |
| `R04-04` | `Peer/mtu.go` | 路径 MTU 黑洞自愈：针对 VPN / PPPoE / 异网隧道大包分片被静默丢弃场景，检测到关键帧分片组装超时立即通知宿主将单包分片上限从 `1140B` 下调至 `900B` 并补发 IDR。 | `sl_route_agent.py` + `App/SLRemoteRoutes.swift` 自适应分片协商。 |
| `R05-01` | `Phone/PhoneApp.swift:1094-1160` | 画质四档切换菜单：`自动`（按链路带宽与 RTT 动态调节码率分辨率）、`流畅`、`高清`、`原画`（切换时带选择触感，且在画面静止 `700ms` 后自动补发一张高锐度文字清晰帧）。 | `App/SLRemoteStage.swift` `SLQualityTierMenu` + `sl_companion.py` `_VideoEncoder` 动态码控。 |
| `R05-02` | `App/SLVideoDecoder.swift`（SkyLine 核心性能红线） | 完整守护 `SLV1` 硬件 H.264 零拷贝 `AVSampleBufferDisplayLayer` 渲染链路，保持直连 **`84 FPS · 9 ms`** 实测水准不退化：维持 `80ms` 传输滞后主动丢帧、`1s` IDR 请求节流与 `RemoteTelemetry` `1Hz` UI 更新隔离。 | `App/SLVideoDecoder.swift` 核心快路零劣化回归断言。 |
| `R05-03` | `Peer/relay_budget.go`、`Cloud/media_budget.go` | 中继模式空闲省流机制：仅当走公网中继路径且用户连续 `120s / 300s / 900s` 无任何触控输入时，自动阶梯降帧进入低码率待机；手指一旦触碰屏幕毫秒级恢复满帧率。 | `App/SLRemoteRoutes.swift` `SLRelayIdleOptimizer` + `sl_companion.py`。 |
| `R05-04` | `Phone/PhoneModel.swift`、`Cloud/opening.go:30` | 监听 iOS `ProcessInfo.thermalStateDidChangeNotification` 与低电量模式：当手机达到 `.serious / .critical` 发热阈值时，自动向宿主请求平滑降低帧率上限（如 `84 -> 45fps`）并暂停 `EdgeFrost` 背景模糊计算以快速降温。 | `App/SLRemoteRoutes.swift` `SLThermalPowerGovernor`。 |
| `R06-01` | `Peer/network_change.go`、`Phone/PhoneModel.swift` | 基于 `NWPathMonitor` 的 Wi-Fi ⇄ 5G 蜂窝无缝热切：检测到默认路由接口切换或 Wi-Fi 信号劣化时，在 `1.25s–2.25s` 宽限期内后台并行拨通新接口备用连接，握手成功后平滑移交会话，不断开当前工作台。 | `App/SLRemoteRoutes.swift` `SLNetworkMigrationEngine`。 |
| `R06-02` | `App/Remote.swift`、`Peer/reconnect.go` | 弱网与断网自动恢复：进电梯彻底无网时进入安静等待网恢复态（不疯狂刷报错弹窗），一旦 `NWPathMonitor` 报告 `.satisfied` 立即发起快速重握手。 | `App/SLRemoteRoutes.swift` 指数退避与网络就绪即连状态机。 |
| `R06-03` | `Phone/PairView.swift`、`Phone/PhoneModel.swift` | 设置页新增 `"退到后台断开连接"` 五档选择：`立即断开`、`30 秒`、`1 分钟`、`3 分钟`、`5 分钟`（默认 `1 分钟`）。 | `App/SLRemotePairing.swift` `SLBackgroundDisconnectPolicy`。 |
| `R06-04` | `Peer/parked.go`、`Windows/session_park.go` | 后台驻留一次性恢复票据 `Parked Ticket`：App 切入后台进入上述 `30s–5min` 倒计时瞬间，**立即通知宿主停止推送音视频流并临时吊销鼠标键盘注入权限**（既省零后台流量又绝对安全）；若用户在倒计时内切回 App，凭内存中单次有效的 `resumeTicket` 毫秒级热恢复原窗口画面，超时则彻底销毁票据断开。 | `App/SLRemoteRoutes.swift` `SLParkedSessionTicket` + `sl_companion.py` `park_session / resume_parked`。 |
| `R07-01` | `Phone/TailnetSettings.swift:1-140`、`App/Remote.swift` | 完整保留 SkyLine 既有 `100.64.0.0/10` Tailscale 专网能力，新增每主机路由策略三选一：`全自动竞速`、`原生直连优先`、`Tailscale 专网优先`。 | `App/SLRemoteRoutes.swift` `SLTailnetPreferenceSheet`。 |
| `R07-02` | `Windows/tailnet*.go`、`Phone/TailnetSettings.swift:141-215` | 宿主端探测本机 Tailscale 服务 / 可选内嵌专网节点状态：向手机清晰汇报 `未登录(附授权引导) / 待管理员批准 / 在线(显示 100.x IP 与直连或 DERP 中转态)`，支持一键重连、退出登录与节点清理。 | `sl_route_agent.py` `TailscaleStatusInspector` + `SLTailnetSettingsSheet`。 |
| `R07-03` | `Phone/TailnetSettings.swift:216-280` | 支持在手机端为特定电脑手动指定或覆盖 Tailnet IPv4/IPv6 地址与端口并一键测试专网握手延迟。 | `App/SLRemoteRoutes.swift` `SLTailnetManualOverride`。 |
| `R07-04` | `Windows/vpn_helper.go` | Windows 宿主 **`"VPN 分流助手"`**：自动扫描本机活动虚拟网卡（Clash / Mihomo / Sing-box / v2rayN TUN 模式）与物理网卡出口网段，一键生成可直接复制粘贴的 `DOMAIN-SUFFIX` / `PROCESS-NAME` / 物理局域网 `IP-CIDR` `DIRECT` 直连规则，并提供 `15s` 双端实测验通按钮解决“开了梯子连不上局域网直连”痛点。 | `sl_route_agent.py` `VPNSplitTunnelAssistant` + `companion_ui.py` / 手机端远程诊断卡片。 |
| `R08-01` | `Relay/node.py`、`Relay/install.sh.in`、`Relay/compose.yaml` | 提供 SkyLine 自托管私有中继一键部署套件（基于标准 `coturn` `use-auth-secret` 动态短期凭证 + 轻量 TLS 密文转发，支持 Docker Compose 或单脚本部署），启动后自动在终端输出 `24` 位十六进制绑定码与配对二维码。 | `E:\SL-Desktop-Preview\deploy\relay_gateway\` 自研部署包与健康自检脚本。 |
| `R08-02` | `Cloud/private_relay.go:80-210`、`Phone/PairView.swift` | 手机端支持扫码或输入 `24` 位绑定码认领绑定多个自有中继节点，支持自定义节点备注名（`<=32` 字，如“香港轻量”“家里 NAS”）及随时移除节点。 | `App/SLRemoteRoutes.swift` `SLPrivateRelayManagerSheet`。 |
| `R08-03` | `Cloud/private_relay.go:211-265`、`Cloud/relay_policy.go` | 三档私有中继路由模式切换：① `优先直连（直连不通走私有中转）`；② `优先私有中转`；③ `仅使用私有中转`（强制禁止任何公网第三方 STUN/中转探测，数据 100% 仅经本人私有节点）。 | `App/SLRemoteRoutes.swift` `SLPrivateRelayRoutingMode`。 |
| `R08-04` | `Cloud/private_relay.go:240-260` | `"允许默认服务器中转兜底"` 独立布尔开关：在 `优先直连` 或 `优先私有中转` 下若自有节点宕机可按开关决定是否退回默认香港 ECS 线路；选 `仅私有中转` 时该开关自动置灰关闭。 | `App/SLRemoteRoutes.swift` 兜底策略严格门控。 |
| `R08-05` | `Cloud/private_relay.go:180-293` | 手机与宿主间的私有中继配置采用单调递增 `Revision` 乐观锁同步并签发 `600s` 短期 `HMAC-SHA1` TURN 临时用户名密码（绝不在磁盘明文暴露节点主密钥）；同步冲突（`409`）或节点离线时清晰告警并按策略安全回退。 | `App/SLRemoteRoutes.swift` + `sl_route_agent.py` 动态 TURN 凭证派生器。 |
| `D01-01` | `Windows/tray*.go`、`Windows/ui*.html`、`Mac/MacApp.swift:1-260` | Windows 桌面伴侣系统托盘与紧凑主控面板：支持 `"允许远程连接"` 一键断网总闸、弹出一次性动态二维码与 8 位绑定短码、开机自启动开关、关闭主窗口隐藏到托盘继续运行开关。 | 升级 `E:\SL-Desktop-Preview\companion\companion_ui.py` 托盘与主控界面。 |
| `D01-02` | `Windows/permissions*.go`、`Mac/PermissionGuide.swift` | 首次启动环境自检卡片：逐项绿灯核验屏幕捕获引擎（WGC/DXGI）、UIA 输入注入权限、本机监听端口 `:47831` 防火墙规则及音频环回可用性，异常项提供一键修复指引。 | `companion_ui.py` `PreflightChecklistPanel`。 |
| `D01-03` | `Windows/devices*.go`、`Cloud/commerce.go:460-535` | 电脑端已授权手机设备管理表：显示每台绑定手机名称、最后连接时间与当前活跃线路，支持电脑端单方点击 `"撤销此手机信任"`（立即踢下线并吊销公钥指纹）。 | `sl_companion.py` DPAPI 设备信任管理 + `companion_ui.py` 设备页。 |
| `D01-04` | `Windows/status*.go` | 电脑端实时展示三条接入通道状态灯：局域网/本机监听、Tailscale 专网 IP、自建中继/ECS 隧道连通延迟与当前视频编码帧率。 | `companion_ui.py` 多通道实时仪表栏。 |
| `D01-05` | `Windows/update*.go`、`Cloud/update_notice.go` | 伴侣端协议版本号自检与本地安全更新检查提醒（不静默后台强更重启以免打断正在跑的 Agent 任务）。 | `sl_companion.py` 版本元数据与更新检查器。 |
| `D02-01` | `Windows/capture*.go`、`Windows/encoder*.go` | 宿主捕获与编码器状态机：实时上报编码器模式（硬件 NVENC/AMF/QSV/MF `ready`、异常冷却 `cooldown` 或软件快编 `fallback`），提取高清窗口图标，遇到最小化或 DWM 全黑帧自动识别并向手机发结构化提示。 | `sl_companion.py` `_VideoEncoder` & `_FastWin32Capturer` 健康遥测增强。 |
| `D02-02` | `Mac/WakePolicy.swift:1-55`、`Windows/power_windows.go` | 电脑端四档防休眠策略（通过 Win32 `SetThreadExecutionState` 实现）：`按系统默认设置`、`接电时允许息屏但保持主机在线`、`仅接交流电源时防止息屏睡眠`、`始终保持唤醒`。 | `control_core.py` `PowerWakePolicyManager`。 |
| `D02-03` | `Mac/WakePolicy.swift:56-150`、`Windows/lid_windows.go` | 笔记本 **`"合盖不休眠"` 限时安全租约**：仅允许按明确时长开启（接电源支持 `30 / 60 / 120 / 240 / 480` 分钟；纯电池须剩余电量 `>30%` 且仅限 `10 / 15 / 30` 分钟），后台每 `5s` 巡检供电变化、电量跌破 `30%` 或 CPU/机身高温告警，一旦触发或倒计时结束**无条件恢复系统原合盖睡眠设置**（防止笔记本放进背包闷烧）。 | `control_core.py` `SafeClamshellLeaseGuard`（Win32 Power Setting GUID 临时租约 + 独立守护进程崩溃兜底恢复）。 |
| `D02-04` | `Windows/desktop_switch.go` | Windows 桌面边界切换自愈：在用户锁屏（`Win+L` `Winlogon` 桌面）、UAC 弹窗安全桌面、RDP 远程接管及系统睡眠重新唤醒后，自动检测输入桌面句柄变化并平滑重建抓屏与 `SendInput` 上下文，不僵死崩溃。 | `sl_companion.py` & `control_core.py` `OpenInputDesktop` 动态重绑定守护。 |
| `D02-05` | `Windows/privacy_windows.go`、`pilot_sketch.go`、`pilot_captions.go` | 宿主所有屏幕覆盖层（隐私黑幕、Pilot 12 层涂鸦窗、Pilot 实时字幕窗、虚拟引导光标）统一纳入单一看门狗与全局物理退出快捷键（`Ctrl+Alt+P` / `Esc`），主进程异常退出时子守护立即清场。 | `control_core.py` `OverlaySafetyWatchdog`。 |
| `D03-01` | `Windows/canvas*.go` | 宿主后台多源会话发现协程采用文件系统变更通知（`ReadDirectoryChangesW` / 增量 `mtime` 缓存）与按需拉起 ACP 进程，无人查看 Canvas 时保持接近 `0%` CPU 占用。 | `sl_canvas_bridge.py` 增量文件索引器。 |
| `D03-02` | `Windows/watch_windows.go`、`Mac/WeChatComposer.swift` | 针对 Antigravity、Cursor、VS Code、微信等 Chromium/Electron 或自绘 UI 窗口，结合 UIA 控件树与局部标题区像素指纹校验，确保后台任务状态巡检与输入框定点聚焦稳健不漂移。 | `sl_watch_uia.py` & `control_core.py` 原生应用专配表。 |
| `D03-03` | `Windows/speaker_windows.go`、`Windows/sky_windows.go` | 宿主自动监听默认音频渲染设备切换（如插拔蓝牙耳机/显示器音响自动无缝重绑 WASAPI 环回）以及 `VB-CABLE` 状态变化，并向手机实时汇报工具与音频进度。 | `sl_audio_wasapi.py` `IMMNotificationClient` 默认声卡热切换。 |
| `D03-04` | `Windows/input_windows.go` | 当目标前景窗口以管理员权限运行而伴侣为普通权限触发 Windows UIPI（用户界面特权隔离）拦截输入时，宿主精确捕获错误并向手机端提示 `"当前窗口具有管理员权限，请以管理员身份运行电脑伴侣后操控"`。 | `control_core.py` UIPI 权限级别比对与精准报错。 |
| `D04-01` | `Android/.../RemoteLoupe.java` | 将 Android 端独具优势的 **宽幅横条阅读放大镜 + 画布源双色联动框 + 20×3pt 词位刻度线** 100% 原生自研移植入 iOS `SLRemoteStage.swift`（与 `W09-03` 闭环合一）。 | `App/SLRemoteStage.swift` `SLWideReadingLoupeView`。 |
| `D04-02` | `Android/.../LandscapePointer.java` | 将 Android 端横屏侧轨 **单手 `400ms` 原地长按拖拽锁 + 触点呼吸光斑** 100% 原生自研移植入 iOS `SLRemoteInput.swift`（与 `W06-02` 闭环合一）。 | `App/SLRemoteInput.swift` `SLSideRailDragCoordinator`。 |
| `D04-03` | `Android/.../ConnectionCard.java`、`DirectAttempts.java` | 将 Android 端连接卡片的 **多路实时 RTT 毫秒跳动与直连逐项失败诊断展开表** 100% 原生自研移植入 iOS `SLRemoteRoutes.swift`（与 `R02-01/02` 闭环合一）。 | `App/SLRemoteRoutes.swift` `SLConnectionRouteCardView`。 |
| `D04-04` | `Cloud/main.go:390-396`、`Docs/CollaborationChecklist.zh-CN.md` | 服务端/宿主协议统一对设备与请求 `UUID` 做大小写无关规整（兼容 Swift 大写 UUID 与其它端小写 UUID）；Android 独有的 APK 自下载覆盖安装与支付宝账单模块明确在规范归档边界，不向纯 iOS 工程掺入无关代码。 | `sl_companion.py` & `relay_gateway` UUID 大小写规整器。 |
| `C01-01` | `Phone/AppleLogin.swift:1-202`、`AccountEntry.swift:1-271`、`Cloud/apple_login.go`、`email_accounts.go` | 坚持 SkyLine **个人免登录局域网/专网直连优先**；当用户连接开启了身份鉴权的自托管协同网关时，客户端完整支持 Token 鉴权、Sign in with Apple 挑战验签及邮箱 `6` 位验证码（`60s` 冷却、`10min` 有效、最多 5 次试错）登录/重置协议。 | `App/SLRemoteRoutes.swift` `SLGatewayAuthClient`（仅在配置自建网关时按需显示，绝不阻拦日常直连）。 |
| `C01-02` | `Phone/PhoneModel.swift`、`Phone/PairView.swift` | 网关会话 `90 天` 令牌到期或失效时顶部温和提示重新验证；退出网关账号时明确提供 `"保留本机已配对的直连电脑"` 勾选默认开启，不因退网关误删本地信任。 | `App/SLRemoteRoutes.swift` `SLGatewaySessionBanner`。 |
| `C01-03` | `Cloud/email_accounts.go:220-248`、`Cloud/commerce.go:400-510` | 在自建网关执行密码重置或紧急安全吊销时，原子级将名下所有旧设备令牌标为 `revoked` 并同步通知宿主清理旧会话。 | `deploy/relay_gateway` 设备吊销事务。 |
| `C01-04` | `Cloud/account_deletion.go:1-186`、`Phone/PairView.swift` | 两阶段彻底抹掉数据：用户输入确认词触发删除后，先原子写入 `erase.pending` 持久标记（即使中途闪退重启也会自动续删到底），彻底擦除 Keychain 私钥、草稿库、加密发送历史、关注订阅与自建网关记录。 | `App/SLRemotePairing.swift` `SLTwoPhaseDataEraser` + 网关 `eraseMarked`。 |
| `C02-01` | `Cloud/commerce.go:1-300`、`Phone/Membership.swift:1-811`（私有化去商业墙适配） | 上游用于商业变现锁定的所有 Pro 门禁（全屏控制、电脑隐私屏、每日文件上传次数、Follow Window 任务提醒、SkyDive、多私有中继节点），在 SkyLine 私有个人版中 **默认永久满血全开**，不植入任何 StoreKit 内购墙或第三方收款码。 | `App/SLRemotePairing.swift` `SLEntitlementPolicy.privateFullAccess`（全功能无锁直通）。 |
| `C02-02` | `Cloud/upload_quota.go`、`Cloud/speech.go:28-90` | 将上游配额计数器转化为保护用户自有钱包的 **“本地/自建网关每日 API 安全预算阀门”**：用户可自主设置每日云语音转写次数上限或中继流量提醒阈值，防止后台误触或异常死循环耗尽自有云额度（默认不限）。 | `App/SLRemoteRoutes.swift` `SLSafetyBudgetLimiter` + 网关可选限额环境变量。 |
| `C02-03` | `Cloud/watch_time.go:1-135`、`Cloud/relay_account.go:1-120` | 个人协同连接账本面板：在手机设置页可视化展示近 7 天直连时长 vs 中继时长占比、中继无感晋升直连次数、Wi-Fi/蜂窝首帧秒开命中率与累计附件传输字节数。 | `App/SLRemoteRoutes.swift` `SLCollaborationMetricsView`。 |
| `C03-01` | `Cloud/system_push.go:1-260`、`Cloud/support_inbox.go:1-126` | 支持自托管网关系统通知订阅开关（如服务器磁盘/证书到期或中继维护推送），以及从手机一键提交图文问题备忘直达电脑宿主 `diagnostics/` 目录或自建收件箱。 | `App/SLRemotePairing.swift` + `deploy/relay_gateway` 通知与备忘接口。 |
| `C03-02` | `Cloud/friends.go`、`sponsors.go`、`newsletter.go`、`team.go`（私有纯净边界） | 经文件级清点确认：上游的好友邀请返利裂变（`friends.go`）、官网赞助商广告位（`sponsors.go`）、营销邮件群发（`newsletter.go`）与多客服运营后台（`team.go`）属于商业推广后台，SkyLine 明确保持零广告、零裂变弹窗纯净架构。 | 在 `App/Check.swift` 保持纯净无商业推广组件验证。 |
| `C04-01` | `Cloud/main.go:305-485` | 自托管轻量协同网关 — 双出站加密信令队列：手机与电脑均仅需向外发起 HTTPS/WSS 出站连接即可穿透任意无公网环境；网关内部将 **`interactive` 交互控制队列置于 `attachment` 大文件分块队列之前优先调度**，且当宿主停止拉取超 `18s` 时立即返回 `504` 快速离线反馈。 | `E:\SL-Desktop-Preview\deploy\relay_gateway\gateway_server.py`（或 Go 单二进制可选镜像）双优先级通道。 |
| `C04-02` | `Cloud/preview.go:1-185`、`Cloud/media_budget.go:1-82` | 自托管网关 — 端到端密文流媒体房间（`liveRoom`）：精确配对同一会话的一主一从两条二进制 WebSocket，全程仅在内存流式转发端到端加密密文（零明文落盘、零 IP 持久化），支持配置 `SL_RELAY_KBPS` 令牌桶平滑限速与 `6s` 配对超时/`25s` 静默自动回收。 | `deploy/relay_gateway` 密文流转发室。 |
| `C04-03` | `Cloud/task_watch.go`、`Cloud/watch_island.go:1-116` | 自托管网关 — 推送投递桥：支持配置个人 Apple Developer APNs `.p8` 密钥（`50min` JWT 缓存签名）或 Webhook 转发，完整实现普通提醒推送、ActivityKit Live Activity 远程实时更新、多任务 `15min` 高优岛防冲刷仲裁及 `410` 失效令牌自动清理。 | `deploy/relay_gateway` `push_bridge` 模块。 |
| `C04-04` | `Cloud/pilot_speech.go:1-100`、`Cloud/speech_live.go` | 自托管网关 / 宿主 — 独立流式语音代理服务：将 DashScope / OpenAI / 本地 Whisper 流式 ASR API Key 严格隔离在服务端或电脑宿主本机环境变量中，手机通过已鉴权会话流式上传 `16kHz` PCM 拿回增量文字，提供 `/health` 探针、一键 Docker 启停与完全停用能力。 | `deploy/relay_gateway` & `sl_pilot_engine.py` `speech_proxy`。 |

---

### 07 微交互、精确时序、无障碍与动态降级单独验收（`M01–M09`，36 项）

| 编号 | 原仓定位（仅行为参照） | 原版交互、量化参数与状态流转 | SkyLine 原生自研落点、接口与协同方案 |
| --- | --- | --- | --- |
| `M01-01` | `Phone/PhoneApp.swift:208-295` | 远程工作区首次展开揭示时长约 `640ms`；系统开启 `accessibilityReduceMotion` 时自动缩短为 `120ms` 淡入，并彻底停用一切无限循环背景与流光动画。 | `App/SLRemoteTheme.swift` `SLWorkspaceRevealModifier`。 |
| `M01-02` | `Phone/PhoneApp.swift:530-590` | 连接过程文案分 `320ms` 与 `420ms` 两段式渐进显现，局域网毫秒级秒开时不闪现任何加载文字干扰视线。 | `App/SLRemotePairing.swift` 两段延迟状态揭示器。 |
| `M01-03` | `Phone/DesktopCanvas.swift`、`Phone/PhoneApp.swift:600-635` | 首个解码视频帧上屏执行约 `230ms` 透明度显影过渡，柔和衔接等待占位底色。 | `App/SLRemoteStage.swift` 首帧显影动画。 |
| `M01-04` | `Phone/PairView.swift`、`Phone/PhoneApp.swift` | 在线主机翡翠绿点状态变化与当前聚焦窗口徽标切换采用平滑弹簧插值，无布局抖动。 | `App/SLRemotePairing.swift` & `SLRemoteStage.swift`。 |
| `M02-01` | `Phone/PairView.swift:120-210` | 扫码取景框四角冷银呼吸导引线与识别到有效二维码瞬间的聚焦收束微反馈。 | `App/SLRemotePairing.swift` `SLQRViewfinderOverlay`。 |
| `M02-02` | `Phone/PairView.swift:717-775` | 8 位短码输入第 8 位填满后约 `200ms` 边框高亮与轻触确认；按退格删回 7 位立即解除提交态允许重新触发校验。 | `App/SLRemotePairing.swift` `SLSegmentedCodeInput`。 |
| `M02-03` | `Phone/PairView.swift:780-820` | 设置页与多设备列表向上滚动越过阈值时，顶部紧凑导航标题以约 `160ms` 平滑浮现。 | `App/SLRemotePairing.swift` 滚动吸顶标题栏。 |
| `M02-04` | `Phone/PairView.swift:830-1030` | 深浅定时跨午夜时间轴预览、指针四色对比卡与触控移速试用面板均保持 `60/120Hz` 零滞后实时响应。 | `App/SLRemotePairing.swift` 交互式偏好预览组件。 |
| `M03-01` | `Phone/PhoneApp.swift:1420-1468` | 切换目标窗口成功确认时扫过一道冷银翡翠单次光波：绑定单调 `waveTriggerID` **确保每次切窗严格只播放一次**（绝不因父视图重绘重播），且受 `"切窗光波"` 偏好开关独立控制。 | `App/SLRemoteStage.swift` `SLWindowSwitchWaveOverlay`。 |
| `M03-02` | `Phone/PhoneApp.swift:1094-1180` | 更多工具浮层弹出约 `140ms`、宽屏选窗抽屉展开约 `250ms`，切换画质档位触发单次 `selection` 触感，所有操作钮具备 `0.97` 按压微缩回弹。 | `App/SLRemoteStage.swift` 工具菜单动效规范。 |
| `M03-03` | `Phone/PhoneApp.swift:2086-2185` | 窗口被挡/失焦警示横幅顶部滑入以及进入/退出横屏全屏过渡平滑连贯，无黑块闪烁或安全区跳变。 | `App/SLRemoteStage.swift` 横幅与全屏几何过渡。 |
| `M03-04` | `Phone/PhoneApp.swift:1150-1195` | 竖屏分隔条拖动跨入原始画面比例 `<=9pt` 吸附区瞬间**仅震动一次**，在吸附死区内微移绝不连续触发马达震动。 | `App/SLRemoteStage.swift` `isSnapped` 边沿跳变触感门锁。 |
| `M04-01` | `Phone/DesktopCanvas.swift:960-1015` | 单指长按 `120ms` 出现进度环、`320ms` 闭合满环并同步触发单次 `.medium` 锁定触感，移动取消时进度环瞬时干净消隐。 | `App/SLRemoteInput.swift` `SLHeldDragProgressRing`。 |
| `M04-02` | `Phone/DesktopCanvas.swift:705-828` | 虚拟键盘 `⌘ / Ctrl / Alt / Shift / Fn / Caps` 选中锁定态采用高对比黑曜石/冷银反色胶囊，一眼可辨当前是否处于组合键状态。 | `App/SLRemoteInput.swift` `SLVirtualKeyCapView`。 |
| `M04-03` | `Phone/DesktopCanvas.swift:852-876` | 虚拟键盘按键只在 `touchDown` 首帧触发一次轻触反馈，`>250ms` 自动连发循环中硬性屏蔽触感调用。 | `App/SLRemoteInput.swift` 连发静默触感锁。 |
| `M04-04` | `Phone/DesktopCanvas.swift:482-525`、`Phone/PhoneApp.swift` | 语音与键鼠输入模式切换约 `420ms`；虚拟键盘展开约 `160ms` 敏捷响应、收起约 `270ms` 平滑落位。 | `App/SLRemoteInput.swift` 非对称升降动画曲线。 |
| `M05-01` | `Phone/RadioControl.swift:69-160` | 录音全流程四点差异化反馈：① 按下起录轻触；② 上滑越过 `-44pt` 取消线警示触感+变红；③ 滑回 `-34pt` 恢复收音选择触感+回绿；④ 松手提交/取消收尾反馈。 | `App/SLRemoteVoice.swift` `SLHoldToTalkHapticChoreography`。 |
| `M05-02` | `Phone/RadioControl.swift:161-259` | 底部胶囊分裂展开约 `440ms`、点击发送收缩态约 `300ms`、松手脉冲消散约 `160ms`。 | `App/SLRemoteVoice.swift` `SLSplitVoiceCapsuleView`。 |
| `M05-03` | `Phone/RadioControl.swift:120-185` | `TranscriptBalloon` 随流式字句增长平滑自适应高度（最高限高内部可滚），切去键盘编辑时文字零闪烁交接。 | `App/SLRemoteVoice.swift` `SLTranscriptBalloonView`。 |
| `M05-04` | `Phone/RadioControl.swift:211-259` | `RecordingHalo` 在环境静音段自动降低帧率与振幅节省 GPU，停止录音或被打断时平滑归零。 | `App/SLRemoteVoice.swift` `SLRecordingHaloCanvas`。 |
| `M06-01` | `Phone/AgentConversation.swift:1891-1955` | Canvas 消息发出时约 `420ms` 上浮入列、`180ms` 浮现等待响应指示、与系统软键盘 `240ms` 避让协同一致。 | `App/SLAgentCanvas.swift` 消息入列过渡。 |
| `M06-02` | `Phone/AgentConversation.swift:1930-1958` | 约 `200ms` 送达标记切换：明确用空心待发环区分“手机刚点发送”，用实心翡翠冷银双勾标识“电脑宿主已确认接收”。 | `App/SLAgentCanvas.swift` `SLMessageDeliveryBadge`。 |
| `M06-03` | `Phone/AgentConversation.swift:2210-2265` | `256KB` 分块上传进度条采用单调平滑插值（不回跳闪烁），遇断网超时立刻转为琥珀色重试态。 | `App/SLRemoteAttachments.swift` `SLUploadProgressLine`。 |
| `M06-04` | `Phone/AgentConversation.swift:2230-2290` | 从托盘移除单个附件、取消队列或从历史库取回草稿时，采用自然弹簧补位回弹。 | `App/SLRemoteAttachments.swift` 托盘布局过渡。 |
| `M07-01` | `Phone/PhoneApp.swift:411-485`、`AgentConversation.swift:757-793` | Core ⇄ Canvas 空间切换标志穿越动画（标准 `1610ms` / 减弱动态 `180ms`）与首次引导气泡 `180ms` 轻快消隐。 | `App/SLAgentCanvas.swift` `SLSpacePassageTransition`。 |
| `M07-02` | `Phone/AgentConversation.swift:920-1010` | 会话侧栏抽屉滑出约 `230ms`、切换不同会话内容淡入约 `240ms`、切换项目/工具筛选列表重排约 `360ms`。 | `App/SLAgentCanvas.swift` 侧栏与列表时序。 |
| `M07-03` | `Phone/AgentConversation.swift:1310-1550` | 会话时间线上下边缘柔和雾化渐隐；全文检索跳到目标历史消息后施加 `1.2s` 柔和冷银底色脉冲高亮帮助视线瞬间锁定。 | `App/SLAgentCanvas.swift` 阅读渐隐遮罩与搜索定位高亮。 |
| `M07-04` | `Phone/AgentConversation.swift:2922-3095` | `AgentFan` 与选文转发扇形卡：按压反馈约 `390ms`、扇面展开约 `420ms`、点空白收起约 `180ms`；**扇面展开瞬间用 `.light` 冲击触感，手指滑过不同扇区目标切换用 `selection` 刻度触感**。 | `App/SLAgentCanvas.swift` 双级扇形触感引擎。 |
| `M08-01` | `Phone/PhoneApp.swift:1095-1135`、`AgentConversation.swift:1046-1119` | 顶栏关注铃铛开启关注时的轻巧摆动反馈，以及待审批（金珀色）、新回复（翡翠冷银）卡片的克制微高亮。 | `App/SLFollowNotify.swift` & `SLAgentCanvas.swift`。 |
| `M08-02` | `Widgets/PulseWidgets.swift:114-185` | 灵动岛与通知预览卡非对称扫光时序：方向变化约 `1650ms`、新事件扫掠约 `600ms`、金属光泽约 `1250ms`、关注计数数值翻动约 `550ms`（`.contentTransition(.numericText())`）。 | `App/SLFollowNotify.swift` 光泽与数字翻牌动效。 |
| `M08-03` | `Cloud/task_watch.go:336-356`、`Phone/DeliveryActivity.swift` | 多任务密集并发上报状态时，前端以 `250ms` 窗口合并刷新且严格保留最高优先级（`审批 > 提问 > 失败 > 完成 > 运行中`）最新事件不丢失。 | `App/SLFollowNotify.swift` 事件优先级节流器。 |
| `M08-04` | `Widgets/PulseWidgets.swift:120-160` | 逐一核验开启低电量模式与系统减弱动态效果时，岛上、锁屏与前台横幅自动去除流光动画并保持高对比度清晰可读。 | `App/SLFollowNotify.swift` 降级实测断言。 |
| `M09-01` | `Phone/PairView.swift`、`Phone/DesktopCanvas.swift` | 建立全局唯一触感门面 `SLHaptics`（封装 `selection / light / medium / rigid / success / warning / error`）：当用户关闭 `"触感反馈"` 总开关时，全 App 所有模块 **100% 零震动调用**。 | `App/SLRemotePairing.swift` `SLHaptics` 全局总闸。 |
| `M09-02` | `Phone/PairView.swift:1036-1095` | 逐项关闭 `背景动态`、`录音光晕`、`切窗光波`、`发送动效` 时核验：录音中、切窗完成、已送达等所有状态均同步具备明确的文字徽标或图标变化，绝不出现“关了动画就不知道发没发出”的盲区。 | 全模块非动画状态文案冗余保障。 |
| `M09-03` | `Phone/DesktopCanvas.swift:203-205, 401-402`、`AGENTS.md` | 全部新增界面与自定义手势控件完整补齐 `accessibilityIdentifier`、`accessibilityLabel`、`accessibilityValue`、`accessibilityHint` 与无障碍自定义动作（如 VoiceOver 下直接触发右键、滚轮、取消录音、审批按钮）。 | 全新建 `App/SL*.swift` 无障碍属性全覆盖 + `App/Check.swift` 校验。 |
| `M09-04` | `AGENTS.md`、`Phone/PairView.swift` | 适配系统动态字号（Dynamic Type 从 `xSmall` 至辅助大字号 `AX3`）：工具栏紧凑按钮支持 `ViewThatFits` / 滚动弹性布局，审批卡与设置表单自适应多行折行，零文字裁切遮挡。 | 全新建 `App/SL*.swift` `@ScaledMetric` 与弹性容器布局。 |

---

## 四、安全分批排期计划（Batch 2 – Batch 11）

> **单批执行纪律**：严格遵循「每完成一批 -> 跑通本地全量静态自检 -> 同步勾选 `Docs/CollaborationChecklist.zh-CN.md` 销号 -> 单次 `git commit` 并 `git push origin main` -> **立即停止并汇报销号账单，绝不轮询或等待 GitHub Actions CI**」。

| 批次 | 批次主题 | 覆盖分组与精确原子编号 | 本批销号数 | 累计协同销号 / 总数 | 主要落点文件 |
| --- | --- | --- | --- | --- | --- |
| **Batch 2** | **原视频 1:1 视觉与动效补完（学习空间）** | `A08`（第二屏深翡翠透光详情画布、三层错落半透玻璃内页、真实学习内容联动）+ `B01–B07`（磨砂透明档案袋双列半行错位、右高耳折射、真实封面分区磨砂透色、弧形弹性扇出、单卡抽拉抬升与 `400ms` 沉底遮罩回弹、左下标题编号与右下独立方钮） | 学习视觉 8 项 | `0 / 331`（独立视觉先导批） | `App/SLGlassArchive.swift`、`App/SLStudyPocket.swift`、`App/SLArchive.metal`、`App/SLArchiveRenderer.swift`、`App/SLStudyHall.swift`（承接保留工作树现有未提交 A08 半成品继续完成） |
| **Batch 3** | **配对多机、状态隔离、偏好试用与诊断底座** | `P01-01..05`、`P02-01..04`、`P03-01..05`、`P04-01..04`、`P05-01..06`、`P07-01..04`、`P08-01..04`、`M01-01..04`、`M02-01..04` | **40 项** | `40 / 331`（剩 291 项） | `App/SLRemotePairing.swift`、`App/Remote.swift`、`App/SLRemoteTheme.swift` + 宿主配对短码/吊销扩展 |
| **Batch 4** | **多窗多屏舞台、双模放大镜、截图流转、隐私遮屏与电脑系统声音** | `W01-01..05`、`W02-01..04`、`W03-01..04`、`W04-01..04`、`W05-01..05`、`W09-01..05`、`W12-01..03`、`W13-01..03`、`W14-01..03`、`M03-01..04` | **40 项** | `80 / 331`（剩 251 项） | `App/SLRemoteStage.swift`、`App/SLRemoteVoice.swift`（音频播放部）、`App/Remote.swift` + 宿主多屏/遮挡/隐私屏/`sl_audio_wasapi.py` |
| **Batch 5** | **横屏左右双轨鼠标、12 手势触控板、十态游标与全键位虚拟/实体键盘** | `W06-01..05`、`W07-01..05`、`W08-01..04`、`W10-01..04`、`W11-01..05`、`D04-01..04`、`M04-01..04` | **31 项** | `111 / 331`（剩 220 项） | `App/SLRemoteInput.swift`、`App/RemoteOverlay.swift` + 宿主 `control_core.py` 光标形态与拖拽/修饰键租约看门狗 |
| **Batch 6** | **防丢草稿箱、加密历史库、五源 256KB 分块附件与按住说话流式转写** | `I01-01..04`、`I02-01..04`、`I03-01..04`、`I04-01..05`、`I05-01..05`、`I06-01..04`、`V01-01..05`、`V02-01..04`、`M05-01..04`、`M06-01..04` | **43 项** | `154 / 331`（剩 177 项） | `App/SLRemoteVoice.swift`、`App/SLRemoteAttachments.swift` + 宿主 `sl_attachments.py` 与 UIA 输入框聚焦核验 |
| **Batch 7** | **Core ⇄ Canvas 双主页切换与多源 Agent 会话中枢（上篇：发现、侧栏筛选、时间线与富文本 AST）** | `P06-01..04`、`G01-01..04`、`G02-01..06`、`G03-01..04`、`G04-01..05`、`G05-01..04`、`G06-01..05`、`M07-01..04` | **36 项** | `190 / 331`（剩 141 项） | `App/SLAgentCanvas.swift`、`App/SLStudioSeat.swift` + 宿主 `sl_canvas_bridge.py`（Codex/Antigravity/Claude/DSH/ACP/LiveUIA + 脱敏器） |
| **Batch 8** | **Canvas 会话中枢（下篇：模型 11 档思考强度、排队打断、审批问卷卡与选文纸飞机转发）** | `G07-01..04`、`G08-01..04`、`G09-01..04`、`G10-01..05`、`G11-01..04` | **21 项** | `211 / 331`（剩 120 项） | `App/SLAgentCanvas.swift` + `sl_canvas_bridge.py` 审批/问卷/模型/中断闭环 |
| **Batch 9** | **Follow Window 关注、双轨推送通知、全场景深链、双模灵动岛光泽与小组件** | `N01-01..05`、`N02-01..04`、`N03-01..05`、`N04-01..04`、`N05-01..05`、`N06-01..04`、`N07-01..04`、`M08-01..04`、`M09-01..04` | **39 项** | `250 / 331`（剩 81 项） | `App/SLFollowNotify.swift`、`App/LiveActivityManager.swift`、`App/SL.swift` + 宿主 `sl_watch_uia.py` |
| **Batch 10** | **七路探测连接卡、中继无感切直连、手动 IPv4/v6/DDNS、专网分流、私有中继与轻量协同网关** | `R01-01..04`、`R02-01..05`、`R03-01..05`、`R04-01..04`、`R05-01..04`、`R06-01..04`、`R07-01..04`、`R08-01..05`、`C01-01..04`、`C02-01..03`、`C03-01..02`、`C04-01..04` | **48 项** | `298 / 331`（剩 33 项） | `App/SLRemoteRoutes.swift`、`App/Remote.swift` + 宿主 `sl_route_agent.py` + `deploy/relay_gateway/` |
| **Batch 11** | **桌面伴侣托盘/合盖安全租约守护 + SkyDive 实时传音与 Pilot 720 粒子全能语音视觉助手（收官清零批）** | `V03-01..04`、`V04-01..05`、`V05-01..05`、`G12-01..05`、`D01-01..05`、`D02-01..05`、`D03-01..04` | **33 项** | **`331 / 331`（剩 0 项，全量收官）** | `App/SLPilotAssistant.swift` + 宿主 `sl_pilot_engine.py`、`companion_ui.py`、`control_core.py` |

---

## 五、每批提交前强制本地静态门禁清单（8 道硬关卡）

每一批次在执行 `git commit` 与 `git push origin main` 前，必须在本地依次跑通以下全部 8 项自动化核验，任一项不过严禁推送：

1. **空白与合并冲突检查**：`git diff --check` 输出必须为 0 行报错。
2. **首页小草与丁达尔交互完整性检查**：核对 `SLMeadowAction`、`Media/Meadow.png`、`App/SLTyndall.swift`、`App/SLTyndall.metal` 无任何意外删改，首页关键无障碍入口标识（`quick-make`、`quick-remote`、`quick-studio`、`options`、`studio-entry`、`main-action`、`library`、`spaces`）100% 保持原位（保障 `SLCILightTests` 必过）。
3. **16 组冻结路径零差异断言**：运行脚本比对 `git diff HEAD -- App/Glass.swift App/SLTyndall.swift App/SLTyndall.metal App/SLHomeBrand.swift studio_handoff/SLStudioScene.swift App/Learning.swift Engine/Study.json Media Math Shared SLWidget project.yml .github/workflows/iphone.yml` 等冻结路径（除非某批经用户在审核时书面特批单点追加权限键，否则差异字节数必须严格等于 `0`）。
4. **学习引擎构建与数据配额核验**：执行 `(cd Engine && node prepare.mjs)`，并用 Python 校验生成的 `build/Study.json` 严格等于 **`4` 学科 / `992` 题 / `300` 闪卡 / `136` 笔记 / `88` 知识节点 / `153` 知识边**，且 `build/Grading.js` 包含 `evaluateAnswer`。
5. **Metal Uniform 16 字节对齐校验**：对所有改动过的 `.metal` 与对应 Swift `Uniforms` 结构体逐字段计算 `MemoryLayout<T>.stride` 与 `offset`，确认 `float3/simd_float3` 与 `float4` 边界在 C++/Metal 与 Swift 两侧严格 `16` 字节对齐无隐式填充错位。
6. **iOS 17.0 部署目标与高版本 API 守卫扫描**：全文正则扫描所有新增/修改 `.swift` 文件：
   - 所有 iOS 18+ API 必须包裹在 `if #available(iOS 18.0, *)` 内；
   - 所有 iOS 26+ API（如 `.glassEffect`、`GlassEffectContainer`）必须同时包裹在 `#if compiler(>=6.2)` 与 `if #available(iOS 26.0, *)` 内并提供 iOS 17–25 磨砂回退；
   - 调试环境变量（`SL_CHECK_*`、`SL_VALIDATE`）必须严格处在 `#if DEBUG` 编译块内（满足 `tools/check_ipa.py` 二进制扫描断言）。
7. **零新增 `WKWebView` 与零网页资源检查**：扫描 `App/` 新增修改文件确认 `WKWebView` 新增引用数为 `0`，确认仓库内无新增 `.html / .tsx / index.css` 打包资源。
8. **Route A 纯净合规与销号账本一致性检查**：扫描全仓确认零参考仓品牌词/BundleID/域名/源码残留；运行脚本核对 `Docs/CollaborationChecklist.zh-CN.md` 中 `[x]` 已勾选数量 + `[ ]` 未勾选数量严格等于 **`331`**。
