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
    var depthAndPass: SIMD4<Float>
    var originAndViewport: SIMD4<Float>
}

private struct SLArchivePageUniformsGPU {
    var centerAndScale: SIMD4<Float>
    var sizeAndAngles: SIMD4<Float>
    var printRegion: SIMD4<Float>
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
    var focusPlane: SIMD4<Float>
}

private struct SLArchiveMeshVertexGPU {
    var uv: SIMD4<Float>
}

// MARK: - 2. Shared Metal Device, Background-Compiled Pipelines & Reusable Texture Pools (Main SL Target Only)

private struct SLMetalSendableBox<Value>: @unchecked Sendable {
    let value: Value
}

fileprivate struct SLArchiveCompiledPipelines: @unchecked Sendable {
    let backdropPipeline: MTLRenderPipelineState
    let copyPipeline: MTLRenderPipelineState
    let blurPipeline: MTLRenderPipelineState
    let pagePipeline: MTLRenderPipelineState
    let glassPipeline: MTLRenderPipelineState
    let labelPipeline: MTLRenderPipelineState
    let presentPipeline: MTLRenderPipelineState
    let pocketBackWallPipeline: MTLRenderPipelineState
    let pocketCardPipeline: MTLRenderPipelineState
    let pocketCompositePipeline: MTLRenderPipelineState
}

private final class SLArchivePipelineCompiler: @unchecked Sendable {
    static let shared = SLArchivePipelineCompiler()

    let device: MTLDevice?
    let commandQueue: MTLCommandQueue?
    private let library: MTLLibrary?

    private let lock = NSLock()
    private let group = DispatchGroup()
    private var compileStarted = false
    private var compiled: SLArchiveCompiledPipelines?

    private init() {
        guard let dev = MTLCreateSystemDefaultDevice(),
              let queue = dev.makeCommandQueue(),
              let lib = dev.makeDefaultLibrary() else {
            self.device = nil
            self.commandQueue = nil
            self.library = nil
            return
        }
        self.device = dev
        self.commandQueue = queue
        self.library = lib
    }

    var hasHardwareSupport: Bool {
        device != nil && commandQueue != nil && library != nil
    }

