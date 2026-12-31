import Metal
import MetalKit
import QuartzCore
import SwiftUI
import UIKit
import simd

// MARK: - 1. Metal Uniform & Vertex Layouts (16-Byte Aligned Parity with App/SLArchive.metal)

private struct SLArchiveGlobalUniformsGPU {
    var viewportAndScale: SIMD4<Float>
    var opticalBounds: SIMD4<Float>
    var inspectTransform: SIMD4<Float>
    var inspectPivotAndBlur: SIMD4<Float>
    var focalLightColor: SIMD4<Float>
    var focalDarkColor: SIMD4<Float>
    var focalCenterAndRad: SIMD4<Float>
}

private struct SLArchiveSliceUniformsGPU {
    var centerAndScale: SIMD4<Float>
    var sizeAndAngles: SIMD4<Float>
    var shapeParams: SIMD4<Float>
    var opticalParams: SIMD4<Float>
    var sigmaAAndSign: SIMD4<Float>
    var themeLight: SIMD4<Float>
    var themeDark: SIMD4<Float>
    var originAndViewport: SIMD4<Float>
}

private struct SLArchivePageUniformsGPU {
    var centerAndScale: SIMD4<Float>
    var sizeAndAngles: SIMD4<Float>
    var pageTransform: SIMD4<Float>
    var pageBendAndDepth: SIMD4<Float>
    var lightColor: SIMD4<Float>
    var darkColor: SIMD4<Float>
    var originAndViewport: SIMD4<Float>
}

private struct SLArchiveBlurUniformsGPU {
    var texelAndDir: SIMD4<Float>
    var params: SIMD4<Float>
}

private struct SLArchiveLabelUniformsGPU {
    var rectPt: SIMD4<Float>
    var style: SIMD4<Float>
    var viewportAndFlags: SIMD4<Float>
    var accentLinear: SIMD4<Float>
}

private struct SLArchiveMeshVertexGPU {
    var uvAndSide: SIMD4<Float>
    var wallMeta: SIMD4<Float>
}

// MARK: - 2. Shared Metal Device, Compiled Pipelines & Static Curved Meshes (Main SL Target Only)

@MainActor
final class SLArchiveMetalContext {
    static let shared = SLArchiveMetalContext()

    let device: MTLDevice?
    let commandQueue: MTLCommandQueue?
    let backdropPipeline: MTLRenderPipelineState?
    let copyPipeline: MTLRenderPipelineState?
    let blurPipeline: MTLRenderPipelineState?
    let pagePipeline: MTLRenderPipelineState?
    let glassPipeline: MTLRenderPipelineState?
    let labelPipeline: MTLRenderPipelineState?
    let presentPipeline: MTLRenderPipelineState?

    // Reference B: Real-card-sampled frosted note pocket pipelines (shared device/queue, zero extra devices)
    let pocketBackWallPipeline: MTLRenderPipelineState?
    let pocketCardPipeline: MTLRenderPipelineState?
    let pocketCompositePipeline: MTLRenderPipelineState?

    let frontMeshVerts: MTLBuffer?
    let frontMeshIndices: MTLBuffer?
    let frontMeshIndexCount: Int

    let backMeshVerts: MTLBuffer?
    let backMeshIndices: MTLBuffer?
    let backMeshIndexCount: Int

    let sideWallVerts: MTLBuffer?
    let sideWallIndices: MTLBuffer?
    let sideWallIndexCount: Int

    let pageMeshVerts: MTLBuffer?
    let pageMeshIndices: MTLBuffer?
    let pageMeshIndexCount: Int

    let fallback1x1Texture: MTLTexture?

    var isAvailable: Bool {
        device != nil &&
            commandQueue != nil &&
            backdropPipeline != nil &&
            copyPipeline != nil &&
            blurPipeline != nil &&
            pagePipeline != nil &&
            glassPipeline != nil &&
            labelPipeline != nil &&
            presentPipeline != nil &&
            frontMeshVerts != nil &&
            backMeshVerts != nil &&
            sideWallVerts != nil &&
            pageMeshVerts != nil &&
            fallback1x1Texture != nil
    }

    var isPocketAvailable: Bool {
        isAvailable &&
            pocketBackWallPipeline != nil &&
            pocketCardPipeline != nil &&
            pocketCompositePipeline != nil
    }

    func warmUpIfNeeded() {
        _ = isAvailable
    }

    private init() {
        guard let dev = MTLCreateSystemDefaultDevice(),
              let queue = dev.makeCommandQueue(),
              let library = dev.makeDefaultLibrary() else {
            self.device = nil
            self.commandQueue = nil
            self.backdropPipeline = nil
            self.copyPipeline = nil
            self.blurPipeline = nil
            self.pagePipeline = nil
            self.glassPipeline = nil
            self.labelPipeline = nil
            self.presentPipeline = nil
            self.pocketBackWallPipeline = nil
            self.pocketCardPipeline = nil
            self.pocketCompositePipeline = nil
            self.frontMeshVerts = nil
            self.frontMeshIndices = nil
            self.frontMeshIndexCount = 0
            self.backMeshVerts = nil
            self.backMeshIndices = nil
            self.backMeshIndexCount = 0
            self.sideWallVerts = nil
            self.sideWallIndices = nil
            self.sideWallIndexCount = 0
            self.pageMeshVerts = nil
            self.pageMeshIndices = nil
            self.pageMeshIndexCount = 0
            self.fallback1x1Texture = nil
            return
        }

        self.device = dev
        self.commandQueue = queue

        func makePipeline(
            vertex: String,
            fragment: String,
            pixelFormat: MTLPixelFormat,
            blending: Bool
        ) -> MTLRenderPipelineState? {
            guard let vfn = library.makeFunction(name: vertex),
                  let ffn = library.makeFunction(name: fragment) else {
                return nil
            }
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vfn
            desc.fragmentFunction = ffn
            desc.colorAttachments[0].pixelFormat = pixelFormat
            if blending {
                desc.colorAttachments[0].isBlendingEnabled = true
                desc.colorAttachments[0].rgbBlendOperation = .add
                desc.colorAttachments[0].alphaBlendOperation = .add
                desc.colorAttachments[0].sourceRGBBlendFactor = .one
                desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
                desc.colorAttachments[0].sourceAlphaBlendFactor = .one
                desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try? dev.makeRenderPipelineState(descriptor: desc)
        }

        self.backdropPipeline = makePipeline(vertex: "slArchive_fullscreenVertex", fragment: "slArchive_backdropFragment", pixelFormat: .rgba16Float, blending: false)
        self.copyPipeline = makePipeline(vertex: "slArchive_fullscreenVertex", fragment: "slArchive_copyFragment", pixelFormat: .rgba16Float, blending: false)
        self.blurPipeline = makePipeline(vertex: "slArchive_fullscreenVertex", fragment: "slArchive_blurFragment", pixelFormat: .rgba16Float, blending: false)
        self.pagePipeline = makePipeline(vertex: "slArchive_pageVertex", fragment: "slArchive_pageFragment", pixelFormat: .rgba16Float, blending: true)
        self.glassPipeline = makePipeline(vertex: "slArchive_glassVertex", fragment: "slArchive_glassFragment", pixelFormat: .rgba16Float, blending: true)
        self.labelPipeline = makePipeline(vertex: "slArchive_fullscreenVertex", fragment: "slArchive_labelFragment", pixelFormat: .rgba16Float, blending: true)
        self.presentPipeline = makePipeline(vertex: "slArchive_fullscreenVertex", fragment: "slArchive_presentFragment", pixelFormat: .bgra8Unorm_srgb, blending: false)
        self.pocketBackWallPipeline = makePipeline(vertex: "slArchive_fullscreenVertex", fragment: "slPocket_backWallFragment", pixelFormat: .rgba16Float, blending: false)
        self.pocketCardPipeline = makePipeline(vertex: "slPocket_cardVertex", fragment: "slPocket_cardFragment", pixelFormat: .rgba16Float, blending: true)
        self.pocketCompositePipeline = makePipeline(vertex: "slArchive_fullscreenVertex", fragment: "slPocket_compositeFragment", pixelFormat: .bgra8Unorm_srgb, blending: false)

        // 24x12 front & back curved glass meshes (Spec 5.3)
        let front = Self.buildGridMesh(device: dev, cols: 24, rows: 12, sideSign: 1.0)
        self.frontMeshVerts = front.verts
        self.frontMeshIndices = front.indices
        self.frontMeshIndexCount = front.indexCount

        let back = Self.buildGridMesh(device: dev, cols: 24, rows: 12, sideSign: -1.0)
        self.backMeshVerts = back.verts
        self.backMeshIndices = back.indices
        self.backMeshIndexCount = back.indexCount

        // Rounded perimeter thick glass side wall (72 segments)
        let wall = Self.buildSideWallMesh(device: dev, segments: 72)
        self.sideWallVerts = wall.verts
        self.sideWallIndices = wall.indices
        self.sideWallIndexCount = wall.indexCount

        // 12x12 curved inner page mesh
        let page = Self.buildGridMesh(device: dev, cols: 12, rows: 12, sideSign: 1.0)
        self.pageMeshVerts = page.verts
        self.pageMeshIndices = page.indices
        self.pageMeshIndexCount = page.indexCount

        // 1x1 transparent fallback texture so samplers always bind valid resources
        let texDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: 1, height: 1, mipmapped: false)
        texDesc.usage = [.shaderRead]
        let emptyTex = dev.makeTexture(descriptor: texDesc)
        var zeroPixel: UInt32 = 0
        emptyTex?.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &zeroPixel, bytesPerRow: 4)
        self.fallback1x1Texture = emptyTex
    }

    private static func buildGridMesh(
        device: MTLDevice,
        cols: Int,
        rows: Int,
        sideSign: Float
    ) -> (verts: MTLBuffer?, indices: MTLBuffer?, indexCount: Int) {
        var verts: [SLArchiveMeshVertexGPU] = []
        verts.reserveCapacity((cols + 1) * (rows + 1))
        for r in 0...rows {
            let v = -1.0 + 2.0 * Float(r) / Float(rows)
            for c in 0...cols {
                let u = -1.0 + 2.0 * Float(c) / Float(cols)
                verts.append(
                    SLArchiveMeshVertexGPU(
                        uvAndSide: SIMD4<Float>(u, v, sideSign, 0),
                        wallMeta: SIMD4<Float>(sideSign, 0, 0, 0)
                    )
                )
            }
        }
        var indices: [UInt16] = []
        indices.reserveCapacity(cols * rows * 6)
        let stride = cols + 1
        for r in 0..<rows {
            for c in 0..<cols {
                let i0 = UInt16(r * stride + c)
                let i1 = UInt16(r * stride + c + 1)
                let i2 = UInt16((r + 1) * stride + c)
                let i3 = UInt16((r + 1) * stride + c + 1)
                indices.append(contentsOf: [i0, i1, i2, i1, i3, i2])
            }
        }
        let vBuf = device.makeBuffer(bytes: verts, length: MemoryLayout<SLArchiveMeshVertexGPU>.stride * verts.count, options: .storageModeShared)
        let iBuf = device.makeBuffer(bytes: indices, length: MemoryLayout<UInt16>.stride * indices.count, options: .storageModeShared)
        return (vBuf, iBuf, indices.count)
    }

    private static func buildSideWallMesh(
        device: MTLDevice,
        segments: Int
    ) -> (verts: MTLBuffer?, indices: MTLBuffer?, indexCount: Int) {
        var verts: [SLArchiveMeshVertexGPU] = []
        verts.reserveCapacity((segments + 1) * 2)
        for i in 0...segments {
            let t = Float(i) / Float(segments)
            verts.append(SLArchiveMeshVertexGPU(uvAndSide: SIMD4<Float>(0, 0, 0, t), wallMeta: SIMD4<Float>(1.0, 0, 0, 0)))
            verts.append(SLArchiveMeshVertexGPU(uvAndSide: SIMD4<Float>(0, 0, 0, t), wallMeta: SIMD4<Float>(-1.0, 0, 0, 0)))
        }
        var indices: [UInt16] = []
        indices.reserveCapacity(segments * 6)
        for i in 0..<segments {
            let f0 = UInt16(i * 2)
            let b0 = UInt16(i * 2 + 1)
            let f1 = UInt16((i + 1) * 2)
            let b1 = UInt16((i + 1) * 2 + 1)
            indices.append(contentsOf: [f0, b0, f1, b0, b1, f1])
        }
        let vBuf = device.makeBuffer(bytes: verts, length: MemoryLayout<SLArchiveMeshVertexGPU>.stride * verts.count, options: .storageModeShared)
        let iBuf = device.makeBuffer(bytes: indices, length: MemoryLayout<UInt16>.stride * indices.count, options: .storageModeShared)
        return (vBuf, iBuf, indices.count)
    }
}

