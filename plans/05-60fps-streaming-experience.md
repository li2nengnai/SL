# 05 · 60fps 串流体验深度规划

> **核心目标**：突破 Build 37 的 4–6 fps 幻灯片瓶颈，分阶段实现 **局域网 60fps（端到端 < 45ms）、香港中转异网 30–60fps 自适应（端到端 < 110ms）**，同时保持代码/聊天气泡小字如原生般锐利、iPhone 15 Pro 持续观看不发烫。
>
> **基线源码**：`E:\SL-Desktop-Preview\companion\sl_companion.py`（`AdaptiveStreamConfig`, `pack_binary_frame`, `capture_monitor_jpeg`, `_stream_loop`）、`App/Remote.swift`（`handleBinaryFrame`, `applyDecodedFrame`, `workbenchView`）。

---

## 一、Build 37 串流全链路耗时剖析（为何卡在 4–6 fps）

逐段检查现网代码，瓶颈非常明确，共 5 处硬阻塞：

| 链路环节 | Build 37 实际实现 | 典型单帧耗时 / 瓶颈 | 60fps 预算上限（16.6ms） |
| --- | --- | --- | --- |
| 1. Windows 抓屏 | `PIL.ImageGrab.grab(bbox=..., all_screens=True)`（GDI 拷贝全桌面） | 18–40 ms | <= 3 ms |
| 2. Windows 编码 | `PIL` 软件 `img.save(..., format="JPEG", optimize=True)`（`optimize=True` 二次遍历哈夫曼表！） | 15–35 ms + 单帧 80–220 KB | <= 4 ms（硬件 H.264/HEVC，P 帧仅 5–25 KB） |
| 3. 帧调度与流控 | `direct_interval = 0.16s`（理论最高 6.25fps）、`motion_interval = 0.25s`（4fps）、`max_inflight_frames = 2` | 强行 `sleep(0.16~0.25)`；高 RTT 下 2 帧窗口堵死 | 事件驱动/按需 60Hz，基于 BDP 动态窗口 |
| 4. iOS 帧解码 | `@MainActor` 内同步 `UIImage(data: jpegData)` + `UIGraphicsImageRenderer` 软件重绘整图 | 8–20 ms 阻塞主线程导致手势卡顿 | <= 2 ms（独立队列 `VideoToolbox` 硬解零拷贝） |
| 5. iOS 渲染与副作用 | SwiftUI `Image(uiImage:)` 每帧重算视图树 + 每 10 帧刷新 `LiveActivityManager` | 触发 SwiftUI Diff + ActivityKit IPC | `AVSampleBufferDisplayLayer` 直接上 GPU，绕开 SwiftUI Diff |

---

## 二、三阶段架构演进路线

不做“一口吃成胖子”的重写，按 **Stage 1（快速提至 20–30fps，兼容 SLF2）→ Stage 2（硬件编解码真 60fps，SLF3 协议）→ Stage 3（码控/温控/观测闭环）** 稳步交付。

### Stage 1 · SLF2 极速止血（1 周内可达 20–30 fps，零协议破坏）

1. **Windows 端提速**：
   - 抓屏层抽象 `FrameCapturer`：优先使用 **DXGI Desktop Duplication / Windows Graphics Capture（如 `dxcam` 或 WinRT WGC）**，失败时静默回退 `ImageGrab`；仅抓取目标窗口客户区 `crop_box`，杜绝每次抓全屏再裁切；
   - 编码关闭 `optimize=True`，优先使用 `PyTurboJPEG`（`libjpeg-turbo` SIMD 编码，耗时降至 2–5 ms）；
   - 流控放开固定间隔：**按帧抓拍起始时刻（frame-start pacing）**计周期，而非抓编完成后再固定 `sleep`（否则 12ms 抓编 + 33ms 休眠上限仅 ~22.2fps）：`direct_interval = 0.033s`（30fps 上限）、`motion_interval = 0.05s`（20fps），画面哈希未变时进入低频探测（100ms）零发包省电；
   - `max_inflight_frames = clamp(ceil(rtt_ms / 33) + 2, 2, 8)` **仅表示传输/ACK 在途窗口上限，不得作为 iOS 端同时持有的已解码位图缓存数**（4K 单张 RGBA 约 31.6 MiB；iOS 端维持单帧当前画布 + 串行后台解码，零积压）。