    func kickOffAsyncCompile() {
        guard hasHardwareSupport else { return }
        var shouldStart = false
        lock.lock()
        if !compileStarted {
            compileStarted = true
            shouldStart = true
            group.enter()
        }
        lock.unlock()
        guard shouldStart else { return }

        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let built = Self.buildPipelines(device: self.device, library: self.library)
            self.lock.lock()
            self.compiled = built
            self.lock.unlock()
            self.group.leave()
        }
    }

    func acquirePipelines() -> SLArchiveCompiledPipelines? {
        guard hasHardwareSupport else { return nil }
        lock.lock()
        if let ready = compiled {
            lock.unlock()
            return ready
        }
        let started = compileStarted
        lock.unlock()
        if !started {
            kickOffAsyncCompile()
        }
        group.wait()
        lock.lock()
        let result = compiled
        lock.unlock()
        return result
    }

    private static func buildPipelines(device: MTLDevice?, library: MTLLibrary?) -> SLArchiveCompiledPipelines? {
        guard let dev = device, let lib = library else { return nil }
        func makePipeline(
            vertex: String,
            fragment: String,
            pixelFormat: MTLPixelFormat,
            blending: Bool
        ) -> MTLRenderPipelineState? {
            guard let vfn = lib.makeFunction(name: vertex),
                  let ffn = lib.makeFunction(name: fragment) else {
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

        guard let backdrop = makePipeline(vertex: "slArchive_fullscreenVertex", fragment: "slArchive_backdropFragment", pixelFormat: .rgba16Float, blending: false),
              let copy = makePipeline(vertex: "slArchive_fullscreenVertex", fragment: "slArchive_copyFragment", pixelFormat: .rgba16Float, blending: false),
              let blur = makePipeline(vertex: "slArchive_fullscreenVertex", fragment: "slArchive_blurFragment", pixelFormat: .rgba16Float, blending: false),
              let page = makePipeline(vertex: "slArchive_pageVertex", fragment: "slArchive_pageFragment", pixelFormat: .rgba16Float, blending: true),
              let glass = makePipeline(vertex: "slArchive_glassVertex", fragment: "slArchive_glassFragment", pixelFormat: .rgba16Float, blending: true),
              let label = makePipeline(vertex: "slArchive_fullscreenVertex", fragment: "slArchive_labelFragment", pixelFormat: .rgba16Float, blending: true),
              let present = makePipeline(vertex: "slArchive_fullscreenVertex", fragment: "slArchive_presentFragment", pixelFormat: .bgra8Unorm_srgb, blending: false),
              let pocketBack = makePipeline(vertex: "slArchive_fullscreenVertex", fragment: "slPocket_backWallFragment", pixelFormat: .rgba16Float, blending: false),
              let pocketCard = makePipeline(vertex: "slPocket_cardVertex", fragment: "slPocket_cardFragment", pixelFormat: .rgba16Float, blending: true),
              let pocketComp = makePipeline(vertex: "slArchive_fullscreenVertex", fragment: "slPocket_compositeFragment", pixelFormat: .bgra8Unorm_srgb, blending: false) else {
            return nil
        }

        return SLArchiveCompiledPipelines(
            backdropPipeline: backdrop,
            copyPipeline: copy,
            blurPipeline: blur,
            pagePipeline: page,
            glassPipeline: glass,
            labelPipeline: label,
            presentPipeline: present,
            pocketBackWallPipeline: pocketBack,
            pocketCardPipeline: pocketCard,
            pocketCompositePipeline: pocketComp
        )
    }
}

/// Dedicated serial background queue & zero-copy BGRA uploader keeping CoreGraphics rasterization off `@MainActor`.
private enum SLMetalTextureBaker {
    static let queue = DispatchQueue(label: "com.li2nengnai.sl.metal-texture-baker", qos: .userInitiated)

    static func uploadImageToTexture(_ image: UIImage, device: MTLDevice) -> MTLTexture? {
        guard let cgImage = image.cgImage else { return nil }
        let width = max(1, cgImage.width)
        let height = max(1, cgImage.height)

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm_srgb,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }

        // Fast zero-copy path on arm64 iOS where UIGraphicsImageRenderer natively produces 32-bit BGRA little-endian bitmaps.
        let bpc = cgImage.bitsPerComponent
        let bpp = cgImage.bitsPerPixel
        let byteOrder = cgImage.bitmapInfo.rawValue & CGBitmapInfo.byteOrderMask.rawValue
        let alphaRaw = cgImage.bitmapInfo.rawValue & CGBitmapInfo.alphaInfoMask.rawValue
        let isDirectBGRA = (bpc == 8 && bpp == 32 &&
            byteOrder == CGBitmapInfo.byteOrder32Little.rawValue &&
            (alphaRaw == CGImageAlphaInfo.premultipliedFirst.rawValue || alphaRaw == CGImageAlphaInfo.noneSkipFirst.rawValue))

        if isDirectBGRA,
           let provider = cgImage.dataProvider,
           let cfData = provider.data,
           let basePtr = CFDataGetBytePtr(cfData),
           CFDataGetLength(cfData) >= cgImage.bytesPerRow * height {
            tex.replace(
                region: MTLRegionMake2D(0, 0, width, height),
                mipmapLevel: 0,
                withBytes: basePtr,
                bytesPerRow: cgImage.bytesPerRow
            )
            return tex
        }

        // Safe single-pass conversion fallback (e.g. non-BGRA simulator formats).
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

@MainActor
final class SLArchiveMetalContext {
    static let shared = SLArchiveMetalContext()

    /// Safe to call from `SLApp.init()` before any SwiftUI view mounts; compiles all 10 PSOs on a background worker thread.
    nonisolated static func kickOffBackgroundCompile() {
        SLArchivePipelineCompiler.shared.kickOffAsyncCompile()
    }

    let device: MTLDevice?
    let commandQueue: MTLCommandQueue?

    let frontMeshVerts: MTLBuffer?
    let frontMeshIndices: MTLBuffer?
    let frontMeshIndexCount: Int

    let pageMeshVerts: MTLBuffer?
    let pageMeshIndices: MTLBuffer?
    let pageMeshIndexCount: Int

    let fallback1x1Texture: MTLTexture?

    // Reusable working render-target pools retained across Hall opens/closes and purged on background / memory warning.
    fileprivate let stageWorkingPool = SLArchiveWorkingTextures()
    fileprivate let morphWorkingPool = SLArchiveWorkingTextures()
    fileprivate let pocketLiveWorkingPool = SLPocketWorkingTextures()
    private var memoryObserver: NSObjectProtocol? = nil

    var isAvailable: Bool {
        SLArchivePipelineCompiler.shared.hasHardwareSupport &&
            frontMeshVerts != nil && frontMeshIndices != nil &&
            pageMeshVerts != nil && pageMeshIndices != nil &&
            fallback1x1Texture != nil
    }

    var isPocketAvailable: Bool {
        isAvailable
    }

    fileprivate func acquirePipelines() -> SLArchiveCompiledPipelines? {
        SLArchivePipelineCompiler.shared.acquirePipelines()
    }

    func warmUpIfNeeded() {
        SLArchivePipelineCompiler.shared.kickOffAsyncCompile()
    }

    /// Releases heavy `.rgba16Float` working render targets when app enters background while keeping compact baked glyph/snapshot caches.
    func trimWorkingRenderTargets() {
        stageWorkingPool.release()
        morphWorkingPool.release()
        pocketLiveWorkingPool.release()
    }

    /// Full emergency purge under OS memory pressure.
    func purgeAllCaches() {
        trimWorkingRenderTargets()
        SLArchiveGlyphTextureCache.shared.clear()
        SLPocketCoverTextureCache.shared.clear()
        SLPocketStaticSnapshotCache.shared.clear()
    }

    private init() {
        assert(MemoryLayout<SIMD4<Float>>.alignment == 16)
        assert(MemoryLayout<SLArchiveGlobalUniformsGPU>.stride == 112)
        assert(MemoryLayout<SLArchiveSliceUniformsGPU>.stride == 112)
        assert(MemoryLayout<SLArchivePageUniformsGPU>.stride == 128)
        assert(MemoryLayout<SLArchiveBlurUniformsGPU>.stride == 32)
        assert(MemoryLayout<SLArchiveLabelUniformsGPU>.stride == 80)
        assert(MemoryLayout<SLArchiveMeshVertexGPU>.stride == 16)
        assert(MemoryLayout<SLPocketGlobalUniformsGPU>.stride == 64)
        assert(MemoryLayout<SLPocketCardUniformsGPU>.stride == 80)

        let compiler = SLArchivePipelineCompiler.shared
        compiler.kickOffAsyncCompile()

        guard compiler.hasHardwareSupport,
              let dev = compiler.device,
              let queue = compiler.commandQueue else {
            self.device = nil
            self.commandQueue = nil
            self.frontMeshVerts = nil
            self.frontMeshIndices = nil
            self.frontMeshIndexCount = 0
            self.pageMeshVerts = nil
            self.pageMeshIndices = nil
            self.pageMeshIndexCount = 0
            self.fallback1x1Texture = nil
            return
        }

        self.device = dev
        self.commandQueue = queue

        let front = Self.buildGridMesh(device: dev, cols: 48, rows: 24)
        self.frontMeshVerts = front.verts
        self.frontMeshIndices = front.indices
        self.frontMeshIndexCount = front.indexCount

        let page = Self.buildGridMesh(device: dev, cols: 24, rows: 24)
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

        memoryObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                SLArchiveMetalContext.shared.purgeAllCaches()
            }
        }
    }

    private static func buildGridMesh(
        device: MTLDevice,
        cols: Int,
        rows: Int
    ) -> (verts: MTLBuffer?, indices: MTLBuffer?, indexCount: Int) {
        var verts: [SLArchiveMeshVertexGPU] = []
        verts.reserveCapacity((cols + 1) * (rows + 1))
        for r in 0...rows {
            let v = -1.0 + 2.0 * Float(r) / Float(rows)
            for c in 0...cols {
                let u = -1.0 + 2.0 * Float(c) / Float(cols)
                verts.append(SLArchiveMeshVertexGPU(uv: SIMD4<Float>(u, v, 0, 0)))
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
}

// MARK: - 3. Shared Pre-Rendered Crisp Glyph Texture Cache (Shared Across Morph & Stage + Background Pre-Bake)

private struct SLArchiveAtlasRowSpec: Equatable, Sendable {
    let index: Int
    let code: String
    let title: String
    let route: String
    let icon: String
    let shortBadge: String
    let heroNumber: String
    let heroUnit: String
    let floatingCaption: String
    let metricSummary: String
    let detailLine: String
    let highlight0: String
    let highlight1: String
    let highlight2: String

    init(item: SLGlassArchiveItem) {
        self.index = item.index
        self.code = item.code
        self.title = item.title
        self.route = item.route
        self.icon = item.icon
        self.shortBadge = item.shortBadge
        self.heroNumber = item.heroNumber
        self.heroUnit = item.heroUnit
        self.floatingCaption = item.floatingCaption
        self.metricSummary = item.metricSummary
        self.detailLine = item.detailLine
        self.highlight0 = item.inspectHighlights.first ?? item.shortBadge
        self.highlight1 = item.inspectHighlights.dropFirst(1).first ?? item.shortBadge
        self.highlight2 = item.inspectHighlights.dropFirst(2).first ?? item.shortBadge
    }
}

@MainActor
final class SLArchiveGlyphTextureCache {
    static let shared = SLArchiveGlyphTextureCache()

    private var lastLabelKey: String = ""
    private var cachedLabelTexture: MTLTexture?

    private var lastButtonKey: String = ""
    private var cachedButtonTexture: MTLTexture?
    private var archivePrint: MTLTexture?
    private var printedRowSpecs: [SLArchiveAtlasRowSpec] = []
    private var atlasPrebakeInFlight = false

    fileprivate static func makeLabelKey(row: SLArchiveAtlasRowSpec, widthPt: CGFloat, scale: CGFloat) -> String {
        "\(row.index)|\(row.title)|\(row.heroNumber)|\(row.heroUnit)|\(row.floatingCaption)|\(Int(widthPt.rounded()))@\(Int(scale.rounded()))"
    }

    func prebakeAsync(device: MTLDevice, items: [SLGlassArchiveItem], focalIndex: Int, scale: CGFloat) async {
        guard !items.isEmpty else { return }
        let rows = items.map(SLArchiveAtlasRowSpec.init)
        let clampedFocus = min(max(0, focalIndex), rows.count - 1)
        let focalRow = rows[clampedFocus]
        let labelSize = CGSize(width: 256, height: 256 * SLGlassArchiveProjection.labelHeightRatio)
        let labelKey = Self.makeLabelKey(row: focalRow, widthPt: labelSize.width, scale: scale)

        let needAtlas = (archivePrint == nil || printedRowSpecs != rows) && !atlasPrebakeInFlight
        let needLabel = (cachedLabelTexture == nil || lastLabelKey != labelKey)
        guard needAtlas || needLabel else { return }

        if needAtlas { atlasPrebakeInFlight = true }
        let devBox = SLMetalSendableBox(value: device)

        let baked = await withCheckedContinuation { (cont: CheckedContinuation<SLMetalSendableBox<(MTLTexture?, MTLTexture?)>, Never>) in
            SLMetalTextureBaker.queue.async {
                var outAtlas: MTLTexture? = nil
                var outLabel: MTLTexture? = nil
                if needAtlas {
                    let img = Self.renderAtlasUIImage(rows: rows)
                    outAtlas = SLMetalTextureBaker.uploadImageToTexture(img, device: devBox.value)
                }
                if needLabel {
                    let img = Self.renderLabelUIImage(row: focalRow, sizePt: labelSize, scale: scale)
                    outLabel = SLMetalTextureBaker.uploadImageToTexture(img, device: devBox.value)
                }
                cont.resume(returning: SLMetalSendableBox(value: (outAtlas, outLabel)))
            }
        }

        if needAtlas { atlasPrebakeInFlight = false }
        if let atlasTex = baked.value.0 {
            archivePrint = atlasTex
            printedRowSpecs = rows
        }
        if let labelTex = baked.value.1 {
            cachedLabelTexture = labelTex
            lastLabelKey = labelKey
        }
    }

    // Each row holds a spine on the left and three 56 pt page headers on the right.
    func printAtlas(device: MTLDevice, items: [SLGlassArchiveItem]) -> MTLTexture? {
        let rows = items.map(SLArchiveAtlasRowSpec.init)
        if let archivePrint, printedRowSpecs == rows { return archivePrint }
        let image = Self.renderAtlasUIImage(rows: rows)
        archivePrint = SLMetalTextureBaker.uploadImageToTexture(image, device: device)
        printedRowSpecs = rows
        return archivePrint
    }

    func labelTexture(
        device: MTLDevice,
        item: SLGlassArchiveItem,
        sizePt: CGSize,
        scale: CGFloat
    ) -> MTLTexture? {
        let row = SLArchiveAtlasRowSpec(item: item)
        let key = Self.makeLabelKey(row: row, widthPt: sizePt.width, scale: scale)
        if key == lastLabelKey, let cachedLabelTexture {
            return cachedLabelTexture
        }
        let uiImage = Self.renderLabelUIImage(row: row, sizePt: sizePt, scale: scale)
        let texture = SLMetalTextureBaker.uploadImageToTexture(uiImage, device: device)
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
        let key = "\(title)|\(icon)|\(Int(sizePt.width.rounded()))x\(Int(sizePt.height.rounded()))@\(Int(scale.rounded()))"
        if key == lastButtonKey, let cachedButtonTexture {
            return cachedButtonTexture
        }

        let inkUI = UIColor(red: 248.0 / 255.0, green: 248.0 / 255.0, blue: 246.0 / 255.0, alpha: 1.0)
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(1.0, scale)
        format.opaque = false
        format.preferredRange = .standard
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

        let texture = SLMetalTextureBaker.uploadImageToTexture(uiImage, device: device)
        lastButtonKey = key
        cachedButtonTexture = texture
        return texture
    }

    func clear() {
        archivePrint = nil
        printedRowSpecs.removeAll()
        lastLabelKey = ""
        cachedLabelTexture = nil
        lastButtonKey = ""
        cachedButtonTexture = nil
    }

    private nonisolated static func renderAtlasUIImage(rows: [SLArchiveAtlasRowSpec]) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        format.preferredRange = .standard
        let size = CGSize(width: 304, height: 178 * CGFloat(max(1, rows.count)))
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let line = NSMutableParagraphStyle()
            line.lineBreakMode = .byTruncatingTail
            func ink(_ value: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ font: UIFont, _ alpha: CGFloat = 1) {
                (value as NSString).draw(
                    in: CGRect(x: x, y: y, width: width, height: ceil(font.lineHeight) + 1),
                    withAttributes: [.font: font, .foregroundColor: UIColor.white.withAlphaComponent(alpha),
                                     .paragraphStyle: line]
                )
            }
            let config = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
            for row in rows {
                cg.saveGState()
                cg.translateBy(x: 0, y: 178 * CGFloat(row.index))
                let symbol = UIImage(systemName: row.icon, withConfiguration: config)
                let mark = symbol?.withTintColor(.white, renderingMode: .alwaysOriginal)
                mark?.draw(in: CGRect(x: 12, y: 99, width: 15, height: 15))
                ink(row.code, 30, 100, 23, .monospacedDigitSystemFont(ofSize: 12, weight: .medium))
                let spine = row.route == "/knowledge/map" ? "图谱" : String(row.title.prefix(2))
                ink(spine, 12, 131, 42, .systemFont(ofSize: 15, weight: .semibold))
                ink(row.shortBadge, 13, 150, 111, .systemFont(ofSize: 8, weight: .medium), 0.85)
                ink(row.heroNumber, 55, 97, 74, .monospacedDigitSystemFont(ofSize: 14, weight: .medium))
                ink(row.heroUnit, 56, 114, 76, .systemFont(ofSize: 8, weight: .medium), 0.82)
                cg.setFillColor(UIColor.white.withAlphaComponent(0.38).cgColor)
                cg.fill(CGRect(x: 13, y: 124, width: 34, height: 0.8))

                let headings = [row.title, row.shortBadge, row.code]
                let captions = [row.floatingCaption, row.metricSummary, row.detailLine]
                let details = [row.highlight0, row.highlight1, row.highlight2]
                for tier in 0..<3 {
                    let x: CGFloat = 152
                    let y = CGFloat(tier * 56)
                    ink(headings[tier], x + 9, y + 5, 110, .systemFont(ofSize: 11, weight: .semibold))
                    ink(String(format: "%02d", tier + 1), x + 128, y + 6, 18,
                        .monospacedSystemFont(ofSize: 9, weight: .medium), 0.82)
                    cg.setFillColor(UIColor.white.withAlphaComponent(0.55).cgColor)
                    cg.fill(CGRect(x: x + 9, y: y + 21, width: 134, height: 0.85))
                    ink(captions[tier], x + 9, y + 25, 134, .systemFont(ofSize: 8.5, weight: .medium), 0.86)
                    ink(details[tier], x + 9, y + 38, 134, .systemFont(ofSize: 8, weight: .regular), 0.65)
                }
                cg.restoreGState()
            }
        }
    }

    private nonisolated static func renderLabelUIImage(
        row: SLArchiveAtlasRowSpec,
        sizePt: CGSize,
        scale: CGFloat
    ) -> UIImage {
        let inkUI = UIColor.white
        let secondaryUI = inkUI.withAlphaComponent(0.92)

        let format = UIGraphicsImageRendererFormat()
        format.scale = max(1.0, scale)
        format.opaque = false
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: sizePt, format: format)
        return renderer.image { ctx in
            let w = sizePt.width
            let h = sizePt.height
            let inset = w * 0.087
            let available = w - 2 * inset
            ctx.cgContext.setShadow(offset: CGSize(width: 0, height: 0.8), blur: 2, color: UIColor.black.withAlphaComponent(0.38).cgColor)

            func fit(_ text: NSString, font: UIFont, width: CGFloat) -> UIFont {
                let measured = text.size(withAttributes: [.font: font]).width
                return font.withSize(font.pointSize * min(1, width / max(1, measured)))
            }

            let title = row.title as NSString
            let titleFont = UIFont.systemFont(ofSize: w * 0.081, weight: .medium)
            title.draw(at: CGPoint(x: inset, y: w * 0.071), withAttributes: [
                .font: titleFont, .foregroundColor: inkUI
            ])
            let config = UIImage.SymbolConfiguration(pointSize: w * 0.063, weight: .medium)
            if let symbol = UIImage(systemName: "arrow.right", withConfiguration: config) {
                symbol.withTintColor(secondaryUI, renderingMode: .alwaysOriginal)
                    .draw(at: CGPoint(x: w - inset - symbol.size.width, y: w * 0.085))
            }

            let unit = row.heroUnit as NSString
            let unitFont = UIFont.systemFont(ofSize: 0.067 * w, weight: .medium)
            let unitWidth = unit.size(withAttributes: [.font: unitFont]).width
            let number = row.heroNumber as NSString
            let digits = UIFont.monospacedDigitSystemFont(ofSize: w * 0.156, weight: .light)
            let font = fit(number, font: digits, width: available - unitWidth - w * 0.17)
            let span = number.size(withAttributes: [.font: font]).width
            let baseline = h * 0.80
            number.draw(at: CGPoint(x: inset, y: baseline - font.ascender),
                        withAttributes: [.font: font, .foregroundColor: inkUI])
            unit.draw(at: CGPoint(x: inset + span + w * 0.028, y: baseline - unitFont.ascender),
                      withAttributes: [.font: unitFont, .foregroundColor: secondaryUI])

            let caption = row.floatingCaption as NSString
            let small = UIFont.systemFont(ofSize: w * 0.061, weight: .medium)
            let captionFont = fit(caption, font: small, width: available)
            caption.draw(at: CGPoint(x: inset, y: w * 0.196),
                         withAttributes: [.font: captionFont, .foregroundColor: inkUI.withAlphaComponent(0.78)])
        }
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

    func ensureAllocated(device: MTLDevice, widthPx: Int, heightPx: Int) -> Bool {
        let w = max(16, widthPx)
        let h = max(16, heightPx)
        if w == self.widthPx && h == self.heightPx && colorA != nil && colorB != nil && blurTemp != nil && blurOut != nil {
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
              let bt = makeTex(sw, sh),
              let bo = makeTex(sw, sh) else {
            return false
        }
        self.widthPx = w
        self.heightPx = h
        self.colorA = a
        self.colorB = b
        self.blurTemp = bt
        self.blurOut = bo
        return true
    }

    func release() {
        widthPx = 0
        heightPx = 0
        colorA = nil
        colorB = nil
        blurTemp = nil
        blurOut = nil
    }
}

// MARK: - 5. Unified Render Payload & Core Multi-Pass Metal Renderer (Shared by R3 Morph & R4 Stage)

struct SLArchiveRenderFrame {
    let items: [SLGlassArchiveItem]
    let continuousQ: Double
    let inspectProgress: Double
    let pageProgress: SIMD3<Double>
    let browsePageSettle: Double
    let showFloatingLabel: Bool
    let lowPower: Bool
    let stageRectInViewport: CGRect
    let totalViewportSize: CGSize
    let scale: CGFloat
    let morph: SLStudyLaunchMorphState?
    let morphButtonTitle: String
    let morphButtonIcon: String
    let useAtomicTransaction: Bool
    let onFramePresented: (@MainActor () -> Void)?
}

@MainActor
private final class SLArchiveCoreDrawer {
    enum PoolRole {
        case stage
        case morph
    }

    private let poolRole: PoolRole
    private let inFlightSemaphore = DispatchSemaphore(value: 3)

    init(poolRole: PoolRole) {
        self.poolRole = poolRole
    }

    private var working: SLArchiveWorkingTextures {
        let ctx = SLArchiveMetalContext.shared
        switch poolRole {
        case .stage: return ctx.stageWorkingPool
        case .morph: return ctx.morphWorkingPool
        }
    }

    private var glyphCache: SLArchiveGlyphTextureCache {
        SLArchiveGlyphTextureCache.shared
    }

    func releaseMorphOnlyIfNeeded() {
        if poolRole == .morph {
            // Retain stageWorkingPool & shared glyphCache across opens; trim full-screen morph pool on backgrounding.
        }
    }

    func draw(in mtkView: MTKView, frame: SLArchiveRenderFrame) {
        let ctx = SLArchiveMetalContext.shared
        guard ctx.isAvailable,
              let device = ctx.device,
              let queue = ctx.commandQueue,
              let pipes = ctx.acquirePipelines(),
              let frontVerts = ctx.frontMeshVerts,
              let frontIdx = ctx.frontMeshIndices,
              let pageVerts = ctx.pageMeshVerts,
              let pageIdx = ctx.pageMeshIndices,
              let fallbackTex = ctx.fallback1x1Texture else {
            return
        }
        let backdropPipe = pipes.backdropPipeline
        let copyPipe = pipes.copyPipeline
        let blurPipe = pipes.blurPipeline
        let pagePipe = pipes.pagePipeline
        let glassPipe = pipes.glassPipeline
        let labelPipe = pipes.labelPipeline
        let presentPipe = pipes.presentPipeline

        let drawableW = Int(mtkView.drawableSize.width)
        let drawableH = Int(mtkView.drawableSize.height)
        guard drawableW >= 16, drawableH >= 16, !frame.items.isEmpty else { return }

        let deadline: DispatchTime = frame.useAtomicTransaction ? .now() + .milliseconds(25) : .now()
        guard inFlightSemaphore.wait(timeout: deadline) == .success else { return }

        guard working.ensureAllocated(device: device, widthPx: drawableW, heightPx: drawableH),
              let colorA = working.colorA,
              let colorB = working.colorB,
              let blurTemp = working.blurTemp,
              let blurOut = working.blurOut,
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

        let clampedFocusIdx = min(max(0, Int(frame.continuousQ.rounded())), frame.items.count - 1)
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

        let source = SLGlassArchiveProjection.lightSource
        let focalLightLin = SLArchiveOpticalPalette.linearLightRGB(source)
        let focalDarkLin = SLArchiveOpticalPalette.linearDarkRGB(source)

        let focalPose = poses[clampedFocusIdx]
        let morph = frame.morph
        let backdropAlpha: Float = morph.map { Float($0.backdropAlpha) } ?? 1.0
        let focalScreenPt: SIMD2<Float> = {
            if let morph {
                return SIMD2<Float>(Float(morph.center.x), Float(morph.center.y))
            }
            let centerX = stageW * SLGlassArchiveProjection.lightAnchor
            return SIMD2<Float>(Float(stageOrigin.x + centerX + inspectFit.shift.width),
                                Float(stageOrigin.y + focalPose.centerY + inspectFit.shift.height))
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
            focalLightColor: SIMD4<Float>(focalLightLin, 1.0),
            focalDarkColor: SIMD4<Float>(focalDarkLin.x, focalDarkLin.y, focalDarkLin.z, 1.0),
            focalCenterAndRad: SIMD4<Float>(focalScreenPt.x, focalScreenPt.y, Float(stageW * 0.22), Float(stageH * 0.41))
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

        // Atlas rows stay bound to module IDs, including when the outermost pane wraps.
        let viewport = CGSize(width: totalW, height: totalH)
        let atlas = glyphCache.printAtlas(device: device, items: frame.items) ?? fallbackTex
        let sorted = poses.sorted { $0.zIndex < $1.zIndex }
        let slices = sorted.compactMap { pose -> SLArchiveSliceUniformsGPU? in
            let isFocus = pose.index == clampedFocusIdx
            let opacity = Float(pose.visibility) * (isFocus ? 1 : Float(morph?.neighborOpacity ?? 1))
            guard opacity > 0.001 else { return nil }
            return makeSliceUniforms(
                pose: pose, isMorphFocal: isFocus,
                focalPose: focalPose, morph: morph, sliceAlpha: opacity,
                stageOrigin: stageOrigin, totalViewport: viewport
            )
        }

        func drawGlass(into target: MTLTexture, behind: MTLTexture, blurred: MTLTexture, rear: Bool) {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target
            pass.colorAttachments[0].loadAction = .load
            pass.colorAttachments[0].storeAction = .store
            guard let enc = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
            defer { enc.endEncoding() }
            enc.setRenderPipelineState(glassPipe)
            enc.setVertexBuffer(frontVerts, offset: 0, index: 0)
            enc.setVertexBytes(&globalUniforms, length: MemoryLayout<SLArchiveGlobalUniformsGPU>.stride, index: 1)
            enc.setFragmentBytes(&globalUniforms, length: MemoryLayout<SLArchiveGlobalUniformsGPU>.stride, index: 0)
            enc.setFragmentTexture(behind, index: 0)
            enc.setFragmentTexture(blurred, index: 1)
            enc.setFragmentTexture(atlas, index: 2)
            for var slice in slices {
                slice.depthAndPass.y = rear ? 0 : 1
                slice.depthAndPass.w = 1 / Float(frame.items.count)
                enc.setVertexBytes(&slice, length: MemoryLayout<SLArchiveSliceUniformsGPU>.stride, index: 2)
                enc.setFragmentBytes(&slice, length: MemoryLayout<SLArchiveSliceUniformsGPU>.stride, index: 1)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: ctx.frontMeshIndexCount,
                                          indexType: .uint16, indexBuffer: frontIdx, indexBufferOffset: 0)
            }

            let paperOpacity = morph.map {
                SLStudyLaunchGeometry.smoothstep(edge0: 0.62, edge1: 0.8, x: $0.progress)
            } ?? 1
            guard rear, paperOpacity > 0.001 else { return }
            enc.setRenderPipelineState(pagePipe)
            enc.setFragmentTexture(atlas, index: 0)
            enc.setVertexBuffer(pageVerts, offset: 0, index: 0)
            for pose in sorted where pose.focusWeight > 0.001 {
                let reveal = Float(pose.focusWeight * paperOpacity)
                let pages = SLGlassArchiveProjection.innerPageSpecs(
                    scaleB: pose.scaleB, browseSettle: 0.70 + 0.30 * frame.browsePageSettle,
                    pageProgress: frame.pageProgress
                )
                for page in pages {
                    var paper = makePageUniforms(
                        pose: pose, spec: page, module: source, alpha: reveal, rows: frame.items.count,
                        stageOrigin: stageOrigin, totalViewport: viewport, morph: morph
                    )
                    enc.setVertexBytes(&paper, length: MemoryLayout<SLArchivePageUniformsGPU>.stride, index: 2)
                    enc.setFragmentBytes(&paper, length: MemoryLayout<SLArchivePageUniformsGPU>.stride, index: 0)
                    enc.drawIndexedPrimitives(type: .triangle, indexCount: ctx.pageMeshIndexCount,
                                              indexType: .uint16, indexBuffer: pageIdx, indexBufferOffset: 0)
                }
            }
        }

        drawGlass(into: colorA, behind: fallbackTex, blurred: fallbackTex, rear: true)
        let blurScale = Float(blurOut.width) / Float(totalW)
        let frost = !frame.lowPower && (morph?.curvatureWeight ?? 1) > 0.05
        if frost {
            encodeCopyPass(commandBuffer: commandBuffer, src: colorA, dst: blurOut, copyPipeline: copyPipe)
            encodeSeparableBlur(commandBuffer: commandBuffer, srcDst: blurOut, scratch: blurTemp,
                                blurPipeline: blurPipe, sigmaPt: 1.7, pxPerPt: blurScale, gain: 1)
        }
        encodeCopyPass(commandBuffer: commandBuffer, src: colorA, dst: colorB, copyPipeline: copyPipe)
        drawGlass(into: colorB, behind: colorA, blurred: frost ? blurOut : colorA, rear: false)
        var currentSrc = colorB
        var currentDst = colorA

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
                    accentLinear: SIMD4<Float>(focalLightLin, 0),
                    focusPlane: .zero
                )
                encodeLabelPass(commandBuffer: commandBuffer, target: currentSrc, behind: fallbackTex, blurred: fallbackTex, glyph: btnTex, uniforms: &btnU, pipeline: labelPipe)
            }
        }

        let labelCardOpacity = Float(morph?.labelOpacity ?? 1)
        if frame.showFloatingLabel && labelCardOpacity > 0.01 {
            let labelRectInStage = SLGlassArchiveProjection.floatingLabelRect(
                stageWidth: stageW,
                stageHeight: stageH,
                inspectProgress: frame.inspectProgress
            )
            let labelRectFull = labelRectInStage.offsetBy(dx: stageOrigin.x, dy: stageOrigin.y)

            encodeCopyPass(commandBuffer: commandBuffer, src: currentSrc, dst: blurOut, copyPipeline: copyPipe)
            encodeSeparableBlur(commandBuffer: commandBuffer, srcDst: blurOut, scratch: blurTemp,
                                blurPipeline: blurPipe, sigmaPt: frame.lowPower ? 3.8 : 7.4,
                                pxPerPt: blurScale, gain: 1)
            // The glass remains on screen through a swipe. Only the ink crosses zero at the midpoint.
            let ink = SLStudyLaunchGeometry.smoothstep(edge0: 0.0, edge1: 0.095,
                                                       x: CGFloat(0.5 - abs(frame.continuousQ - Double(clampedFocusIdx))))
            let displayedItem = frame.items[clampedFocusIdx]
            let glyphTex = glyphCache.labelTexture(
                device: device,
                item: displayedItem,
                sizePt: CGSize(width: 256, height: 256 * SLGlassArchiveProjection.labelHeightRatio),
                scale: scale
            ) ?? fallbackTex

            let cornerR = 0.13 * Float(labelRectInStage.width)
            var labelU = SLArchiveLabelUniformsGPU(
                rectPt: SIMD4<Float>(Float(labelRectFull.midX), Float(labelRectFull.midY), Float(labelRectFull.width * 0.5), Float(labelRectFull.height * 0.5)),
                style: SIMD4<Float>(cornerR, labelCardOpacity, Float(ink), 0.12),
                viewportAndFlags: SIMD4<Float>(Float(totalW), Float(totalH), Float(scale), 0.0),
                accentLinear: SIMD4<Float>(focalLightLin, 2.6),
                focusPlane: SIMD4<Float>(focalScreenPt.x, Float(stageW), Float(frame.inspectProgress), Float(stageOrigin.x))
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

        if frame.useAtomicTransaction, let metalLayer = mtkView.layer as? CAMetalLayer {
            metalLayer.presentsWithTransaction = true
            commandBuffer.commit()
            commandBuffer.waitUntilScheduled()
            drawable.present()
            if let onPresented = frame.onFramePresented {
                DispatchQueue.main.async { onPresented() }
            }
        } else {
            if let metalLayer = mtkView.layer as? CAMetalLayer {
                metalLayer.presentsWithTransaction = false
            }
            commandBuffer.present(drawable)
            commandBuffer.commit()
        }
    }

    private func makeSliceUniforms(
        pose: SLGlassArchiveProjection.SlicePose,
        isMorphFocal: Bool,
        focalPose: SLGlassArchiveProjection.SlicePose,
        morph: SLStudyLaunchMorphState?,
        sliceAlpha: Float,
        stageOrigin: CGPoint,
        totalViewport: CGSize
    ) -> SLArchiveSliceUniformsGPU {
        let focusW = Float(pose.focusWeight)
        let sigmaA = SLArchiveOpticalPalette.absorptionSigmaA(for: SLGlassArchiveProjection.lightSource, focusWeight: focusW)

        let distance = Float(pose.absDistance)
        let near = max(0, 1 - abs(distance - 1))
        let far = max(0, 1 - abs(distance - 2))
        let spillGain = 0.23 * near + 0.075 * far
        let distSign: Float = pose.signedDistance < 0 ? -1 : 1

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
            depthAndPass: SIMD4<Float>(Float(pose.absDistance), 1, Float(pose.index), 0),
            originAndViewport: SIMD4<Float>(Float(stageOrigin.x), Float(stageOrigin.y), Float(totalViewport.width), Float(totalViewport.height))
        )
    }

    private func makePageUniforms(
        pose: SLGlassArchiveProjection.SlicePose,
        spec: SLGlassArchiveProjection.InnerPageSpec,
        module: SLStudyModuleKind,
        alpha: Float,
        rows: Int,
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

        let atlasHeight = Float(rows * 178)
        let rowOrigin = Float(pose.index * 178 + spec.tier * 56)
        return SLArchivePageUniformsGPU(
            centerAndScale: SIMD4<Float>(cx, cy, cz, Float(pose.focalLength)),
            sizeAndAngles: SIMD4<Float>(Float(spec.width * 0.5), Float(spec.height * 0.5), yawRad, pitchRad),
            printRegion: SIMD4<Float>(0.5, rowOrigin / atlasHeight, 0.5, 56 / atlasHeight),
            pageTransform: SIMD4<Float>(Float(liftPt), Float(spec.shiftXPt), Float(spec.localYawDegrees * .pi / 180.0), Float(spec.rollDegrees * .pi / 180.0)),
            pageBendAndDepth: SIMD4<Float>(Float(spec.tipBendPt), Float(spec.localZOffsetPt), Float(8.0 * pose.scaleB), Float(-pocketHalfH + 4.0 * pose.scaleB)),
            lightColor: SIMD4<Float>(lightLin, alpha * (0.90 - 0.045 * Float(spec.tier))),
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
        pass.colorAttachments[0].loadAction = uniforms.viewportAndFlags.w > 0.5 ? .load : .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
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
    let showFloatingLabel: Bool
    let isRenderingActive: Bool
    let lowPower: Bool
    let gestureEnabled: Bool
    let onPanBegan: () -> Void
    let onPanChanged: (CGFloat, CGFloat) -> Void
    let onPanEnded: (CGFloat) -> Void
    let onTap: (CGPoint) -> Void

    private func needsDraw(since previous: SLArchiveMetalStageView) -> Bool {
        guard previous.isRenderingActive, previous.committedIndex == committedIndex,
              previous.items.indices.contains(committedIndex), items.indices.contains(committedIndex) else { return true }
        let old = previous.items[committedIndex]
        let new = items[committedIndex]
        return continuousQ != previous.continuousQ || inspectProgress != previous.inspectProgress ||
            pageProgress != previous.pageProgress || browsePageSettle != previous.browsePageSettle ||
            showFloatingLabel != previous.showFloatingLabel ||
            lowPower != previous.lowPower || old.heroNumber != new.heroNumber || old.heroUnit != new.heroUnit ||
            old.floatingCaption != new.floatingCaption || old.title != new.title || old.code != new.code
    }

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
        let previous = context.coordinator.parent
        context.coordinator.parent = self
        uiView.isUserInteractionEnabled = gestureEnabled
        context.coordinator.panRecognizer?.isEnabled = gestureEnabled
        context.coordinator.tapRecognizer?.isEnabled = gestureEnabled

        if isRenderingActive && (!context.coordinator.hasDrawn || needsDraw(since: previous)) {
            uiView.draw()
        }
    }

    static func dismantleUIView(_ uiView: MTKView, coordinator: Coordinator) {
        uiView.delegate = nil
    }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate, UIGestureRecognizerDelegate {
        var parent: SLArchiveMetalStageView
        fileprivate let drawer = SLArchiveCoreDrawer(poolRole: .stage)
        weak var panRecognizer: SLHorizontalAxisPanGestureRecognizer?
        weak var tapRecognizer: UITapGestureRecognizer?
        var hasDrawn = false

        init(parent: SLArchiveMetalStageView) {
            self.parent = parent
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            guard parent.isRenderingActive, size.width >= 16, size.height >= 16 else { return }
            view.draw()
        }

        func draw(in view: MTKView) {
            guard parent.isRenderingActive else { return }
            let size = view.bounds.size
            guard size.width >= 16, size.height >= 16 else { return }
            hasDrawn = true
            let frame = SLArchiveRenderFrame(
                items: parent.items,
                continuousQ: parent.continuousQ,
                inspectProgress: parent.inspectProgress,
                pageProgress: parent.pageProgress,
                browsePageSettle: parent.browsePageSettle,
                showFloatingLabel: parent.showFloatingLabel,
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
                parent.onPanEnded(recognizer.state == .ended ? velocity.x : 0)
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
    let onPresented: @MainActor () -> Void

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
        coordinator.drawer.releaseMorphOnlyIfNeeded()
    }

    @MainActor
    final class Coordinator: NSObject, MTKViewDelegate {
        var parent: SLArchiveMorphMetalView
        fileprivate let drawer = SLArchiveCoreDrawer(poolRole: .morph)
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
                inspectProgress: 0.0,
                pageProgress: SIMD3<Double>(0, 0, 0),
                browsePageSettle: Double(parent.morphState.curvatureWeight),
                showFloatingLabel: parent.morphState.labelOpacity > 0.01,
                lowPower: parent.lowPower,
                stageRectInViewport: parent.stageRectInRoot,
                totalViewportSize: size,
                scale: view.contentScaleFactor,
                morph: parent.morphState,
                morphButtonTitle: parent.buttonTitle,
                morphButtonIcon: parent.buttonIcon,
                useAtomicTransaction: parent.isFirstHandoffFrame,
                onFramePresented: parent.isFirstHandoffFrame ? parent.onPresented : nil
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
    let liftProgress: CGFloat
    let zOrder: Double
    var opacity: CGFloat = 1.0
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
            lhs.liftProgress == rhs.liftProgress &&
            lhs.zOrder == rhs.zOrder &&
            lhs.opacity == rhs.opacity &&
            (lhs.diagnosticSplitColors == nil) == (rhs.diagnosticSplitColors == nil)
    }
}

struct SLPocketRenderFrame: Equatable {
    let subjectID: Int
    let appearance: SLPocketAppearance
    let canvasSizePt: CGSize
    let pocketWidthPt: CGFloat
    let pocketBottomCenterPt: CGPoint
    let tone: SLNotePocketTone
    let cards: [SLPocketRenderCardInput]
    let fanProgress: CGFloat
    let scale: CGFloat
    let lowPower: Bool

    @MainActor
    static func makeCollapsedHallFrame(
        group: SLNotePocketGroup,
        slotWidth: CGFloat,
        displayScale: CGFloat,
        lowPower: Bool
    ) -> SLPocketRenderFrame {
        let scale = min(1.0, slotWidth / SLNotePocketGeometry.referenceCanvasWidth)
        let bleedX = SLNotePocketGeometry.horizontalBleedAt276 * scale
        let renderW = slotWidth + 2.0 * bleedX
        let pocketW = SLNotePocketGeometry.referencePocketWidth * scale
        let collapsedH = SLNotePocketGeometry.referenceCollapsedHeight * scale
        let bottomPad: CGFloat = 10.0 * scale
        let pocketBottomCenter = CGPoint(x: renderW * 0.5, y: collapsedH - bottomPad)
        let tempController = SLNotePocketController()
        tempController.syncArticles(group.previewArticles, reduceMotion: true)
        let cards = tempController.buildRenderCards(articles: group.previewArticles, pocketWidthPt: pocketW)
        return SLPocketRenderFrame(
            subjectID: group.subjectID,
            appearance: .archiveHall,
            canvasSizePt: CGSize(width: renderW, height: collapsedH),
            pocketWidthPt: pocketW,
            pocketBottomCenterPt: pocketBottomCenter,
            tone: group.tone,
            cards: cards,
            fanProgress: 0.0,
            scale: displayScale,
            lowPower: lowPower
        )
    }
}

@MainActor
private final class SLPocketWorkingTextures {
    private(set) var widthPx: Int = 0
    private(set) var heightPx: Int = 0

    var cardsFull: MTLTexture?
    var seam: MTLTexture?
    var bodyField: MTLTexture?
    var bodyScratch: MTLTexture?
    var lipField: MTLTexture?
    var lipScratch: MTLTexture?

    func ensureAllocated(device: MTLDevice, widthPx: Int, heightPx: Int) -> Bool {
        let w = max(32, widthPx)
        let h = max(32, heightPx)
        if w == self.widthPx && h == self.heightPx &&
            cardsFull != nil && seam != nil &&
            bodyField != nil && bodyScratch != nil && lipField != nil && lipScratch != nil {
            return true
        }
        func makeTex(_ tw: Int, _ th: Int) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: max(16, tw), height: max(16, th), mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            return device.makeTexture(descriptor: d)
        }
        guard let cf = makeTex(w, h),
              let a24 = makeTex(w / 2, h / 2),
              let a8 = makeTex(w / 4, h / 4), let b8 = makeTex(w / 4, h / 4),
              let a19 = makeTex(w / 8, h / 8), let b19 = makeTex(w / 8, h / 8) else {
            return false
        }
        self.widthPx = w
        self.heightPx = h
        self.cardsFull = cf
        self.seam = a24
        self.bodyField = a8
        self.bodyScratch = b8
        self.lipField = a19
        self.lipScratch = b19
        return true
    }

    func release() {
        widthPx = 0
        heightPx = 0
        cardsFull = nil
        seam = nil
        bodyField = nil; bodyScratch = nil
        lipField = nil; lipScratch = nil
    }
}

private struct SLPocketCoverBakeSpec: Hashable, Sendable {
    let key: String
    let articleID: Int
    let subjectID: Int
    let title: String
    let indexBadge: String
    let widthPt: CGFloat
    let heightPt: CGFloat
    let scale: CGFloat
}

/// Caches real note cover `MTLTexture`s per `(articleID, subjectID, title, size, scale)` so dragging/fanning updates matrices only.
@MainActor
final class SLPocketCoverTextureCache {
    static let shared = SLPocketCoverTextureCache()
    private var textures: [String: MTLTexture] = [:]

    fileprivate static func makeKey(card: SLPocketRenderCardInput, scale: CGFloat) -> String {
        let diagTag: String = {
            guard let pair = card.diagnosticSplitColors else { return "art" }
            var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
            var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
            pair.0.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
            pair.1.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
            return String(format: "diag:%.2f,%.2f,%.2f|%.2f,%.2f,%.2f", r1, g1, b1, r2, g2, b2)
        }()
        return "\(card.articleID)|\(card.subjectID)|\(card.title.hashValue)|\(card.indexBadge)|\(Int(card.widthPt.rounded()))x\(Int(card.heightPt.rounded()))@\(Int(scale.rounded()))|\(diagTag)"
    }

    func ensureCoversBakedAsync(device: MTLDevice, cards: [SLPocketRenderCardInput], scale: CGFloat) async {
        let safeScale = max(1.0, scale)
        var missing: [SLPocketCoverBakeSpec] = []
        for card in cards where card.diagnosticSplitColors == nil {
            let key = Self.makeKey(card: card, scale: safeScale)
            if textures[key] == nil && !missing.contains(where: { $0.key == key }) {
                missing.append(
                    SLPocketCoverBakeSpec(
                        key: key,
                        articleID: card.articleID,
                        subjectID: card.subjectID,
                        title: card.title,
                        indexBadge: card.indexBadge,
                        widthPt: max(60, card.widthPt),
                        heightPt: max(48, card.heightPt),
                        scale: safeScale
                    )
                )
            }
        }
        guard !missing.isEmpty else { return }

        let specsToBake = missing
        let devBox = SLMetalSendableBox(value: device)
        let batch = await withCheckedContinuation { (cont: CheckedContinuation<SLMetalSendableBox<[(String, MTLTexture)]>, Never>) in
            SLMetalTextureBaker.queue.async {
                var produced: [(String, MTLTexture)] = []
                produced.reserveCapacity(specsToBake.count)
                for spec in specsToBake {
                    let img = SLNoteCoverRenderer.renderUIImage(
                        articleID: spec.articleID,
                        subjectID: spec.subjectID,
                        title: spec.title,
                        indexBadge: spec.indexBadge,
                        sizePt: CGSize(width: spec.widthPt, height: spec.heightPt),
                        scale: spec.scale,
                        diagnosticSplitColors: nil
                    )
                    if let tex = SLMetalTextureBaker.uploadImageToTexture(img, device: devBox.value) {
                        produced.append((spec.key, tex))
                    }
                }
                cont.resume(returning: SLMetalSendableBox(value: produced))
            }
        }

        if textures.count + batch.value.count > 96 {
            textures.removeAll(keepingCapacity: true)
        }
        for (k, tex) in batch.value {
            textures[k] = tex
        }
    }

    func texture(
        device: MTLDevice,
        card: SLPocketRenderCardInput,
        scale: CGFloat
    ) -> MTLTexture? {
        let safeScale = max(1.0, scale)
        let key = Self.makeKey(card: card, scale: safeScale)
        if let existing = textures[key] {
            return existing
        }
        let uiImage = SLNoteCoverRenderer.renderUIImage(
            articleID: card.articleID,
            subjectID: card.subjectID,
            title: card.title,
            indexBadge: card.indexBadge,
            sizePt: CGSize(width: max(60, card.widthPt), height: max(48, card.heightPt)),
            scale: safeScale,
            diagnosticSplitColors: card.diagnosticSplitColors
        )
        guard let tex = SLMetalTextureBaker.uploadImageToTexture(uiImage, device: device) else { return nil }
        if textures.count > 96 {
            textures.removeAll(keepingCapacity: true)
        }
        textures[key] = tex
        return tex
    }

    func clear() {
        textures.removeAll()
    }
}

@MainActor
private final class SLPocketCoreDrawer {
    private let usesSharedLivePool: Bool
    private let dedicatedWorking = SLPocketWorkingTextures()
    private let inFlightSemaphore = DispatchSemaphore(value: 3)

    init(usesSharedLivePool: Bool) {
        self.usesSharedLivePool = usesSharedLivePool
    }

    private var working: SLPocketWorkingTextures {
        usesSharedLivePool ? SLArchiveMetalContext.shared.pocketLiveWorkingPool : dedicatedWorking
    }

    func releaseResources() {
        if !usesSharedLivePool {
            dedicatedWorking.release()
        }
    }

    func draw(in mtkView: MTKView, frame: SLPocketRenderFrame) {
        let ctx = SLArchiveMetalContext.shared
        guard ctx.isPocketAvailable,
              let device = ctx.device,
              let queue = ctx.commandQueue,
              let pipes = ctx.acquirePipelines() else {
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

        encodePocketPasses(commandBuffer: commandBuffer, device: device, pipes: pipes, outputTexture: drawable.texture, frame: frame)
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    /// Non-blocking asynchronous GPU offscreen render for collapsed pockets: zero `waitUntilCompleted()` on `@MainActor`.
    func renderStaticSnapshotAsync(frame: SLPocketRenderFrame) async -> UIImage? {
        let ctx = SLArchiveMetalContext.shared
        guard ctx.isPocketAvailable,
              let device = ctx.device,
              let queue = ctx.commandQueue,
              let pipes = ctx.acquirePipelines() else {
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

        encodePocketPasses(commandBuffer: cmd, device: device, pipes: pipes, outputTexture: outTex, frame: frame)
        let texBox = SLMetalSendableBox(value: outTex)

        let imageBox = await withCheckedContinuation { (cont: CheckedContinuation<SLMetalSendableBox<UIImage?>, Never>) in
            cmd.addCompletedHandler { buffer in
                guard buffer.status == .completed else {
                    cont.resume(returning: SLMetalSendableBox(value: nil))
                    return
                }
                let image = Self.extractUIImage(from: texBox.value, widthPx: wPx, heightPx: hPx, scale: scale)
                cont.resume(returning: SLMetalSendableBox(value: image))
            }
            cmd.commit()
        }
        return imageBox.value
    }

    private nonisolated static func extractUIImage(
        from outTex: MTLTexture,
        widthPx wPx: Int,
        heightPx hPx: Int,
        scale: CGFloat
    ) -> UIImage? {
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
        pipes: SLArchiveCompiledPipelines,
        outputTexture: MTLTexture,
        frame: SLPocketRenderFrame
    ) {
        let ctx = SLArchiveMetalContext.shared
        let backPipe = pipes.pocketBackWallPipeline
        let cardPipe = pipes.pocketCardPipeline
        let copyPipe = pipes.copyPipeline
        let blurPipe = pipes.blurPipeline
        let compPipe = pipes.pocketCompositePipeline
        guard let pageVerts = ctx.pageMeshVerts,
              let pageIdx = ctx.pageMeshIndices,
              let fallbackTex = ctx.fallback1x1Texture,
              let cardsFull = working.cardsFull,
              let seam = working.seam,
              let bodyField = working.bodyField, let bodyScratch = working.bodyScratch,
              let lipField = working.lipField, let lipScratch = working.lipScratch else {
            return
        }

        let pocketW = frame.pocketWidthPt
        let wallH = pocketW * SLNotePocketGeometry.wallHeightRatio
        let lipR = pocketW * SLNotePocketGeometry.lipCornerRatio
        let botR = pocketW * SLNotePocketGeometry.bottomCornerRatio
        let backExtra = pocketW * SLNotePocketGeometry.backWallExtraRatio
        let scale = max(1.0, frame.scale)

        let bagLin: SIMD3<Float>
        let styleFlag: Float
        switch frame.appearance {
        case .studioPaper:
            bagLin = frame.tone.linearRGB
            styleFlag = frame.tone.isDark ? 1.0 : 0.0
        case .archiveHall:
            bagLin = SLHallSmokedPocketPalette.linearRGB(forSubjectID: frame.subjectID)
            styleFlag = 2.0
        }

        var globalU = SLPocketGlobalUniformsGPU(
            canvasAndPocket: SIMD4<Float>(Float(frame.canvasSizePt.width), Float(frame.canvasSizePt.height), Float(pocketW), Float(wallH)),
            pocketOriginAndR: SIMD4<Float>(Float(frame.pocketBottomCenterPt.x), Float(frame.pocketBottomCenterPt.y), Float(lipR), Float(botR)),
            bagColorAndFlags: SIMD4<Float>(bagLin.x, bagLin.y, bagLin.z, styleFlag),
            extraParams: SIMD4<Float>(Float(scale), Float(backExtra), Float(frame.cards.map(\.liftProgress).max() ?? 0), Float(frame.fanProgress))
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
            let cardCornerR = SLNotePocketGeometry.cardCornerAt276 * (pocketW / SLNotePocketGeometry.referencePocketWidth)
            for card in sortedCards {
                let tex = SLPocketCoverTextureCache.shared.texture(device: device, card: card, scale: scale) ?? fallbackTex
                var cardU = SLPocketCardUniformsGPU(
                    canvasAndPocket: SIMD4<Float>(Float(frame.canvasSizePt.width), Float(frame.canvasSizePt.height), Float(pocketW), Float(wallH)),
                    pocketOriginAndR: SIMD4<Float>(Float(frame.pocketBottomCenterPt.x), Float(frame.pocketBottomCenterPt.y), Float(botR), Float(cardCornerR)),
                    cardPose: SIMD4<Float>(Float(card.xOffsetPt), Float(card.liftAboveBottomPt), Float(card.angleRadians), Float(card.scale)),
                    cardSizeAndBend: SIMD4<Float>(Float(card.widthPt), Float(card.heightPt), Float(card.topBendPt), Float(card.opacity)),
                    highlightFlags: SIMD4<Float>(Float(card.liftProgress), 1, 0, 0)
                )
                enc.setVertexBytes(&cardU, length: MemoryLayout<SLPocketCardUniformsGPU>.stride, index: 1)
                enc.setFragmentBytes(&cardU, length: MemoryLayout<SLPocketCardUniformsGPU>.stride, index: 0)
                enc.setFragmentTexture(tex, index: 0)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: ctx.pageMeshIndexCount, indexType: .uint16, indexBuffer: pageIdx, indexBufferOffset: 0)
            }
            enc.endEncoding()
        }

        // A half-size seam sample feeds two Gaussian fields. At 449 px across the
        // pocket these correspond to σ ≈ 14.3 px and hypot(14.3, 12.4) ≈ 19 px.
        let canvasW = max(1.0, Float(frame.canvasSizePt.width))
        let blurUnit = Float(pocketW / SLNotePocketGeometry.referencePocketWidth)
        let maxRadius: Float = frame.lowPower ? 12.0 : 24.0

        encodeDownscaleCopy(commandBuffer: commandBuffer, src: cardsFull, dst: seam, copyPipe: copyPipe)

        encodeDownscaleCopy(commandBuffer: commandBuffer, src: seam, dst: bodyField, copyPipe: copyPipe)
        encodePocketBlur(commandBuffer: commandBuffer, srcDst: bodyField, scratch: bodyScratch, blurPipe: blurPipe, sigmaPt: 8.8 * blurUnit, pxPerPt: Float(bodyField.width) / canvasW, maxRadius: maxRadius)

        encodeDownscaleCopy(commandBuffer: commandBuffer, src: bodyField, dst: lipField, copyPipe: copyPipe)
        encodePocketBlur(commandBuffer: commandBuffer, srcDst: lipField, scratch: lipScratch, blurPipe: blurPipe, sigmaPt: 7.64 * blurUnit, pxPerPt: Float(lipField.width) / canvasW, maxRadius: maxRadius)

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
            enc.setFragmentTexture(seam, index: 1)
            enc.setFragmentTexture(bodyField, index: 2)
            enc.setFragmentTexture(lipField, index: 3)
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

/// Shared non-blocking static snapshot cache for collapsed note pockets so collapsed pockets keep zero live `MTKView`s and zero `waitUntilCompleted()` stalls.
@MainActor
final class SLPocketStaticSnapshotCache {
    static let shared = SLPocketStaticSnapshotCache()
    private let drawer = SLPocketCoreDrawer(usesSharedLivePool: false)
    private var cache: [String: UIImage] = [:]
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private var isEncodingGPU = false

    static func makeCacheKey(for frame: SLPocketRenderFrame, isConcealed: Bool) -> String {
        let concealTag = isConcealed ? "locked" : "open"
        let orderedSig = frame.cards.map { "\($0.articleID):\($0.title.hashValue):\($0.indexBadge)" }.joined(separator: ",")
        return "s\(frame.subjectID)|\(frame.appearance.rawValue)|\(frame.tone.rawValue)|\(concealTag)|\(orderedSig)|\(Int(frame.canvasSizePt.width.rounded()))x\(Int(frame.canvasSizePt.height.rounded()))@\(Int(frame.scale.rounded()))"
    }

    func cachedImage(forKey key: String) -> UIImage? {
        cache[key]
    }

    func snapshotAsync(for frame: SLPocketRenderFrame, key: String) async -> UIImage? {
        if let hit = cache[key] {
            return hit
        }
        if let running = inFlight[key] {
            return await running.value
        }
        let task = Task { @MainActor [weak self] () -> UIImage? in
            guard let self else { return nil }
            let ctx = SLArchiveMetalContext.shared
            guard ctx.isPocketAvailable, let device = ctx.device else { return nil }

            // 1. Bake all 5 procedural covers off the main thread first.
            await SLPocketCoverTextureCache.shared.ensureCoversBakedAsync(
                device: device,
                cards: frame.cards,
                scale: frame.scale
            )
            if let hit = self.cache[key] {
                return hit
            }

            // 2. Serialize single offscreen pocket render per turn so working textures never collide or spike GPU.
            while self.isEncodingGPU {
                await Task.yield()
            }
            self.isEncodingGPU = true
            let rendered = await self.drawer.renderStaticSnapshotAsync(frame: frame)
            self.isEncodingGPU = false

            if let rendered {
                if self.cache.count > 28 {
                    self.cache.removeAll(keepingCapacity: true)
                }
                self.cache[key] = rendered
            }
            return rendered
        }
        inFlight[key] = task
        let result = await task.value
        inFlight.removeValue(forKey: key)
        return result
    }

    func clear() {
        for (_, task) in inFlight {
            task.cancel()
        }
        inFlight.removeAll()
        cache.removeAll()
        drawer.releaseResources()
    }
}

/// Idle post-launch prewarmer: prepares PSOs, glyph atlas, stage render targets, 20 cover textures, and 4 collapsed hall pocket snapshots off the critical path.
@MainActor
final class SLStudyHallPrewarmer {
    static let shared = SLStudyHallPrewarmer()
    private var activeTask: Task<Void, Never>?

    func scheduleIdlePrewarm(
        snapshot: SLStudyHallSnapshot,
        viewportSize: CGSize,
        stageSize: CGSize,
        focusedIndex: Int,
        displayScale: CGFloat,
        lowPower: Bool
    ) {
        activeTask?.cancel()
        activeTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(110))
            guard !Task.isCancelled else { return }

            let ctx = SLArchiveMetalContext.shared
            guard ctx.isAvailable, let device = ctx.device else { return }

            // 1. Pre-bake shared archive print atlas & default focal label off-main-thread
            await SLArchiveGlyphTextureCache.shared.prebakeAsync(
                device: device,
                items: snapshot.items,
                focalIndex: focusedIndex,
                scale: displayScale
            )
            guard !Task.isCancelled else { return }

            // 2. Pre-allocate stage working textures so entering Hall skips 24MB first-frame allocation
            let stageWpx = Int((max(240, stageSize.width) * max(1, displayScale)).rounded())
            let stageHpx = Int((max(208, stageSize.height) * max(1, displayScale)).rounded())
            _ = ctx.stageWorkingPool.ensureAllocated(device: device, widthPx: stageWpx, heightPx: stageHpx)

            // 3. Pre-bake the 4 collapsed `.archiveHall` note pockets frame-sliced (0ms main-thread waits)
            let galleryWidth = max(240.0, viewportSize.width - 24.0)
            let slotWidth = snapshot.notePocketGroups.count == 1 ? min(357.0, galleryWidth) : (galleryWidth * 0.5)
            for group in snapshot.notePocketGroups {
                guard !Task.isCancelled else { return }
                let frame = SLPocketRenderFrame.makeCollapsedHallFrame(
                    group: group,
                    slotWidth: slotWidth,
                    displayScale: displayScale,
                    lowPower: lowPower
                )
                let key = SLPocketStaticSnapshotCache.makeCacheKey(for: frame, isConcealed: false)
                if SLPocketStaticSnapshotCache.shared.cachedImage(forKey: key) == nil {
                    _ = await SLPocketStaticSnapshotCache.shared.snapshotAsync(for: frame, key: key)
                    await Task.yield()
                }
            }
        }
    }
}

// The draw surface includes headroom for a pull. Its clear pixels can overlap the next folder.
private final class SLPocketSurface: MTKView {
    var acceptsTouch: ((CGPoint) -> Bool)?

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event) && (acceptsTouch?(point) ?? true)
    }
}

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
        let view = SLPocketSurface(frame: .zero, device: SLArchiveMetalContext.shared.device)
        view.acceptsTouch = { [weak coord = context.coordinator] point in
            guard let coord else { return false }
            let pocket = coord.parent.frame
            let width = pocket.pocketWidthPt
            let height = width * SLNotePocketGeometry.wallHeightRatio
            let origin = CGPoint(x: pocket.pocketBottomCenterPt.x - width / 2,
                                 y: pocket.pocketBottomCenterPt.y - height)
            return SLNotePocketGeometry.pocketEnvelopeContains(
                point: point, pocketOriginLT: origin, pocketWidth: width, wallHeight: height
            ) || coord.parent.hitTestExposedCard(point) != nil
        }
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
        if frame != context.coordinator.lastFrame {
            context.coordinator.lastFrame = frame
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
        fileprivate let drawer = SLPocketCoreDrawer(usesSharedLivePool: true)
        weak var pullRecognizer: SLVerticalCardPullGestureRecognizer?
        weak var tapRecognizer: UITapGestureRecognizer?
        var activePullCardID: Int?
        var lastFrame: SLPocketRenderFrame?

        init(parent: SLPocketMetalView) {
            self.parent = parent
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            guard parent.isRenderingActive, size.width >= 32, size.height >= 32 else { return }
            lastFrame = nil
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
                parent.onPullChanged(cardID, max(0, -translation.y), -velocity.y)
            case .changed:
                guard let cardID = activePullCardID else { return }
                parent.onPullChanged(cardID, max(0, -translation.y), -velocity.y)
            case .ended, .cancelled, .failed:
                guard let cardID = activePullCardID else { return }
                activePullCardID = nil
                let ended = recognizer.state == .ended
                parent.onPullEnded(cardID, ended ? max(0, -translation.y) : 0, ended ? -velocity.y : 0)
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

        // Only an exposed card gets first refusal on an upward pull.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            guard gestureRecognizer === pullRecognizer, parent.isExpanded,
                  let scroll = otherGestureRecognizer.view as? UIScrollView else { return false }
            return otherGestureRecognizer === scroll.panGestureRecognizer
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