// MARK: - 3. Pre-Rendered Crisp Glyph Texture Cache (Zero Per-Frame Rasterization)

@MainActor
private final class SLArchiveGlyphTextureCache {
    private var lastLabelKey: String = ""
    private var cachedLabelTexture: MTLTexture?

    private var lastButtonKey: String = ""
    private var cachedButtonTexture: MTLTexture?

    func labelTexture(
        device: MTLDevice,
        item: SLGlassArchiveItem,
        isInspecting: Bool,
        sizePt: CGSize,
        scale: CGFloat
    ) -> MTLTexture? {
        let key = "\(item.index)|\(item.title)|\(item.code)|\(item.heroNumber)|\(item.heroUnit)|\(isInspecting)|\(Int(sizePt.width))x\(Int(sizePt.height))@\(Int(scale))"
        if key == lastLabelKey, let cachedLabelTexture {
            return cachedLabelTexture
        }

        let accent = SLArchiveOpticalPalette.lightSRGB(item.kind)
        let accentUI = UIColor(red: accent.0, green: accent.1, blue: accent.2, alpha: 1.0)
        let inkUI = UIColor(red: 16.0 / 255.0, green: 19.0 / 255.0, blue: 23.0 / 255.0, alpha: 1.0)
        let secondaryUI = UIColor(red: 36.0 / 255.0, green: 42.0 / 255.0, blue: 52.0 / 255.0, alpha: 0.86)

        let format = UIGraphicsImageRendererFormat()
        format.scale = max(1.0, scale)
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: sizePt, format: format)
        let uiImage = renderer.image { ctx in
            let padX: CGFloat = isInspecting ? 14 : 11
            let padY: CGFloat = isInspecting ? 11 : 9
            let dotSize: CGFloat = isInspecting ? 7.0 : 6.0

            // Module dot
            ctx.cgContext.setFillColor(accentUI.cgColor)
            ctx.cgContext.fillEllipse(in: CGRect(x: padX, y: padY + (isInspecting ? 6 : 5), width: dotSize, height: dotSize))

            // Module title (Spec 5.5: 14pt browse / 16pt inspect)
            let titleFont = UIFont.systemFont(ofSize: isInspecting ? 16 : 14, weight: .semibold)
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: titleFont,
                .foregroundColor: inkUI
            ]
            let titleRect = CGRect(x: padX + dotSize + 5, y: padY, width: sizePt.width - padX * 2 - dotSize - 32, height: 22)
            (item.title as NSString).draw(in: titleRect, withAttributes: titleAttrs)

            // Module code (top-right)
            let codeFont = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .bold)
            let codeAttrs: [NSAttributedString.Key: Any] = [
                .font: codeFont,
                .foregroundColor: secondaryUI
            ]
            let codeSize = (item.code as NSString).size(withAttributes: codeAttrs)
            (item.code as NSString).draw(
                at: CGPoint(x: sizePt.width - padX - codeSize.width, y: padY + 2),
                withAttributes: codeAttrs
            )

            // Hero number (Spec 5.5: monospaced 29pt browse / 35pt inspect) + short unit (12pt)
            let numFontSize: CGFloat = {
                let base: CGFloat = isInspecting ? 35 : 29
                return item.heroNumber.count >= 5 ? (base - 6) : base
            }()
            let numFont = UIFont.monospacedDigitSystemFont(ofSize: numFontSize, weight: .medium)
            let unitFont = UIFont.systemFont(ofSize: isInspecting ? 13 : 12, weight: .medium)
            let numStr = NSAttributedString(string: item.heroNumber, attributes: [.font: numFont, .foregroundColor: inkUI])
            let unitStr = NSAttributedString(string: item.heroUnit.isEmpty ? "" : " \(item.heroUnit)", attributes: [.font: unitFont, .foregroundColor: secondaryUI])
            let numSize = numStr.size()
            let baselineY = sizePt.height - padY - numSize.height + 2
            numStr.draw(at: CGPoint(x: padX, y: baselineY))
            if !item.heroUnit.isEmpty {
                let unitSize = unitStr.size()
                let unitX = min(sizePt.width - padX - unitSize.width, padX + numSize.width)
                let unitY = baselineY + (numFont.ascender - unitFont.ascender)
                unitStr.draw(at: CGPoint(x: max(padX + numSize.width, unitX), y: unitY))
            }
        }

        let texture = Self.uploadBGRAImage(uiImage, device: device)
        lastLabelKey = key
        cachedLabelTexture = texture
        return texture
    }

    func buttonGlyphTexture(
        device: MTLDevice,
        title: String,
        icon: String,
        sizePt: CGSize,
        scale: CGFloat
    ) -> MTLTexture? {
        let key = "\(title)|\(icon)|\(Int(sizePt.width))x\(Int(sizePt.height))@\(Int(scale))"
        if key == lastButtonKey, let cachedButtonTexture {
            return cachedButtonTexture
        }

        let inkUI = UIColor(red: 248.0 / 255.0, green: 248.0 / 255.0, blue: 246.0 / 255.0, alpha: 1.0)
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(1.0, scale)
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: sizePt, format: format)
        let uiImage = renderer.image { _ in
            let titleFont = UIFont.systemFont(ofSize: 17, weight: .semibold)
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: titleFont,
                .foregroundColor: inkUI
            ]
            let titleSize = (title as NSString).size(withAttributes: titleAttrs)
            let symConfig = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
            let symbol = UIImage(systemName: icon, withConfiguration: symConfig)?.withTintColor(inkUI, renderingMode: .alwaysOriginal)
            let iconW = symbol?.size.width ?? 0
            let iconH = symbol?.size.height ?? 0
            let spacing: CGFloat = symbol != nil ? 9 : 0
            let totalW = iconW + spacing + titleSize.width
            let startX = (sizePt.width - totalW) * 0.5
            if let symbol {
                symbol.draw(in: CGRect(x: startX, y: (sizePt.height - iconH) * 0.5, width: iconW, height: iconH))
            }
            (title as NSString).draw(
                at: CGPoint(x: startX + iconW + spacing, y: (sizePt.height - titleSize.height) * 0.5),
                withAttributes: titleAttrs
            )
        }

        let texture = Self.uploadBGRAImage(uiImage, device: device)
        lastButtonKey = key
        cachedButtonTexture = texture
        return texture
    }

    func clear() {
        lastLabelKey = ""
        cachedLabelTexture = nil
        lastButtonKey = ""
        cachedButtonTexture = nil
    }

    private static func uploadBGRAImage(_ image: UIImage, device: MTLDevice) -> MTLTexture? {
        guard let cgImage = image.cgImage else { return nil }
        let width = max(1, cgImage.width)
        let height = max(1, cgImage.height)
        let bytesPerRow = width * 4
        var raw = Data(count: bytesPerRow * height)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let drawn: Bool = raw.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm_srgb,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        raw.withUnsafeBytes { ptr in
            if let base = ptr.baseAddress {
                tex.replace(
                    region: MTLRegionMake2D(0, 0, width, height),
                    mipmapLevel: 0,
                    withBytes: base,
                    bytesPerRow: bytesPerRow
                )
            }
        }
        return tex
    }
}

// MARK: - 4. Working Optical Texture Pool (Resize-Only Allocation, Zero Per-Frame Alloc)

@MainActor
private final class SLArchiveWorkingTextures {
    private(set) var widthPx: Int = 0
    private(set) var heightPx: Int = 0

    var colorA: MTLTexture?
    var colorB: MTLTexture?
    var blurTemp: MTLTexture?
    var blurOut: MTLTexture?
    var spillA: MTLTexture?
    var spillB: MTLTexture?

    func ensureAllocated(device: MTLDevice, widthPx: Int, heightPx: Int) -> Bool {
        let w = max(16, widthPx)
        let h = max(16, heightPx)
        if w == self.widthPx && h == self.heightPx && colorA != nil && colorB != nil && blurTemp != nil && blurOut != nil && spillA != nil && spillB != nil {
            return true
        }

        func makeTex(_ tw: Int, _ th: Int) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: tw, height: th, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            return device.makeTexture(descriptor: d)
        }

        let sw = max(16, w / 4)
        let sh = max(16, h / 4)
        guard let a = makeTex(w, h),
              let b = makeTex(w, h),
              let bt = makeTex(w, h),
              let bo = makeTex(w, h),
              let sa = makeTex(sw, sh),
              let sb = makeTex(sw, sh) else {
            return false
        }
        self.widthPx = w
        self.heightPx = h
        self.colorA = a
        self.colorB = b
        self.blurTemp = bt
        self.blurOut = bo
        self.spillA = sa
        self.spillB = sb
        return true
    }

    func release() {
        widthPx = 0
        heightPx = 0
        colorA = nil
        colorB = nil
        blurTemp = nil
        blurOut = nil
        spillA = nil
        spillB = nil
    }
}

// MARK: - 5. Unified Render Payload & Core Multi-Pass Metal Renderer (Shared by R3 Morph & R4 Stage)

struct SLArchiveRenderFrame {
    let items: [SLGlassArchiveItem]
    let continuousQ: Double
    let committedIndex: Int
    let inspectProgress: Double
    let pageProgress: SIMD3<Double>
    let browsePageSettle: Double
    let textOpacity: Double
    let showFloatingLabel: Bool
    let isInspecting: Bool
    let lowPower: Bool
    let stageRectInViewport: CGRect
    let totalViewportSize: CGSize
    let scale: CGFloat
    let morph: SLStudyLaunchMorphState?
    let morphButtonTitle: String
    let morphButtonIcon: String
    let useAtomicTransaction: Bool
    let onFramePresented: (() -> Void)?
}

@MainActor
private final class SLArchiveCoreDrawer {
    private let working = SLArchiveWorkingTextures()
    private let glyphCache = SLArchiveGlyphTextureCache()
    private let inFlightSemaphore = DispatchSemaphore(value: 3)