2. **iOS 端解耦主线程与渲染加速**（注：SLF2 与兼容 JSON 帧串行后台解码、静止 FPS 自动回落 0、移除逐帧 ActivityKit 写入已在主线落地）：
   - 下一步将画布渲染容器由 SwiftUI `Image(uiImage:)` 替换为轻量 `UIViewRepresentable` + `CALayer`（直接赋 `layer.contents = cgImage` 且 `CATransaction.setDisableActions(true)`），减少局部增量重绘与 SwiftUI body 重算；保留无底图拒绝与高清预览升原生分辨率校验。

### Stage 2 · SLF3 硬件编解码 60fps 管线（核心突破）

保持 WSS 端口 `47831` 单端口复用（天然穿透本机 `frpc` / 香港 ECS `frps`，无需开新 UDP 端口或折腾穿透），在握手 `auth_hello` / `pair_hello` 中增加能力协商字段 `"codecs": ["h264", "hevc", "slf2"]`：

```mermaid
flowchart LR
    WGC["Windows WGC / DXGI\n60Hz 零拷贝纹理"] --> ENC["硬件编码器\nNVENC / QSV / AMF\nH.264 Low-Latency 零B帧"]
    ENC --> MUX["SLF3 二进制封装\nMagic+Flags+PTS+Codec+NALU"]
    MUX -->|"WSS :47831 (LAN / HK ECS)"| DEMUX["iOS SLF3 解包队列"]
    DEMUX --> VT["VideoToolbox\nVTDecompressionSession 硬解"]
    VT --> LAYER["AVSampleBufferDisplayLayer\n60fps 零拷贝 GPU 直出"]
    STILL["静止 >700ms 触发\nHQ Still 无损/高质单帧"] -.->|"叠加文字锐化层"| LAYER
```

#### 关键工程规格

1. **SLF3 二进制帧头（32 字节固定头 + sid + payload）**：
   - `Magic` (4B): `"SLF3"`
   - `Codec` (1B): `1 = H.264 Annex-B`, `2 = HEVC Annex-B`, `3 = HQ Still JPEG/WebP`
   - `Flags` (1B): `bit0 = Keyframe (IDR)`, `bit1 = SPS/PPS Config`, `bit2 = HQ Still Overlay`, `bit3 = Window Narrow Crop`
   - `Ver` (2B) + `Seq` (4B) + `FullW` (2B) + `FullH` (2B) + `CaptureTsMs` (8B, 用于端到端延迟测量) + `Reserved` (7B) + `SidLen` (1B)
2. **Windows 编码参数与降级优先级（严格低延迟配置）**：
   - 编码器探测优先级：`h264_nvenc` → `h264_qsv` → `h264_amf` → **回退 SLF2**（无可用硬件编码器时优先回退 SLF2，避免默认启用高 CPU 软编 `libx264` 拖垮宿主机；仅在显式配置项开启时允许 `libx264 ultrafast + zerolatency`）；
   - 关键参数：`bf = 0`（严禁 B 帧）、`rc = cbr/vbr_hq`、GOP 无限长（仅在首帧、切槽 `select_window`、分辨率变化、或客户端发送 `request_idr` 时立刻插入 IDR 关键帧）；
   - **文字锐度保障（SL 特色）**：H.264 4:2:0 在彩色小字（如 IDE 红绿 diff、终端字体）边缘易发虚。沿用并升级 SL 的 **「动静混合双层」**——画面滚动/输出时走 60fps 硬编 H.264 流，停顿 `700ms` 后自动补发 1 帧 4:4:4 高清静止帧（`Flags.HQStill`）叠在最上层，一旦画面再动立即瞬切回视频层！兼顾丝滑与极致清晰。
   - **统一度量口径（审查 #15 修订）**：跨机 `CaptureTsMs` 不能单独计算端到端时延；统一分项统计本机单调时钟的抓取耗时、编码耗时、客户端 `RTT/2`、解码至上屏耗时，以及实际呈现帧率、静止态回落、丢帧率与峰值内存占用。
