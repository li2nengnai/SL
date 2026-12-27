import AVFoundation
import CoreMedia
import SwiftUI
import UIKit

struct SLVideoPacket {
    let isConfig: Bool
    let isIDR: Bool
    let sequence: UInt32
    let ptsUs: UInt64
    let size: CGSize
    let payload: Data

    init?(_ data: Data, sid: String) {
        // Network order !BBIQHHHBB occupies 22 bytes after the four-byte magic.
        let header = 26
        guard data.count > header, data.starts(with: "SLV1".utf8) else { return nil }
        let bytes = data.prefix(header)
        let start = bytes.startIndex
        let flags = bytes[start + 5]
        let sidLength = Int(bytes[start + 22]) << 8 | Int(bytes[start + 23])
        guard bytes[start + 4] == 1, bytes[start + 24] == 1,
              sidLength > 0, data.count > header + sidLength,
              data.dropFirst(header).prefix(sidLength).elementsEqual(sid.utf8) else { return nil }
        isConfig = flags & 1 != 0
        isIDR = flags & 2 != 0
        sequence = bytes.dropFirst(6).prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        ptsUs = bytes.dropFirst(10).prefix(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        size = CGSize(width: Int(bytes[start + 18]) << 8 | Int(bytes[start + 19]),
                      height: Int(bytes[start + 20]) << 8 | Int(bytes[start + 21]))
        payload = data.dropFirst(header + sidLength)
    }
}

final class SLVideoDecoder {
    private let decodeQueue = DispatchQueue(label: "sl.video.h264.decode", qos: .userInteractive)
    private var formatDesc: CMVideoFormatDescription?
    private var waitingForIDR = true
    private var fastestTransit = Double.infinity
    private var lastIDRRequest = -Double.infinity
    private let onRequestIDR: @MainActor (SLVideoDecoder) -> Void
    private let renderer: AVSampleBufferVideoRenderer
    @MainActor let displayLayer: AVSampleBufferDisplayLayer

    @MainActor init(onRequestIDR: @escaping @MainActor (SLVideoDecoder) -> Void) {
        let layer = AVSampleBufferDisplayLayer()
        layer.videoGravity = .resizeAspect
        displayLayer = layer
        renderer = layer.sampleBufferRenderer
        self.onRequestIDR = onRequestIDR
    }

    func resetForForeground() {
        decodeQueue.async {
            self.renderer.flush()
            self.lastIDRRequest = -Double.infinity
            self.requestIDR()
        }
    }

    private func requestIDR() {
        waitingForIDR = true
        let now = CACurrentMediaTime()
        guard now - lastIDRRequest >= 1 else { return }
        lastIDRRequest = now
        DispatchQueue.main.async { self.onRequestIDR(self) }
    }

    func handleAVCCConfig(_ data: Data) {
        decodeQueue.async {
            self.renderer.flush()
            self.waitingForIDR = true
            self.formatDesc = Self.formatDescription(data)
            if self.formatDesc == nil { self.requestIDR() }
        }
    }

    private static func formatDescription(_ data: Data) -> CMVideoFormatDescription? {
        data.withUnsafeBytes { raw -> CMVideoFormatDescription? in
            let bytes = raw.bindMemory(to: UInt8.self)
            guard bytes.count > 7, bytes[0] == 1, bytes[4] & 3 == 3, let base = bytes.baseAddress else { return nil }
            // Both SPS and PPS pointers stay inside the same borrowed buffer until CoreMedia returns.
            var pointers: [UnsafePointer<UInt8>] = []
            var sizes: [Int] = []
            var offset = 5
            for mask: UInt8 in [0x1F, 0xFF] {
                guard offset < bytes.count else { return nil }
                let count = Int(bytes[offset] & mask)
                guard count > 0 else { return nil }
                offset += 1
                for _ in 0..<count {
                    guard offset + 2 <= bytes.count else { return nil }
                    let size = Int(bytes[offset]) << 8 | Int(bytes[offset + 1])
                    offset += 2
                    guard size > 0, offset + size <= bytes.count else { return nil }
                    pointers.append(base.advanced(by: offset))
                    sizes.append(size)
                    offset += size
                }
            }
            var desc: CMVideoFormatDescription?
            let status = CMVideoFormatDescriptionCreateFromH264ParameterSets(
                allocator: kCFAllocatorDefault, parameterSetCount: pointers.count,
                parameterSetPointers: pointers, parameterSetSizes: sizes,
                nalUnitHeaderLength: 4, formatDescriptionOut: &desc
            )
            return status == noErr ? desc : nil
        }
    }

    func enqueueAVCCFrame(_ avcc: Data, ptsUs: UInt64, isIDR: Bool,
                          completion: @escaping @MainActor (Bool) -> Void) {
        decodeQueue.async {
            // ACK only after the renderer has accepted or discarded this frame.
            var accepted = false
            defer {
                let result = accepted
                DispatchQueue.main.async { completion(result) }
            }
            // Comparing offsets within one GOP cancels the two machines' clock difference.
            let transit = CACurrentMediaTime() - Double(ptsUs) / 1_000_000
            self.fastestTransit = isIDR ? transit : min(self.fastestTransit, transit)
            if self.renderer.status == .failed || self.renderer.requiresFlushToResumeDecoding {
                self.renderer.flush()
                self.waitingForIDR = true
            }
            guard let desc = self.formatDesc, isIDR || !self.waitingForIDR,
                  isIDR || (self.renderer.isReadyForMoreMediaData && transit - self.fastestTransit < 0.080),
                  let sample = Self.sampleBuffer(avcc, ptsUs: ptsUs, format: desc) else {
                self.requestIDR()
                return
            }
            self.waitingForIDR = false
            self.lastIDRRequest = -Double.infinity
            self.renderer.enqueue(sample)
            accepted = true
        }
    }

    private static func sampleBuffer(_ data: Data, ptsUs: UInt64, format: CMVideoFormatDescription) -> CMSampleBuffer? {
        var block: CMBlockBuffer?
        var size = data.count
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: size,
            blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
            offsetToData: 0, dataLength: size, flags: 0, blockBufferOut: &block
        ) == noErr, let block else { return nil }
        let copied = data.withUnsafeBytes { raw in
            CMBlockBufferReplaceDataBytes(with: raw.baseAddress!, blockBuffer: block,
                                          offsetIntoDestination: 0, dataLength: size)
        }
        guard copied == noErr else { return nil }
        var timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: CMTime(value: Int64(bitPattern: ptsUs), timescale: 1_000_000),
            decodeTimeStamp: .invalid
        )
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format,
            sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
            sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample
        ) == noErr, let sample else { return nil }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return sample
    }
}

struct SLVideoView: UIViewRepresentable {
    let decoder: SLVideoDecoder

    final class Surface: UIView {
        var videoLayer: AVSampleBufferDisplayLayer?

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let videoLayer, videoLayer.frame != bounds else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            videoLayer.frame = bounds
            CATransaction.commit()
        }
    }

    func makeUIView(context: Context) -> Surface { Surface() }

    func updateUIView(_ view: Surface, context: Context) {
        guard view.videoLayer !== decoder.displayLayer else { return }
        view.videoLayer?.removeFromSuperlayer()
        view.videoLayer = decoder.displayLayer
        view.layer.addSublayer(decoder.displayLayer)
        view.setNeedsLayout()
    }
}