    func releaseResources() {
        working.release()
        glyphCache.clear()
    }

    func draw(in mtkView: MTKView, frame: SLArchiveRenderFrame) {
        let ctx = SLArchiveMetalContext.shared
        guard ctx.isAvailable,
              let device = ctx.device,
              let queue = ctx.commandQueue,
              let backdropPipe = ctx.backdropPipeline,
              let copyPipe = ctx.copyPipeline,
              let blurPipe = ctx.blurPipeline,
              let pagePipe = ctx.pagePipeline,
              let glassPipe = ctx.glassPipeline,
              let labelPipe = ctx.labelPipeline,
              let presentPipe = ctx.presentPipeline,
              let frontVerts = ctx.frontMeshVerts,
              let frontIdx = ctx.frontMeshIndices,
              let backVerts = ctx.backMeshVerts,
              let backIdx = ctx.backMeshIndices,
              let wallVerts = ctx.sideWallVerts,
              let wallIdx = ctx.sideWallIndices,
              let pageVerts = ctx.pageMeshVerts,
              let pageIdx = ctx.pageMeshIndices,
              let fallbackTex = ctx.fallback1x1Texture else {
            return
        }

        let drawableW = Int(mtkView.drawableSize.width)
        let drawableH = Int(mtkView.drawableSize.height)
        guard drawableW >= 16, drawableH >= 16, !frame.items.isEmpty else { return }

        // Non-blocking 3-in-flight guard (Spec 8.2: never block main thread waiting on GPU)
        if !frame.useAtomicTransaction {
            guard inFlightSemaphore.wait(timeout: .now()) == .success else { return }
        } else {
            _ = inFlightSemaphore.wait(timeout: .now() + .milliseconds(25))
        }

        guard working.ensureAllocated(device: device, widthPx: drawableW, heightPx: drawableH),
              let colorA = working.colorA,
              let colorB = working.colorB,
              let blurTemp = working.blurTemp,
              let blurOut = working.blurOut,
              let spillA = working.spillA,
              let spillB = working.spillB,
              let drawable = mtkView.currentDrawable,
              let commandBuffer = queue.makeCommandBuffer() else {
            inFlightSemaphore.signal()
            return
        }

        let sem = inFlightSemaphore
        commandBuffer.addCompletedHandler { _ in
            sem.signal()
        }

        let stageW = max(120.0, frame.stageRectInViewport.width)
        let stageH = max(120.0, frame.stageRectInViewport.height)
        let totalW = max(120.0, frame.totalViewportSize.width)
        let totalH = max(120.0, frame.totalViewportSize.height)
        let stageOrigin = frame.stageRectInViewport.origin
        let scale = max(1.0, frame.scale)

        let clampedFocusIdx = min(max(0, frame.committedIndex), frame.items.count - 1)
        let poses = (0..<frame.items.count).map { idx in
            SLGlassArchiveProjection.pose(
                index: idx,
                q: frame.continuousQ,
                stageWidth: stageW,
                stageHeight: stageH,
                inspectProgress: frame.inspectProgress
            )
        }
        let inspectFit = SLGlassArchiveProjection.inspectFit(
            focalIndex: clampedFocusIdx,
            q: frame.continuousQ,
            stageWidth: stageW,
            stageHeight: stageH,
            inspectProgress: frame.inspectProgress,
            pageProgress: frame.pageProgress
        )

        // Blend focal light color continuously across adjacent slices when q is between integers (Spec 5.3)
        let clampedQ = min(Double(frame.items.count - 1), max(0.0, frame.continuousQ))
        let lowIdx = min(max(0, Int(floor(clampedQ))), frame.items.count - 1)
        let highIdx = min(max(0, lowIdx + 1), frame.items.count - 1)
        let frac = Float(clampedQ - Double(lowIdx))
        let focalLightLin = simd_mix(
            SLArchiveOpticalPalette.linearLightRGB(frame.items[lowIdx].kind),
            SLArchiveOpticalPalette.linearLightRGB(frame.items[highIdx].kind),
            SIMD3<Float>(repeating: frac)
        )
        let focalDarkLin = simd_mix(
            SLArchiveOpticalPalette.linearDarkRGB(frame.items[lowIdx].kind),
            SLArchiveOpticalPalette.linearDarkRGB(frame.items[highIdx].kind),
            SIMD3<Float>(repeating: frac)
        )

        let focalPose = poses[clampedFocusIdx]
        let morph = frame.morph
        let backdropAlpha: Float = morph.map { Float($0.backdropAlpha) } ?? 1.0
        let focalScreenPt: SIMD2<Float> = {
            if let morph {
                return SIMD2<Float>(Float(morph.center.x), Float(morph.center.y))
            }
            return SIMD2<Float>(Float(stageOrigin.x + focalPose.centerX), Float(stageOrigin.y + focalPose.centerY))
        }()

        // Clamp valid optical UV bounds inside stage rect so refraction never samples outside active optical field
        let minValidUV = SIMD2<Float>(
            Float(max(0.002, stageOrigin.x / totalW)),
            Float(max(0.002, stageOrigin.y / totalH))
        )
        let maxValidUV = SIMD2<Float>(
            Float(min(0.998, (stageOrigin.x + stageW) / totalW)),
            Float(min(0.998, (stageOrigin.y + stageH) / totalH))
        )

        var globalUniforms = SLArchiveGlobalUniformsGPU(
            viewportAndScale: SIMD4<Float>(Float(totalW), Float(totalH), Float(scale), Float(CACurrentMediaTime().truncatingRemainder(dividingBy: 3600.0))),
            opticalBounds: SIMD4<Float>(minValidUV.x, minValidUV.y, maxValidUV.x, maxValidUV.y),
            inspectTransform: SIMD4<Float>(Float(inspectFit.zoomScale), Float(inspectFit.shift.width), Float(inspectFit.shift.height), backdropAlpha),
            inspectPivotAndBlur: SIMD4<Float>(Float(inspectFit.pivot.x), Float(inspectFit.pivot.y), morph.map { Float($0.curvatureWeight) } ?? 1.0, frame.lowPower ? 1.0 : 0.0),
            focalLightColor: SIMD4<Float>(focalLightLin.x, focalLightLin.y, focalLightLin.z, 1.0),
            focalDarkColor: SIMD4<Float>(focalDarkLin.x, focalDarkLin.y, focalDarkLin.z, 1.0),
            focalCenterAndRad: SIMD4<Float>(focalScreenPt.x, focalScreenPt.y, Float(stageW * 0.28), Float(stageH * 0.11))
        )

        // MARK: Pass 1 — Dark Optical Stage Backdrop -> colorA
        encodeFullscreenPass(
            commandBuffer: commandBuffer,
            target: colorA,
            pipeline: backdropPipe,
            clear: true,
            fragmentUniforms: &globalUniforms,
            uniformSize: MemoryLayout<SLArchiveGlobalUniformsGPU>.stride
        )

        // MARK: Pass 2 — 1/4-Res Real Inner-Page Spill Radiation -> spillA (Gaussian 9pt + 26pt)
        let spillIndices: [Int] = (lowIdx == highIdx) ? [lowIdx] : [lowIdx, highIdx]
        let spillActive = (morph.map { $0.curvatureWeight > 0.08 } ?? true)
        if spillActive {
            let spillPass = MTLRenderPassDescriptor()
            spillPass.colorAttachments[0].texture = spillA
            spillPass.colorAttachments[0].loadAction = .clear
            spillPass.colorAttachments[0].storeAction = .store
            spillPass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: spillPass) {
                enc.setRenderPipelineState(pagePipe)
                enc.setVertexBuffer(pageVerts, offset: 0, index: 0)
                enc.setVertexBytes(&globalUniforms, length: MemoryLayout<SLArchiveGlobalUniformsGPU>.stride, index: 1)
                for sIdx in spillIndices {
                    let sPose = poses[sIdx]
                    let weight = Float(sPose.focusWeight) * (morph.map { Float($0.curvatureWeight) } ?? 1.0)
                    guard weight > 0.02 else { continue }
                    let specs = SLGlassArchiveProjection.innerPageSpecs(
                        scaleB: sPose.scaleB,
                        browseSettle: frame.browsePageSettle,
                        pageProgress: frame.pageProgress
                    )
                    for spec in specs {
                        var pu = makePageUniforms(
                            pose: sPose,
                            spec: spec,
                            module: frame.items[sIdx].kind,
                            alpha: weight,
                            stageOrigin: stageOrigin,
                            totalViewport: CGSize(width: totalW, height: totalH),
                            morph: (sIdx == clampedFocusIdx) ? morph : nil
                        )
                        enc.setVertexBytes(&pu, length: MemoryLayout<SLArchivePageUniformsGPU>.stride, index: 2)
                        enc.setFragmentBytes(&pu, length: MemoryLayout<SLArchivePageUniformsGPU>.stride, index: 0)
                        enc.drawIndexedPrimitives(type: .triangle, indexCount: ctx.pageMeshIndexCount, indexType: .uint16, indexBuffer: pageIdx, indexBufferOffset: 0)
                    }
                }
                enc.endEncoding()
            }

            // Separable Gaussian 9pt (always) + 26pt (normal power) on 1/4-res spill texture
            let spillScale = Float(spillA.width) / Float(max(1.0, totalW))
            encodeSeparableBlur(commandBuffer: commandBuffer, srcDst: spillA, scratch: spillB, blurPipeline: blurPipe, sigmaPt: 9.0, pxPerPt: spillScale, gain: 1.05)
            if !frame.lowPower {
                encodeSeparableBlur(commandBuffer: commandBuffer, srcDst: spillA, scratch: spillB, blurPipeline: blurPipe, sigmaPt: 26.0, pxPerPt: spillScale, gain: 0.92)
            }
        } else {
            let clearPass = MTLRenderPassDescriptor()
            clearPass.colorAttachments[0].texture = spillA
            clearPass.colorAttachments[0].loadAction = .clear
            clearPass.colorAttachments[0].storeAction = .store
            clearPass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            commandBuffer.makeRenderCommandEncoder(descriptor: clearPass)?.endEncoding()
        }

        // MARK: Pass 3 — Depth-Sorted Slices (Ping-Pong Optical Refraction, Zero Read/Write Hazard)
        var currentSrc = colorA
        var currentDst = colorB

        // Deterministic back-to-front sort: deeper centerZ first, tie-broken smoothly by distance & stable index (Spec 5.4)
        let sortedIndices = (0..<frame.items.count).sorted { a, b in
            let pa = poses[a], pb = poses[b]
            if abs(pa.centerZ - pb.centerZ) > 0.25 {
                return pa.centerZ < pb.centerZ
            }
            if abs(pa.absDistance - pb.absDistance) > 0.01 {
                return pa.absDistance > pb.absDistance
            }
            return a < b
        }