3. **iOS 端硬解渲染（`App/RemoteVideoLayer.swift`，新增独立文件）**：
   - 使用 `CMVideoFormatDescriptionCreateFromH264ParameterSets` 解析 SPS/PPS；
   - 通过 `AVSampleBufferDisplayLayer` 直接喂 `CMSampleBuffer`（附带 `kCMSampleAttachmentKey_DisplayImmediately = true`），由硬件直接解码显示，0 额外内存拷贝；
   - 切槽或后台恢复出现解码错误（`status == .failed`）时自动调用 `flush()` 并上行 `{"type":"request_idr"}`，200ms 内秒出新画面。

### Stage 3 · 双线路自适应码控、温控与全链路打点

1. **两套码率预设档（根据当前线路 LAN / HK ECS 自动切换，也允许手动指定）**：
   | 场景档位 | 目标帧率 | 分辨率上限 | 码率范围 | 静止高清补帧 | 目标端到端延迟 |
   | --- | --- | --- | --- | --- | --- |
   | **极速局域网（LAN）** | 60 fps | 原生窗口 / 1920px | 6 – 14 Mbps | 700ms 后触发 | `< 45 ms` |
   | **香港中转异网（HK ECS）** | 30–60 fps 自适应 | 窗口原宽 / 1440px | 1.8 – 5.5 Mbps | 700ms 后触发 | `< 110 ms` |
   | **弱网省流（5G 信号差）** | 15–24 fps | 1080px | 0.8 – 1.8 Mbps | 900ms 后触发 | `< 180 ms` |
2. **动态拥塞反馈**：iOS 端每 500ms 在 `frame_ack` 上报 `recv_fps`、`decode_ms`、`rtt_ms`、`queue_depth`；当发送队列积压 `> 2` 帧或 RTT 激增 `> 1.5x` 基线时，电脑端即时下调编码码率 25% 并跳丢非关键 P 帧（绝不累积延迟队列）。
3. **iPhone 温控与电量保护**：监听 `ProcessInfo.thermalStateDidChangeNotification`：
   - `.nominal` / `.fair`：允许 60 fps；
   - `.serious`：自动通知电脑端降限至 30 fps 并在顶栏小字提示 `温控30fps`；
   - `.critical`：降限 15 fps + 关闭静止高频补帧。
4. **全链路观测面板（顶栏长按展开）**：展示 `抓屏 T0→T1`、`编码 T1→T2`、`网络 RTT/2`、`解码 T3→T4`、总端到端估计值、当前编解码器（`SLF2` / `H.264 HW`）与实时码率（Mbps），让性能调优全凭数据说话。

---

## 三、对应派活工单

- `WO-10`（Stage 1 提速）：Windows 端 WGC/DXGI 抓屏 + TurboJPEG + 动态窗口流控；iOS 端后台解码队列 + `CALayer` 渲染替代 SwiftUI `Image` 重绘。
- `WO-11`（Stage 2 真 60fps）：实现 SLF3 协议协商、Windows 硬件 H.264 零 B 帧编码器、iOS `RemoteVideoLayer`（`AVSampleBufferDisplayLayer`）硬解 + 静止超清文字叠加层。
- `WO-12`（Stage 3 稳态与观测）：LAN / HK ECS 自适应码控、iOS 温控降帧策略、全链路 T0–T5 延迟诊断浮层。
