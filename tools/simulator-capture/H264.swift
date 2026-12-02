import CoreMedia
import Foundation
import VideoToolbox

final class H264Encoder {
    private let session: VTCompressionSession

    init(width: Int, height: Int, frameRate: Int) throws {
        var session: VTCompressionSession?
        let status = VTCompressionSessionCreate(
            allocator: nil, width: Int32(width), height: Int32(height),
            codecType: kCMVideoCodecType_H264, encoderSpecification: nil,
            imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &session
        )
        guard status == noErr, let session else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
        self.session = session
        let properties: [CFString: Any] = [
            kVTCompressionPropertyKey_RealTime: true,
            kVTCompressionPropertyKey_AllowFrameReordering: false,
            kVTCompressionPropertyKey_ProfileLevel: kVTProfileLevel_H264_Baseline_AutoLevel,
            kVTCompressionPropertyKey_ExpectedFrameRate: frameRate,
            kVTCompressionPropertyKey_MaxKeyFrameInterval: frameRate,
            kVTCompressionPropertyKey_AverageBitRate: 3_000_000,
        ]
        let propertyStatus = VTSessionSetProperties(session, propertyDictionary: properties as CFDictionary)
        let preparation = propertyStatus == noErr ? VTCompressionSessionPrepareToEncodeFrames(session) : propertyStatus
        if preparation != noErr {
            VTCompressionSessionInvalidate(session)
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(preparation))
        }
    }

    deinit { VTCompressionSessionInvalidate(session) }

    func encode(_ image: CVPixelBuffer, at timestamp: CMTime) -> Data? {
        let output = EncodedPacket()
        let status = VTCompressionSessionEncodeFrame(
            session, imageBuffer: image, presentationTimeStamp: timestamp,
            duration: .invalid, frameProperties: nil, infoFlagsOut: nil
        ) { status, _, sample in
            if status == noErr, let sample, let packet = Self.annexB(sample) {
                output.store(packet)
            }
        }
        guard status == noErr,
              VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: timestamp) == noErr
        else { return nil }
        return output.value()
    }

    private static func annexB(_ sample: CMSampleBuffer) -> Data? {
        guard let format = sample.formatDescription, let block = sample.dataBuffer else { return nil }
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[CFString: Any]]
        let sync = attachments?.first?[kCMSampleAttachmentKey_NotSync] as? Bool != true
        let startCode: [UInt8] = [0, 0, 0, 1]
        var packet = Data()
        var parameterCount = 0
        var lengthBytes: Int32 = 0
        guard CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
            format, parameterSetIndex: 0, parameterSetPointerOut: nil,
            parameterSetSizeOut: nil, parameterSetCountOut: &parameterCount,
            nalUnitHeaderLengthOut: &lengthBytes
        ) == noErr, (1...4).contains(lengthBytes) else { return nil }
        if sync {
            for index in 0..<parameterCount {
                var parameter: UnsafePointer<UInt8>?
                var size = 0
                guard CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                    format, parameterSetIndex: index, parameterSetPointerOut: &parameter,
                    parameterSetSizeOut: &size, parameterSetCountOut: nil,
                    nalUnitHeaderLengthOut: nil
                ) == noErr, let parameter else { return nil }
                packet.append(contentsOf: startCode)
                packet.append(parameter, count: size)
            }
        }
        var buffer = Data(count: CMBlockBufferGetDataLength(block))
        guard !buffer.isEmpty, buffer.withUnsafeMutableBytes({ raw in
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: raw.count, destination: raw.baseAddress!)
        }) == noErr else { return nil }
        var offset = 0
        let header = Int(lengthBytes)
        while offset + header <= buffer.count {
            let size = buffer[offset..<(offset + header)].reduce(0) { ($0 << 8) | Int($1) }
            offset += header
            guard size > 0, offset + size <= buffer.count else { return nil }
            packet.append(contentsOf: startCode)
            packet.append(contentsOf: buffer[offset..<(offset + size)])
            offset += size
        }
        return offset == buffer.count ? packet : nil
    }
}

private final class EncodedPacket: @unchecked Sendable {
    private let lock = NSLock()
    private var packet: Data?

    func store(_ packet: Data) { lock.withLock { self.packet = packet } }
    func value() -> Data? { lock.withLock { packet } }
}