        for idx in sortedIndices {
            let pose = poses[idx]
            let isMorphFocal = (morph != nil && idx == clampedFocusIdx)
            let isNearOptical = pose.absDistance <= 1.65 || isMorphFocal

            var sliceAlpha: Float = 1.0
            if let morph, !isMorphFocal {
                sliceAlpha = Float(morph.neighborOpacity)
                if sliceAlpha <= 0.005 { continue }
            }

            let sliceUniformBase = makeSliceUniforms(
                pose: pose,
                item: frame.items[idx],
                isMorphFocal: isMorphFocal,
                focalPose: focalPose,
                morph: morph,
                sliceAlpha: sliceAlpha,
                stageOrigin: stageOrigin,
                totalViewport: CGSize(width: totalW, height: totalH)
            )

            // Step 3a: Draw slice's back glass plate + inner paper pages into currentSrc
            let backPass = MTLRenderPassDescriptor()
            backPass.colorAttachments[0].texture = currentSrc
            backPass.colorAttachments[0].loadAction = .load
            backPass.colorAttachments[0].storeAction = .store
            if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: backPass) {
                // Back glass plate (only when curvature > 0.05)
                if sliceUniformBase.shapeParams.z > 0.05 {
                    var backU = sliceUniformBase
                    backU.themeLight.w = 0.0 // passMode 0 = backPlate
                    enc.setRenderPipelineState(glassPipe)
                    enc.setVertexBuffer(backVerts, offset: 0, index: 0)
                    enc.setVertexBytes(&globalUniforms, length: MemoryLayout<SLArchiveGlobalUniformsGPU>.stride, index: 1)
                    enc.setVertexBytes(&backU, length: MemoryLayout<SLArchiveSliceUniformsGPU>.stride, index: 2)
                    enc.setFragmentBytes(&globalUniforms, length: MemoryLayout<SLArchiveGlobalUniformsGPU>.stride, index: 0)
                    enc.setFragmentBytes(&backU, length: MemoryLayout<SLArchiveSliceUniformsGPU>.stride, index: 1)
                    enc.setFragmentTexture(fallbackTex, index: 0)
                    enc.setFragmentTexture(fallbackTex, index: 1)
                    enc.setFragmentTexture(spillA, index: 2)
                    enc.drawIndexedPrimitives(type: .triangle, indexCount: ctx.backMeshIndexCount, indexType: .uint16, indexBuffer: backIdx, indexBufferOffset: 0)
                }

                // Inner pages: focal & immediate neighbors get full 3-tier curved pages; far slices get 1 thin sheet (Spec 5.2)
                let pageReveal: Float = isMorphFocal ? Float(morph?.curvatureWeight ?? 1.0) : sliceAlpha
                if pageReveal > 0.04 {
                    enc.setRenderPipelineState(pagePipe)
                    enc.setVertexBuffer(pageVerts, offset: 0, index: 0)
                    enc.setVertexBytes(&globalUniforms, length: MemoryLayout<SLArchiveGlobalUniformsGPU>.stride, index: 1)
                    let specs = SLGlassArchiveProjection.innerPageSpecs(
                        scaleB: pose.scaleB,
                        browseSettle: isNearOptical ? frame.browsePageSettle : 0.25,
                        pageProgress: (idx == clampedFocusIdx) ? frame.pageProgress : SIMD3<Double>(0, 0, 0)
                    )
                    // Draw back -> mid -> front
                    let tiersToDraw = isNearOptical ? specs : Array(specs.prefix(1))
                    for spec in tiersToDraw {
                        var pu = makePageUniforms(
                            pose: pose,
                            spec: spec,
                            module: frame.items[idx].kind,
                            alpha: pageReveal,
                            stageOrigin: stageOrigin,
                            totalViewport: CGSize(width: totalW, height: totalH),
                            morph: isMorphFocal ? morph : nil
                        )
                        enc.setVertexBytes(&pu, length: MemoryLayout<SLArchivePageUniformsGPU>.stride, index: 2)
                        enc.setFragmentBytes(&pu, length: MemoryLayout<SLArchivePageUniformsGPU>.stride, index: 0)
                        enc.drawIndexedPrimitives(type: .triangle, indexCount: ctx.pageMeshIndexCount, indexType: .uint16, indexBuffer: pageIdx, indexBufferOffset: 0)
                    }
                }
                enc.endEncoding()
            }

            // Step 3b: Prepare read-only behind + 1.3pt inner-fog texture for near/focal slices
            let fogTex: MTLTexture
            if isNearOptical && !frame.lowPower && sliceUniformBase.shapeParams.z > 0.08 {
                encodeCopyPass(commandBuffer: commandBuffer, src: currentSrc, dst: blurOut, copyPipeline: copyPipe)
                encodeSeparableBlur(commandBuffer: commandBuffer, srcDst: blurOut, scratch: blurTemp, blurPipeline: blurPipe, sigmaPt: 1.3, pxPerPt: Float(scale), gain: 1.0)
                fogTex = blurOut
            } else {
                fogTex = currentSrc
            }

            // Step 3c: Copy currentSrc -> currentDst, then render front curved glass + side wall into currentDst sampling currentSrc!
            encodeCopyPass(commandBuffer: commandBuffer, src: currentSrc, dst: currentDst, copyPipeline: copyPipe)

            let frontPass = MTLRenderPassDescriptor()
            frontPass.colorAttachments[0].texture = currentDst
            frontPass.colorAttachments[0].loadAction = .load
            frontPass.colorAttachments[0].storeAction = .store
            if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: frontPass) {
                enc.setRenderPipelineState(glassPipe)
                enc.setVertexBytes(&globalUniforms, length: MemoryLayout<SLArchiveGlobalUniformsGPU>.stride, index: 1)
                enc.setFragmentBytes(&globalUniforms, length: MemoryLayout<SLArchiveGlobalUniformsGPU>.stride, index: 0)
                enc.setFragmentTexture(currentSrc, index: 0)
                enc.setFragmentTexture(fogTex, index: 1)
                enc.setFragmentTexture(spillA, index: 2)

                // Rounded thick glass side wall
                if sliceUniformBase.shapeParams.z > 0.05 {
                    var wallU = sliceUniformBase
                    wallU.themeLight.w = 2.0 // sideWall
                    enc.setVertexBuffer(wallVerts, offset: 0, index: 0)
                    enc.setVertexBytes(&wallU, length: MemoryLayout<SLArchiveSliceUniformsGPU>.stride, index: 2)
                    enc.setFragmentBytes(&wallU, length: MemoryLayout<SLArchiveSliceUniformsGPU>.stride, index: 1)
                    enc.drawIndexedPrimitives(type: .triangle, indexCount: ctx.sideWallIndexCount, indexType: .uint16, indexBuffer: wallIdx, indexBufferOffset: 0)
                }

                // Front curved glass plate (refracts real currentSrc + fogTex + spillA)
                var frontU = sliceUniformBase
                frontU.themeLight.w = 1.0 // frontGlass
                enc.setVertexBuffer(frontVerts, offset: 0, index: 0)
                enc.setVertexBytes(&frontU, length: MemoryLayout<SLArchiveSliceUniformsGPU>.stride, index: 2)
                enc.setFragmentBytes(&frontU, length: MemoryLayout<SLArchiveSliceUniformsGPU>.stride, index: 1)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: ctx.frontMeshIndexCount, indexType: .uint16, indexBuffer: frontIdx, indexBufferOffset: 0)

                enc.endEncoding()
            }

            // Swap ping-pong buffers (currentSrc now holds completed scene with this slice)
            swap(&currentSrc, &currentDst)
        }

        // MARK: Pass 4 — Front-Parallel Floating Glass Label OR Rising Button Glyph Inside Same Drawable
        if let morph, morph.buttonGlyphOpacity > 0.01 {
            let btnSize = CGSize(width: max(60, morph.width), height: max(36, morph.height))
            if let btnTex = glyphCache.buttonGlyphTexture(
                device: device,
                title: frame.morphButtonTitle,
                icon: frame.morphButtonIcon,
                sizePt: btnSize,
                scale: scale
            ) {
                var btnU = SLArchiveLabelUniformsGPU(
                    rectPt: SIMD4<Float>(Float(morph.center.x), Float(morph.center.y), Float(btnSize.width * 0.5), Float(btnSize.height * 0.5)),
                    style: SIMD4<Float>(Float(morph.cornerRadius), Float(morph.buttonGlyphOpacity), 1.0, 0.0),
                    viewportAndFlags: SIMD4<Float>(Float(totalW), Float(totalH), Float(scale), 1.0),
                    accentLinear: SIMD4<Float>(focalLightLin.x, focalLightLin.y, focalLightLin.z, 0.0)
                )
                encodeLabelPass(commandBuffer: commandBuffer, target: currentSrc, behind: fallbackTex, blurred: fallbackTex, glyph: btnTex, uniforms: &btnU, pipeline: labelPipe)
            }
        }

        let labelCardOpacity: Float = morph.map { Float($0.labelOpacity) } ?? 1.0
        if frame.showFloatingLabel && labelCardOpacity > 0.01 {
            let labelRectInStage = SLGlassArchiveProjection.floatingLabelRect(
                focalIndex: clampedFocusIdx,
                q: frame.continuousQ,
                stageWidth: stageW,
                stageHeight: stageH,
                inspectProgress: frame.inspectProgress,
                inspectFit: inspectFit
            )
            let labelRectFull = labelRectInStage.offsetBy(dx: stageOrigin.x, dy: stageOrigin.y)

            // Blur array behind floating label at sigma = 3.5pt (Spec 5.5) into blurOut (never read/write same texture!)
            encodeCopyPass(commandBuffer: commandBuffer, src: currentSrc, dst: blurOut, copyPipeline: copyPipe)
            encodeSeparableBlur(commandBuffer: commandBuffer, srcDst: blurOut, scratch: blurTemp, blurPipeline: blurPipe, sigmaPt: frame.lowPower ? 2.2 : 3.5, pxPerPt: Float(scale), gain: 1.0)
            encodeCopyPass(commandBuffer: commandBuffer, src: currentSrc, dst: currentDst, copyPipeline: copyPipe)

            let committedItem = frame.items[clampedFocusIdx]
            let glyphTex = glyphCache.labelTexture(
                device: device,
                item: committedItem,
                isInspecting: frame.isInspecting,
                sizePt: labelRectFull.size,
                scale: scale
            ) ?? fallbackTex

            let cornerR: Float = frame.isInspecting ? 18.0 : 15.0
            var labelU = SLArchiveLabelUniformsGPU(
                rectPt: SIMD4<Float>(Float(labelRectFull.midX), Float(labelRectFull.midY), Float(labelRectFull.width * 0.5), Float(labelRectFull.height * 0.5)),
                style: SIMD4<Float>(cornerR, labelCardOpacity, Float(frame.textOpacity), 0.12),
                viewportAndFlags: SIMD4<Float>(Float(totalW), Float(totalH), Float(scale), 0.0),
                accentLinear: SIMD4<Float>(focalLightLin.x, focalLightLin.y, focalLightLin.z, 0.65)
            )
            encodeLabelPass(commandBuffer: commandBuffer, target: currentDst, behind: currentSrc, blurred: blurOut, glyph: glyphTex, uniforms: &labelU, pipeline: labelPipe)
            swap(&currentSrc, &currentDst)
        }

        // MARK: Pass 5 — Linear RGBA16F -> sRGB Drawable Present (Single Conversion + Shoulder Compression)
        let presentPass = MTLRenderPassDescriptor()
        presentPass.colorAttachments[0].texture = drawable.texture
        presentPass.colorAttachments[0].loadAction = .clear
        presentPass.colorAttachments[0].storeAction = .store
        presentPass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: presentPass) {
            enc.setRenderPipelineState(presentPipe)
            enc.setFragmentTexture(currentSrc, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }

        let onPresented = frame.onFramePresented
        if frame.useAtomicTransaction, let metalLayer = mtkView.layer as? CAMetalLayer {
            metalLayer.presentsWithTransaction = true
            commandBuffer.commit()
            commandBuffer.waitUntilScheduled()
            drawable.present()
            onPresented?()
        } else {
            if let metalLayer = mtkView.layer as? CAMetalLayer {
                metalLayer.presentsWithTransaction = false
            }
            if let onPresented {
                drawable.addPresentedHandler { _ in
                    DispatchQueue.main.async {
                        onPresented()
                    }
                }
            }
            commandBuffer.present(drawable)
            commandBuffer.commit()
        }
    }

    private func makeSliceUniforms(
        pose: SLGlassArchiveProjection.SlicePose,
        item: SLGlassArchiveItem,
        isMorphFocal: Bool,
        focalPose: SLGlassArchiveProjection.SlicePose,
        morph: SLStudyLaunchMorphState?,
        sliceAlpha: Float,
        stageOrigin: CGPoint,
        totalViewport: CGSize
    ) -> SLArchiveSliceUniformsGPU {
        let lightLin = SLArchiveOpticalPalette.linearLightRGB(item.kind)
        let darkLin = SLArchiveOpticalPalette.linearDarkRGB(item.kind)
        let focusW = Float(pose.focusWeight)
        let sigmaA = SLArchiveOpticalPalette.absorptionSigmaA(for: item.kind, focusWeight: focusW)

        // Neighbor spill gain: 1st neighbor 0.19, 2nd neighbor 0.065, >= 3rd fades to 0 (Spec 5.3)
        let spillGain: Float = {
            let r = pose.absDistance
            if r < 0.35 || r >= 2.85 { return 0.0 }
            if r <= 1.0 {
                return Float(0.19 * ((r - 0.35) / 0.65))
            }
            if r <= 2.0 {
                return Float(0.19 + (0.065 - 0.19) * (r - 1.0))
            }
            return Float(0.065 * max(0.0, 1.0 - (r - 2.0) / 0.85))
        }()

        let distSign: Float = pose.signedDistance > 0.05 ? 1.0 : (pose.signedDistance < -0.05 ? -1.0 : 0.0)

        var cx = Float(pose.centerX)
        var cy = Float(pose.centerY)
        var cz = Float(pose.centerZ)
        var halfW = Float(SLGlassArchiveProjection.sliceBaseWidth * 0.5 * pose.scaleB)
        var halfH = Float(SLGlassArchiveProjection.sliceBaseHeight * 0.5 * pose.scaleB)
        var cornerR = Float(SLGlassArchiveProjection.sliceCornerRadius * pose.scaleB)
        var yawRad = Float(pose.yawDegrees * .pi / 180.0)
        var pitchRad = Float(pose.pitchDegrees * .pi / 180.0)
        var curv: Float = 1.0
        var blackBacking: Float = 0.0

        if let morph {
            if isMorphFocal {
                // Single pure-black capsule morphing seamlessly into focal curved glass slice (Spec 4.3)
                cx = Float(morph.center.x - stageOrigin.x)
                cy = Float(morph.center.y - stageOrigin.y)
                cz = Float(pose.centerZ * morph.perspectiveWeight)
                halfW = Float(morph.width * 0.5)
                halfH = Float(morph.height * 0.5)
                cornerR = Float(morph.cornerRadius)
                yawRad = Float((pose.yawDegrees * .pi / 180.0) * Double(morph.perspectiveWeight))
                pitchRad = Float((pose.pitchDegrees * .pi / 180.0) * Double(morph.perspectiveWeight))
                curv = Float(morph.curvatureWeight)
                blackBacking = Float(morph.blackBacking)
            } else {
                // Neighbor slices spread outward from focal binding side (Spec 4.3)
                let spread = morph.neighborSpread
                let focalStageX = morph.center.x - stageOrigin.x
                let focalStageY = morph.center.y - stageOrigin.y
                cx = Float(focalStageX + (pose.centerX - focalPose.centerX) * spread)
                cy = Float(focalStageY + (pose.centerY - focalPose.centerY) * spread)
                cz = Float(pose.centerZ * spread)
                curv = Float(morph.curvatureWeight)
            }
        }

        return SLArchiveSliceUniformsGPU(
            centerAndScale: SIMD4<Float>(cx, cy, cz, Float(pose.focalLength)),
            sizeAndAngles: SIMD4<Float>(halfW, halfH, yawRad, pitchRad),
            shapeParams: SIMD4<Float>(cornerR, Float(pose.scaleB), curv, blackBacking),
            opticalParams: SIMD4<Float>(focusW, sliceAlpha, spillGain, curv),
            sigmaAAndSign: SIMD4<Float>(sigmaA.x, sigmaA.y, sigmaA.z, distSign),
            themeLight: SIMD4<Float>(lightLin.x, lightLin.y, lightLin.z, 1.0),
            themeDark: SIMD4<Float>(darkLin.x, darkLin.y, darkLin.z, 1.0),
            originAndViewport: SIMD4<Float>(Float(stageOrigin.x), Float(stageOrigin.y), Float(totalViewport.width), Float(totalViewport.height))
        )
    }

    private func makePageUniforms(
        pose: SLGlassArchiveProjection.SlicePose,
        spec: SLGlassArchiveProjection.InnerPageSpec,
        module: SLStudyModuleKind,
        alpha: Float,
        stageOrigin: CGPoint,
        totalViewport: CGSize,
        morph: SLStudyLaunchMorphState?
    ) -> SLArchivePageUniformsGPU {
        let lightLin = SLArchiveOpticalPalette.linearLightRGB(module)
        let darkLin = SLArchiveOpticalPalette.linearDarkRGB(module)
        let pocketHalfH = SLGlassArchiveProjection.sliceBaseHeight * 0.5 * pose.scaleB
        let liftPt = (pocketHalfH + spec.exposePt) - spec.height * 0.5

        var cx = Float(pose.centerX)
        var cy = Float(pose.centerY)
        var cz = Float(pose.centerZ)
        var yawRad = Float(pose.yawDegrees * .pi / 180.0)
        var pitchRad = Float(pose.pitchDegrees * .pi / 180.0)
        if let morph {
            cx = Float(morph.center.x - stageOrigin.x)
            cy = Float(morph.center.y - stageOrigin.y)
            cz = Float(pose.centerZ * morph.perspectiveWeight)
            yawRad = Float((pose.yawDegrees * .pi / 180.0) * Double(morph.perspectiveWeight))
            pitchRad = Float((pose.pitchDegrees * .pi / 180.0) * Double(morph.perspectiveWeight))
        }

        return SLArchivePageUniformsGPU(
            centerAndScale: SIMD4<Float>(cx, cy, cz, Float(pose.focalLength)),
            sizeAndAngles: SIMD4<Float>(Float(spec.width * 0.5), Float(spec.height * 0.5), yawRad, pitchRad),
            pageTransform: SIMD4<Float>(Float(liftPt), Float(spec.shiftXPt), Float(spec.localYawDegrees * .pi / 180.0), Float(spec.rollDegrees * .pi / 180.0)),
            pageBendAndDepth: SIMD4<Float>(Float(spec.tipBendPt), Float(spec.localZOffsetPt), Float(8.0 * pose.scaleB), Float(-pocketHalfH + 4.0 * pose.scaleB)),
            lightColor: SIMD4<Float>(lightLin.x, lightLin.y, lightLin.z, alpha),
            darkColor: SIMD4<Float>(darkLin.x, darkLin.y, darkLin.z, Float(spec.tier)),
            originAndViewport: SIMD4<Float>(Float(stageOrigin.x), Float(stageOrigin.y), Float(totalViewport.width), Float(totalViewport.height))
        )
    }

    private func encodeFullscreenPass<T>(
        commandBuffer: MTLCommandBuffer,
        target: MTLTexture,
        pipeline: MTLRenderPipelineState,
        clear: Bool,
        fragmentUniforms: inout T,
        uniformSize: Int
    ) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = clear ? .clear : .load
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: pass) {
            enc.setRenderPipelineState(pipeline)
            enc.setFragmentBytes(&fragmentUniforms, length: uniformSize, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }
    }

    private func encodeCopyPass(
        commandBuffer: MTLCommandBuffer,
        src: MTLTexture,
        dst: MTLTexture,
        copyPipeline: MTLRenderPipelineState
    ) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = dst
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: pass) {
            enc.setRenderPipelineState(copyPipeline)
            enc.setFragmentTexture(src, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }
    }

    private func encodeSeparableBlur(
        commandBuffer: MTLCommandBuffer,
        srcDst: MTLTexture,
        scratch: MTLTexture,
        blurPipeline: MTLRenderPipelineState,
        sigmaPt: Float,
        pxPerPt: Float,
        gain: Float
    ) {
        let sigmaPx = max(0.5, sigmaPt * pxPerPt)
        let radius = min(24.0, max(1.0, ceil(sigmaPx * 2.5)))
        let invW = 1.0 / Float(max(1, srcDst.width))
        let invH = 1.0 / Float(max(1, srcDst.height))

        // Horizontal pass: srcDst -> scratch
        var hU = SLArchiveBlurUniformsGPU(
            texelAndDir: SIMD4<Float>(invW, invH, 1.0, 0.0),
            params: SIMD4<Float>(sigmaPx, radius, 1.0, 0.0)
        )
        let hPass = MTLRenderPassDescriptor()
        hPass.colorAttachments[0].texture = scratch
        hPass.colorAttachments[0].loadAction = .dontCare
        hPass.colorAttachments[0].storeAction = .store
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: hPass) {
            enc.setRenderPipelineState(blurPipeline)
            enc.setFragmentTexture(srcDst, index: 0)
            enc.setFragmentBytes(&hU, length: MemoryLayout<SLArchiveBlurUniformsGPU>.stride, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }

        // Vertical pass: scratch -> srcDst
        var vU = SLArchiveBlurUniformsGPU(
            texelAndDir: SIMD4<Float>(invW, invH, 0.0, 1.0),
            params: SIMD4<Float>(sigmaPx, radius, gain, 0.0)
        )
        let vPass = MTLRenderPassDescriptor()
        vPass.colorAttachments[0].texture = srcDst
        vPass.colorAttachments[0].loadAction = .dontCare
        vPass.colorAttachments[0].storeAction = .store
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: vPass) {
            enc.setRenderPipelineState(blurPipeline)
            enc.setFragmentTexture(scratch, index: 0)
            enc.setFragmentBytes(&vU, length: MemoryLayout<SLArchiveBlurUniformsGPU>.stride, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }
    }

    private func encodeLabelPass(
        commandBuffer: MTLCommandBuffer,
        target: MTLTexture,
        behind: MTLTexture,
        blurred: MTLTexture,
        glyph: MTLTexture,
        uniforms: inout SLArchiveLabelUniformsGPU,
        pipeline: MTLRenderPipelineState
    ) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .load
        pass.colorAttachments[0].storeAction = .store
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: pass) {
            enc.setRenderPipelineState(pipeline)
            enc.setFragmentBytes(&uniforms, length: MemoryLayout<SLArchiveLabelUniformsGPU>.stride, index: 0)
            enc.setFragmentTexture(behind, index: 0)
            enc.setFragmentTexture(blurred, index: 1)
            enc.setFragmentTexture(glyph, index: 2)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }
    }
}

// MARK: - 6. R4 In-Hall Explicit-Draw MTKView Host (Zero Idle GPU Submits + Native Pan/Tap)

struct SLArchiveMetalStageView: UIViewRepresentable {
    let items: [SLGlassArchiveItem]
    let continuousQ: Double
    let committedIndex: Int
    let inspectProgress: Double
    let pageProgress: SIMD3<Double>
    let browsePageSettle: Double
    let textOpacity: Double
    let showFloatingLabel: Bool
    let isInspecting: Bool
    let isRenderingActive: Bool
    let lowPower: Bool
    let gestureEnabled: Bool
    let onPanBegan: () -> Void
    let onPanChanged: (CGFloat, CGFloat) -> Void
    let onPanEnded: (CGFloat) -> Void
    let onTap: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: SLArchiveMetalContext.shared.device)
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.framebufferOnly = true
        view.colorPixelFormat = .bgra8Unorm_srgb
        view.isOpaque = false
        view.layer.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.delegate = context.coordinator

        let pan = SLHorizontalAxisPanGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePan(_:))
        )
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = false
        pan.delegate = context.coordinator

        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:))
        )
        tap.cancelsTouchesInView = false
        tap.require(toFail: pan)
        tap.delegate = context.coordinator

        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(tap)
        context.coordinator.panRecognizer = pan
        context.coordinator.tapRecognizer = tap
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.parent = self
        uiView.isUserInteractionEnabled = gestureEnabled
        context.coordinator.panRecognizer?.isEnabled = gestureEnabled
        context.coordinator.tapRecognizer?.isEnabled = gestureEnabled

        guard isRenderingActive else { return }
        let key = context.coordinator.renderKey(for: self, size: uiView.bounds.size, scale: uiView.contentScaleFactor)
        if key != context.coordinator.lastRenderedKey {
            context.coordinator.lastRenderedKey = key
            uiView.draw()
        }
    }

    static func dismantleUIView(_ uiView: MTKView, coordinator: Coordinator) {
        uiView.delegate = nil
        coordinator.drawer.releaseResources()
    }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate, UIGestureRecognizerDelegate {
        var parent: SLArchiveMetalStageView
        fileprivate let drawer = SLArchiveCoreDrawer()
        weak var panRecognizer: SLHorizontalAxisPanGestureRecognizer?
        weak var tapRecognizer: UITapGestureRecognizer?
        var lastRenderedKey: String = ""

        init(parent: SLArchiveMetalStageView) {
            self.parent = parent
        }

        func renderKey(for p: SLArchiveMetalStageView, size: CGSize, scale: CGFloat) -> String {
            let itemSig = p.items.indices.contains(p.committedIndex)
                ? "\(p.items[p.committedIndex].heroNumber)|\(p.items[p.committedIndex].heroUnit)"
                : ""
            return String(
                format: "%.4f|%d|%.4f|%.3f,%.3f,%.3f|%.3f|%.3f|%d|%d|%d|%.0fx%.0f@%.0f|%@",
                p.continuousQ,
                p.committedIndex,
                p.inspectProgress,
                p.pageProgress.x,
                p.pageProgress.y,
                p.pageProgress.z,
                p.browsePageSettle,
                p.textOpacity,
                p.showFloatingLabel ? 1 : 0,
                p.isInspecting ? 1 : 0,
                p.lowPower ? 1 : 0,
                size.width,
                size.height,
                scale,
                itemSig
            )
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            guard parent.isRenderingActive, size.width >= 16, size.height >= 16 else { return }
            lastRenderedKey = ""
            view.draw()
        }

        func draw(in view: MTKView) {
            guard parent.isRenderingActive else { return }
            let size = view.bounds.size
            guard size.width >= 16, size.height >= 16 else { return }
            let frame = SLArchiveRenderFrame(
                items: parent.items,
                continuousQ: parent.continuousQ,
                committedIndex: parent.committedIndex,
                inspectProgress: parent.inspectProgress,
                pageProgress: parent.pageProgress,
                browsePageSettle: parent.browsePageSettle,
                textOpacity: parent.textOpacity,
                showFloatingLabel: parent.showFloatingLabel,
                isInspecting: parent.isInspecting,
                lowPower: parent.lowPower,
                stageRectInViewport: CGRect(origin: .zero, size: size),
                totalViewportSize: size,
                scale: view.contentScaleFactor,
                morph: nil,
                morphButtonTitle: "",
                morphButtonIcon: "",
                useAtomicTransaction: false,
                onFramePresented: nil
            )
            drawer.draw(in: view, frame: frame)
        }

        @objc func handlePan(_ recognizer: UIPanGestureRecognizer) {
            guard parent.gestureEnabled, let view = recognizer.view else { return }
            let translation = recognizer.translation(in: view)
            let velocity = recognizer.velocity(in: view)
            switch recognizer.state {
            case .began:
                parent.onPanBegan()
                parent.onPanChanged(translation.x, velocity.x)
            case .changed:
                parent.onPanChanged(translation.x, velocity.x)
            case .ended, .cancelled, .failed:
                parent.onPanEnded(velocity.x)
            default:
                break
            }
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard parent.gestureEnabled, recognizer.state == .ended, let view = recognizer.view else { return }
            parent.onTap(recognizer.location(in: view))
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard parent.gestureEnabled else { return false }
            guard gestureRecognizer === panRecognizer,
                  let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let view = pan.view else {
                return true
            }
            let translation = pan.translation(in: view)
            let velocity = pan.velocity(in: view)
            let dx = abs(translation.x) > 0.5 ? translation.x : velocity.x
            let dy = abs(translation.y) > 0.5 ? translation.y : velocity.y
            return abs(dx) > 1.25 * abs(dy)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            otherGestureRecognizer is UIScreenEdgePanGestureRecognizer
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }
    }
}

// MARK: - 7. R3 Full-Viewport Continuous Button -> Curved Glass Morph MTKView Host

struct SLArchiveMorphMetalView: UIViewRepresentable {
    let items: [SLGlassArchiveItem]
    let focusIndex: Int
    let stageRectInRoot: CGRect
    let morphState: SLStudyLaunchMorphState
    let buttonTitle: String
    let buttonIcon: String
    let lowPower: Bool
    let isFirstHandoffFrame: Bool
    let onPresented: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: SLArchiveMetalContext.shared.device)
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.framebufferOnly = true
        view.colorPixelFormat = .bgra8Unorm_srgb
        view.isOpaque = false
        view.layer.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.isUserInteractionEnabled = false
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.parent = self
        let size = uiView.bounds.size
        guard size.width >= 16, size.height >= 16 else { return }
        let key = String(
            format: "%.4f|%d|%.1f,%.1f,%.1f,%.1f|%.0fx%.0f",
            morphState.progress,
            focusIndex,
            stageRectInRoot.origin.x,
            stageRectInRoot.origin.y,
            stageRectInRoot.width,
            stageRectInRoot.height,
            size.width,
            size.height
        )
        if key != context.coordinator.lastKey {
            context.coordinator.lastKey = key
            uiView.draw()
        }
    }

    static func dismantleUIView(_ uiView: MTKView, coordinator: Coordinator) {
        uiView.delegate = nil
        coordinator.drawer.releaseResources()
    }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        var parent: SLArchiveMorphMetalView
        fileprivate let drawer = SLArchiveCoreDrawer()
        var lastKey: String = ""

        init(parent: SLArchiveMorphMetalView) {
            self.parent = parent
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            guard size.width >= 16, size.height >= 16 else { return }
            lastKey = ""
            view.draw()
        }

        func draw(in view: MTKView) {
            let size = view.bounds.size
            guard size.width >= 16, size.height >= 16, !parent.items.isEmpty else { return }
            let clampedIdx = min(max(0, parent.focusIndex), parent.items.count - 1)
            let frame = SLArchiveRenderFrame(
                items: parent.items,
                continuousQ: Double(clampedIdx),
                committedIndex: clampedIdx,
                inspectProgress: 0.0,
                pageProgress: SIMD3<Double>(0, 0, 0),
                browsePageSettle: Double(parent.morphState.curvatureWeight),
                textOpacity: 1.0,
                showFloatingLabel: parent.morphState.labelOpacity > 0.01,
                isInspecting: false,
                lowPower: parent.lowPower,
                stageRectInViewport: parent.stageRectInRoot,
                totalViewportSize: size,
                scale: view.contentScaleFactor,
                morph: parent.morphState,
                morphButtonTitle: parent.buttonTitle,
                morphButtonIcon: parent.buttonIcon,
                useAtomicTransaction: parent.isFirstHandoffFrame,
                onFramePresented: parent.onPresented
            )
            drawer.draw(in: view, frame: frame)
        }
    }
}

// MARK: - 8. Reference B: Shared-Device Real-Card-Sampled Frosted Pocket Metal Renderer (Spec 7.2 & 7.3)

private struct SLPocketGlobalUniformsGPU {
    var canvasAndPocket: SIMD4<Float>
    var pocketOriginAndR: SIMD4<Float>
    var bagColorAndFlags: SIMD4<Float>
    var extraParams: SIMD4<Float>
}

private struct SLPocketCardUniformsGPU {
    var canvasAndPocket: SIMD4<Float>
    var pocketOriginAndR: SIMD4<Float>
    var cardPose: SIMD4<Float>
    var cardSizeAndBend: SIMD4<Float>
    var highlightFlags: SIMD4<Float>
}

struct SLPocketRenderCardInput: Equatable {
    let articleID: Int
    let subjectID: Int
    let title: String
    let indexBadge: String
    let xOffsetPt: CGFloat
    let liftAboveBottomPt: CGFloat
    let angleRadians: Double
    let scale: CGFloat
    let widthPt: CGFloat
    let heightPt: CGFloat
    let topBendPt: CGFloat
    let isLifted: Bool
    let zOrder: Double
    let diagnosticSplitColors: (UIColor, UIColor)?

    static func == (lhs: SLPocketRenderCardInput, rhs: SLPocketRenderCardInput) -> Bool {
        lhs.articleID == rhs.articleID &&
            lhs.subjectID == rhs.subjectID &&
            lhs.title == rhs.title &&
            lhs.indexBadge == rhs.indexBadge &&
            lhs.xOffsetPt == rhs.xOffsetPt &&
            lhs.liftAboveBottomPt == rhs.liftAboveBottomPt &&
            lhs.angleRadians == rhs.angleRadians &&
            lhs.scale == rhs.scale &&
            lhs.widthPt == rhs.widthPt &&
            lhs.heightPt == rhs.heightPt &&
            lhs.topBendPt == rhs.topBendPt &&
            lhs.isLifted == rhs.isLifted &&
            lhs.zOrder == rhs.zOrder &&
            (lhs.diagnosticSplitColors == nil) == (rhs.diagnosticSplitColors == nil)
    }
}

struct SLPocketRenderFrame {
    let canvasSizePt: CGSize
    let pocketWidthPt: CGFloat
    let pocketBottomCenterPt: CGPoint
    let tone: SLNotePocketTone
    let cards: [SLPocketRenderCardInput]
    let activePullLiftPt: CGFloat
    let scale: CGFloat
    let lowPower: Bool
}

@MainActor
private final class SLPocketWorkingTextures {
    private(set) var widthPx: Int = 0
    private(set) var heightPx: Int = 0

    var cardsFull: MTLTexture?
    var g24A: MTLTexture?
    var g24B: MTLTexture?
    var g8A: MTLTexture?
    var g8B: MTLTexture?
    var g19A: MTLTexture?
    var g19B: MTLTexture?

    func ensureAllocated(device: MTLDevice, widthPx: Int, heightPx: Int) -> Bool {
        let w = max(32, widthPx)
        let h = max(32, heightPx)
        if w == self.widthPx && h == self.heightPx &&
            cardsFull != nil && g24A != nil && g24B != nil &&
            g8A != nil && g8B != nil && g19A != nil && g19B != nil {
            return true
        }
        func makeTex(_ tw: Int, _ th: Int) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: max(16, tw), height: max(16, th), mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            return device.makeTexture(descriptor: d)
        }
        guard let cf = makeTex(w, h),
              let a24 = makeTex(w / 2, h / 2), let b24 = makeTex(w / 2, h / 2),
              let a8 = makeTex(w / 4, h / 4), let b8 = makeTex(w / 4, h / 4),
              let a19 = makeTex(w / 8, h / 8), let b19 = makeTex(w / 8, h / 8) else {
            return false
        }
        self.widthPx = w
        self.heightPx = h
        self.cardsFull = cf
        self.g24A = a24
        self.g24B = b24
        self.g8A = a8
        self.g8B = b8
        self.g19A = a19
        self.g19B = b19
        return true
    }

    func release() {
        widthPx = 0
        heightPx = 0
        cardsFull = nil
        g24A = nil; g24B = nil
        g8A = nil; g8B = nil
        g19A = nil; g19B = nil
    }
}

/// Caches real note cover `MTLTexture`s per `(articleID, subjectID, title, size, scale)` so dragging/fanning updates matrices only.
@MainActor
final class SLPocketCoverTextureCache {
    static let shared = SLPocketCoverTextureCache()
    private var textures: [String: MTLTexture] = [:]

    func texture(
        device: MTLDevice,
        card: SLPocketRenderCardInput,
        scale: CGFloat
    ) -> MTLTexture? {
        let diagTag: String = {
            guard let pair = card.diagnosticSplitColors else { return "art" }
            var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
            var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
            pair.0.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
            pair.1.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
            return String(format: "diag:%.2f,%.2f,%.2f|%.2f,%.2f,%.2f", r1, g1, b1, r2, g2, b2)
        }()
        let key = "\(card.articleID)|\(card.subjectID)|\(card.title.hashValue)|\(card.indexBadge)|\(Int(card.widthPt))x\(Int(card.heightPt))@\(Int(scale))|\(diagTag)"
        if let existing = textures[key] {
            return existing
        }
        let uiImage = SLNoteCoverRenderer.renderUIImage(
            articleID: card.articleID,
            subjectID: card.subjectID,
            title: card.title,
            indexBadge: card.indexBadge,
            sizePt: CGSize(width: max(60, card.widthPt), height: max(48, card.heightPt)),
            scale: scale,
            diagnosticSplitColors: card.diagnosticSplitColors
        )
        guard let tex = Self.uploadBGRAImage(uiImage, device: device) else { return nil }
        if textures.count > 48 {
            textures.removeAll(keepingCapacity: true)
        }
        textures[key] = tex
        return tex
    }

    func clear() {
        textures.removeAll()
    }

    private static func uploadBGRAImage(_ image: UIImage, device: MTLDevice) -> MTLTexture? {
        guard let cgImage = image.cgImage else { return nil }
        let width = max(1, cgImage.width)
        let height = max(1, cgImage.height)
        let bytesPerRow = width * 4
        var raw = Data(count: bytesPerRow * height)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let ok: Bool = raw.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                  ) else {
                return false
            }
            ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard ok else { return nil }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: false)
        desc.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        raw.withUnsafeBytes { ptr in
            if let base = ptr.baseAddress {
                tex.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: base, bytesPerRow: bytesPerRow)
            }
        }
        return tex
    }
}

@MainActor
private final class SLPocketCoreDrawer {
    private let working = SLPocketWorkingTextures()
    private let inFlightSemaphore = DispatchSemaphore(value: 3)

    func releaseResources() {
        working.release()
    }

    func draw(in mtkView: MTKView, frame: SLPocketRenderFrame) {
        let ctx = SLArchiveMetalContext.shared
        guard ctx.isPocketAvailable,
              let device = ctx.device,
              let queue = ctx.commandQueue else {
            return
        }
        let drawableW = Int(mtkView.drawableSize.width)
        let drawableH = Int(mtkView.drawableSize.height)
        guard drawableW >= 32, drawableH >= 32 else { return }

        guard inFlightSemaphore.wait(timeout: .now()) == .success else { return }
        guard working.ensureAllocated(device: device, widthPx: drawableW, heightPx: drawableH),
              let drawable = mtkView.currentDrawable,
              let commandBuffer = queue.makeCommandBuffer() else {
            inFlightSemaphore.signal()
            return
        }

        let sem = inFlightSemaphore
        commandBuffer.addCompletedHandler { _ in sem.signal() }

        encodePocketPasses(commandBuffer: commandBuffer, device: device, outputTexture: drawable.texture, frame: frame)
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    /// Renders a single offscreen static frame for collapsed pockets so multiple collapsed pockets hold zero live `MTKView`s (Spec 7.1 & 8.2).
    func renderStaticSnapshot(frame: SLPocketRenderFrame) -> UIImage? {
        let ctx = SLArchiveMetalContext.shared
        guard ctx.isPocketAvailable,
              let device = ctx.device,
              let queue = ctx.commandQueue else {
            return nil
        }
        let scale = max(1.0, frame.scale)
        let wPx = max(32, Int((frame.canvasSizePt.width * scale).rounded()))
        let hPx = max(32, Int((frame.canvasSizePt.height * scale).rounded()))
        guard working.ensureAllocated(device: device, widthPx: wPx, heightPx: hPx) else { return nil }

        let outDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: wPx, height: hPx, mipmapped: false)
        outDesc.usage = [.renderTarget, .shaderRead]
        outDesc.storageMode = .shared
        guard let outTex = device.makeTexture(descriptor: outDesc),
              let cmd = queue.makeCommandBuffer() else {
            return nil
        }
        encodePocketPasses(commandBuffer: cmd, device: device, outputTexture: outTex, frame: frame)
        cmd.commit()
        cmd.waitUntilCompleted()

        let bytesPerRow = wPx * 4
        var bytes = Data(count: bytesPerRow * hPx)
        bytes.withUnsafeMutableBytes { ptr in
            if let base = ptr.baseAddress {
                outTex.getBytes(base, bytesPerRow: bytesPerRow, from: MTLRegionMake2D(0, 0, wPx, hPx), mipmapLevel: 0)
            }
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let provider = CGDataProvider(data: bytes as CFData),
              let cg = CGImage(
                width: wPx,
                height: hPx,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else {
            return nil
        }
        return UIImage(cgImage: cg, scale: scale, orientation: .up)
    }

    private func encodePocketPasses(
        commandBuffer: MTLCommandBuffer,
        device: MTLDevice,
        outputTexture: MTLTexture,
        frame: SLPocketRenderFrame
    ) {
        let ctx = SLArchiveMetalContext.shared
        guard let backPipe = ctx.pocketBackWallPipeline,
              let cardPipe = ctx.pocketCardPipeline,
              let copyPipe = ctx.copyPipeline,
              let blurPipe = ctx.blurPipeline,
              let compPipe = ctx.pocketCompositePipeline,
              let pageVerts = ctx.pageMeshVerts,
              let pageIdx = ctx.pageMeshIndices,
              let fallbackTex = ctx.fallback1x1Texture,
              let cardsFull = working.cardsFull,
              let g24A = working.g24A, let g24B = working.g24B,
              let g8A = working.g8A, let g8B = working.g8B,
              let g19A = working.g19A, let g19B = working.g19B else {
            return
        }

        let pocketW = max(120.0, frame.pocketWidthPt)
        let wallH = pocketW * SLNotePocketGeometry.wallHeightRatio
        let lipR = pocketW * SLNotePocketGeometry.lipCornerRatio
        let botR = pocketW * SLNotePocketGeometry.bottomCornerRatio
        let backExtra = pocketW * SLNotePocketGeometry.backWallExtraRatio
        let bagLin = frame.tone.linearRGB
        let scale = max(1.0, frame.scale)

        var globalU = SLPocketGlobalUniformsGPU(
            canvasAndPocket: SIMD4<Float>(Float(frame.canvasSizePt.width), Float(frame.canvasSizePt.height), Float(pocketW), Float(wallH)),
            pocketOriginAndR: SIMD4<Float>(Float(frame.pocketBottomCenterPt.x), Float(frame.pocketBottomCenterPt.y), Float(lipR), Float(botR)),
            bagColorAndFlags: SIMD4<Float>(bagLin.x, bagLin.y, bagLin.z, frame.tone.isDark ? 1.0 : 0.0),
            extraParams: SIMD4<Float>(Float(scale), Float(backExtra), Float(frame.activePullLiftPt), frame.lowPower ? 1.0 : 0.0)
        )

        // Pass 1: Back pocket wall + all real cover cards (UNCLIPPED at lip -> complete `CardsScene`!)
        let scenePass = MTLRenderPassDescriptor()
        scenePass.colorAttachments[0].texture = cardsFull
        scenePass.colorAttachments[0].loadAction = .clear
        scenePass.colorAttachments[0].storeAction = .store
        scenePass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: scenePass) {
            enc.setRenderPipelineState(backPipe)
            enc.setFragmentBytes(&globalU, length: MemoryLayout<SLPocketGlobalUniformsGPU>.stride, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)

            let sortedCards = frame.cards.sorted { $0.zOrder < $1.zOrder }
            enc.setRenderPipelineState(cardPipe)
            enc.setVertexBuffer(pageVerts, offset: 0, index: 0)
            let cardCornerR = 10.0 * (pocketW / SLNotePocketGeometry.referencePocketWidth)
            for card in sortedCards {
                let tex = SLPocketCoverTextureCache.shared.texture(device: device, card: card, scale: scale) ?? fallbackTex
                var cardU = SLPocketCardUniformsGPU(
                    canvasAndPocket: SIMD4<Float>(Float(frame.canvasSizePt.width), Float(frame.canvasSizePt.height), Float(pocketW), Float(wallH)),
                    pocketOriginAndR: SIMD4<Float>(Float(frame.pocketBottomCenterPt.x), Float(frame.pocketBottomCenterPt.y), Float(botR), Float(cardCornerR)),
                    cardPose: SIMD4<Float>(Float(card.xOffsetPt), Float(card.liftAboveBottomPt), Float(card.angleRadians), Float(card.scale)),
                    cardSizeAndBend: SIMD4<Float>(Float(card.widthPt), Float(card.heightPt), Float(card.topBendPt), 1.0),
                    highlightFlags: SIMD4<Float>(card.isLifted ? 1.0 : 0.0, 1.0, 0.0, 0.0)
                )
                enc.setVertexBytes(&cardU, length: MemoryLayout<SLPocketCardUniformsGPU>.stride, index: 1)
                enc.setFragmentBytes(&cardU, length: MemoryLayout<SLPocketCardUniformsGPU>.stride, index: 0)
                enc.setFragmentTexture(tex, index: 0)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: ctx.pageMeshIndexCount, indexType: .uint16, indexBuffer: pageIdx, indexBufferOffset: 0)
            }
            enc.endEncoding()
        }

        // Pass 2: Pyramid downscale & separable Gaussian pre-filters for effective sigma = 2.4pt (1/2), 8pt (1/4), 19pt (1/8) (Spec 7.3)
        let canvasW = max(1.0, Float(frame.canvasSizePt.width))
        let maxRadius: Float = frame.lowPower ? 12.0 : 24.0

        // G2.4 at 1/2 res directly from full CardsScene
        encodeDownscaleCopy(commandBuffer: commandBuffer, src: cardsFull, dst: g24A, copyPipe: copyPipe)
        encodePocketBlur(commandBuffer: commandBuffer, srcDst: g24A, scratch: g24B, blurPipe: blurPipe, sigmaPt: 2.4, pxPerPt: Float(g24A.width) / canvasW, maxRadius: maxRadius)

        // G8 at 1/4 res (cascaded from G2.4 with sqrt(8^2 - 2.4^2) = 7.63pt -> exact 8.0pt effective sigma, zero aliasing)
        encodeDownscaleCopy(commandBuffer: commandBuffer, src: g24A, dst: g8A, copyPipe: copyPipe)
        encodePocketBlur(commandBuffer: commandBuffer, srcDst: g8A, scratch: g8B, blurPipe: blurPipe, sigmaPt: 7.63, pxPerPt: Float(g8A.width) / canvasW, maxRadius: maxRadius)

        // G19 at 1/8 res (cascaded from G8 with sqrt(19^2 - 8^2) = 17.23pt -> exact 19.0pt effective sigma)
        encodeDownscaleCopy(commandBuffer: commandBuffer, src: g8A, dst: g19A, copyPipe: copyPipe)
        encodePocketBlur(commandBuffer: commandBuffer, srcDst: g19A, scratch: g19B, blurPipe: blurPipe, sigmaPt: 17.23, pxPerPt: Float(g19A.width) / canvasW, maxRadius: maxRadius)

        // Pass 3: Final three-zone translucent composite + lip refraction & highlight -> outputTexture (sRGB)
        let compPass = MTLRenderPassDescriptor()
        compPass.colorAttachments[0].texture = outputTexture
        compPass.colorAttachments[0].loadAction = .clear
        compPass.colorAttachments[0].storeAction = .store
        compPass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: compPass) {
            enc.setRenderPipelineState(compPipe)
            enc.setFragmentBytes(&globalU, length: MemoryLayout<SLPocketGlobalUniformsGPU>.stride, index: 0)
            enc.setFragmentTexture(cardsFull, index: 0)
            enc.setFragmentTexture(g24A, index: 1)
            enc.setFragmentTexture(g8A, index: 2)
            enc.setFragmentTexture(g19A, index: 3)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }
    }

    private func encodeDownscaleCopy(
        commandBuffer: MTLCommandBuffer,
        src: MTLTexture,
        dst: MTLTexture,
        copyPipe: MTLRenderPipelineState
    ) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = dst
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: pass) {
            enc.setRenderPipelineState(copyPipe)
            enc.setFragmentTexture(src, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }
    }

    private func encodePocketBlur(
        commandBuffer: MTLCommandBuffer,
        srcDst: MTLTexture,
        scratch: MTLTexture,
        blurPipe: MTLRenderPipelineState,
        sigmaPt: Float,
        pxPerPt: Float,
        maxRadius: Float = 24.0
    ) {
        let sigmaPx = max(0.5, sigmaPt * pxPerPt)
        let radius = min(maxRadius, max(1.0, ceil(sigmaPx * 3.0)))
        let invW = 1.0 / Float(max(1, srcDst.width))
        let invH = 1.0 / Float(max(1, srcDst.height))

        var hU = SLArchiveBlurUniformsGPU(texelAndDir: SIMD4<Float>(invW, invH, 1.0, 0.0), params: SIMD4<Float>(sigmaPx, radius, 1.0, 0.0))
        let hPass = MTLRenderPassDescriptor()
        hPass.colorAttachments[0].texture = scratch
        hPass.colorAttachments[0].loadAction = .dontCare
        hPass.colorAttachments[0].storeAction = .store
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: hPass) {
            enc.setRenderPipelineState(blurPipe)
            enc.setFragmentTexture(srcDst, index: 0)
            enc.setFragmentBytes(&hU, length: MemoryLayout<SLArchiveBlurUniformsGPU>.stride, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }

        var vU = SLArchiveBlurUniformsGPU(texelAndDir: SIMD4<Float>(invW, invH, 0.0, 1.0), params: SIMD4<Float>(sigmaPx, radius, 1.0, 0.0))
        let vPass = MTLRenderPassDescriptor()
        vPass.colorAttachments[0].texture = srcDst
        vPass.colorAttachments[0].loadAction = .dontCare
        vPass.colorAttachments[0].storeAction = .store
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: vPass) {
            enc.setRenderPipelineState(blurPipe)
            enc.setFragmentTexture(scratch, index: 0)
            enc.setFragmentBytes(&vU, length: MemoryLayout<SLArchiveBlurUniformsGPU>.stride, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }
    }
}

/// Shared static snapshot cache for collapsed note pockets so collapsed pockets keep zero live `MTKView`s.
@MainActor
final class SLPocketStaticSnapshotCache {
    static let shared = SLPocketStaticSnapshotCache()
    private let drawer = SLPocketCoreDrawer()
    private var cache: [String: UIImage] = [:]

    func snapshot(for frame: SLPocketRenderFrame, key: String) -> UIImage? {
        if let cached = cache[key] {
            return cached
        }
        guard let image = drawer.renderStaticSnapshot(frame: frame) else { return nil }
        if cache.count > 16 {
            cache.removeAll(keepingCapacity: true)
        }
        cache[key] = image
        return image
    }

    func clear() {
        cache.removeAll()
        drawer.releaseResources()
    }
}

/// Live explicit-draw `MTKView` host mounted EXCLUSIVELY for the single currently active note pocket (Spec 7.1 & 8.2).
/// Supports exposed-card vertical pull-out (`7pt` / `1.25x` upward lock) without blocking parent scrolling on pocket body/empty space.
struct SLPocketMetalView: UIViewRepresentable {
    let frame: SLPocketRenderFrame
    let isExpanded: Bool
    let isRenderingActive: Bool
    let hitTestExposedCard: (CGPoint) -> Int?
    let onTap: (CGPoint) -> Void
    let onPullBegan: (Int) -> Void
    let onPullChanged: (Int, CGFloat, CGFloat) -> Void
    let onPullEnded: (Int, CGFloat, CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: SLArchiveMetalContext.shared.device)
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.framebufferOnly = true
        view.colorPixelFormat = .bgra8Unorm_srgb
        view.isOpaque = false
        view.layer.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.delegate = context.coordinator

        let pan = SLVerticalCardPullGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePull(_:))
        )
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = false
        pan.delegate = context.coordinator

        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:))
        )
        tap.cancelsTouchesInView = false
        tap.require(toFail: pan)
        tap.delegate = context.coordinator

        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(tap)
        context.coordinator.pullRecognizer = pan
        context.coordinator.tapRecognizer = tap
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.pullRecognizer?.canStartAt = { [weak coord = context.coordinator] pt in
            guard let coord, coord.parent.isExpanded else { return false }
            return coord.parent.hitTestExposedCard(pt) != nil
        }

        guard isRenderingActive else { return }
        let key = context.coordinator.renderKey(for: frame, size: uiView.bounds.size, scale: uiView.contentScaleFactor)
        if key != context.coordinator.lastRenderedKey {
            context.coordinator.lastRenderedKey = key
            uiView.draw()
        }
    }

    static func dismantleUIView(_ uiView: MTKView, coordinator: Coordinator) {
        uiView.delegate = nil
        coordinator.drawer.releaseResources()
    }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate, UIGestureRecognizerDelegate {
        var parent: SLPocketMetalView
        fileprivate let drawer = SLPocketCoreDrawer()
        weak var pullRecognizer: SLVerticalCardPullGestureRecognizer?
        weak var tapRecognizer: UITapGestureRecognizer?
        var activePullCardID: Int?
        var lastRenderedKey: String = ""

        init(parent: SLPocketMetalView) {
            self.parent = parent
        }

        func renderKey(for f: SLPocketRenderFrame, size: CGSize, scale: CGFloat) -> String {
            let cardsSig = f.cards.map {
                String(format: "%d:%.2f,%.2f,%.3f,%.3f,%.2f,%.1f", $0.articleID, $0.xOffsetPt, $0.liftAboveBottomPt, $0.angleRadians, $0.scale, $0.topBendPt, $0.zOrder)
            }.joined(separator: ";")
            return "\(f.tone.rawValue)|\(Int(size.width))x\(Int(size.height))@\(Int(scale))|\(f.lowPower ? 1 : 0)|\(String(format: "%.1f", f.activePullLiftPt))|\(cardsSig)"
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            guard parent.isRenderingActive, size.width >= 32, size.height >= 32 else { return }
            lastRenderedKey = ""
            view.draw()
        }

        func draw(in view: MTKView) {
            guard parent.isRenderingActive else { return }
            let size = view.bounds.size
            guard size.width >= 32, size.height >= 32 else { return }
            drawer.draw(in: view, frame: parent.frame)
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let view = recognizer.view else { return }
            parent.onTap(recognizer.location(in: view))
        }

        @objc func handlePull(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view else { return }
            let translation = recognizer.translation(in: view)
            let velocity = recognizer.velocity(in: view)
            switch recognizer.state {
            case .began:
                let startPt = pullRecognizer?.initialTouchLocation ?? recognizer.location(in: view)
                guard let cardID = parent.hitTestExposedCard(startPt) else {
                    recognizer.state = .cancelled
                    return
                }
                activePullCardID = cardID
                parent.onPullBegan(cardID)
                parent.onPullChanged(cardID, max(0, -translation.y), max(0, -velocity.y))
            case .changed:
                guard let cardID = activePullCardID else { return }
                parent.onPullChanged(cardID, max(0, -translation.y), max(0, -velocity.y))
            case .ended, .cancelled, .failed:
                guard let cardID = activePullCardID else { return }
                activePullCardID = nil
                parent.onPullEnded(cardID, max(0, -translation.y), max(0, -velocity.y))
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard gestureRecognizer === pullRecognizer,
                  let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let view = pan.view else {
                return true
            }
            guard parent.isExpanded else { return false }
            let startPt = pullRecognizer?.initialTouchLocation ?? pan.location(in: view)
            guard parent.hitTestExposedCard(startPt) != nil else { return false }
            let t = pan.translation(in: view)
            let v = pan.velocity(in: view)
            let dy = abs(t.y) > 0.5 ? t.y : v.y
            let dx = abs(t.x) > 0.5 ? t.x : v.x
            return (-dy) >= 1.25 * abs(dx)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            otherGestureRecognizer is UIScreenEdgePanGestureRecognizer
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }
    }
}

