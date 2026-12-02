import CoreImage
import CoreMedia
import Darwin
import Foundation
import ImageIO
import ScreenCaptureKit

private final class LiveCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    private let output: FileHandle
    private let h264: H264Encoder?
    private lazy var encoder = CIContext(options: [.useSoftwareRenderer: true])
    private let color = CGColorSpace(name: CGColorSpace.sRGB)!
    private let writer = DispatchQueue(label: "dev.pomecode.simulatorcapture.jpeg")
    private let slot = DispatchSemaphore(value: 1)
    private let lock = NSLock()
    private var error: (any Error)?

    init(output: FileHandle, h264: H264Encoder?) {
        self.output = output
        self.h264 = h264
    }

    func failure() -> (any Error)? { lock.withLock { error } }

    private func failed(_ cause: any Error) {
        lock.withLock { if error == nil { error = cause } }
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        failed(error)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer,
                of type: SCStreamOutputType) {
        guard let buffer = completeFrame(sample, type) else { return }
        let timestamp = sample.presentationTimeStamp
        send {
            if let h264 = self.h264 {
                return h264.encode(buffer, at: timestamp)
            }
            return self.encoder.jpegRepresentation(
                of: CIImage(cvPixelBuffer: buffer), colorSpace: self.color,
                options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.64]
            )
        }
    }

    func heartbeat() { send { Data() } }

    private func send(_ frame: @escaping () -> Data?) {
        guard failure() == nil, slot.wait(timeout: .now()) == .success else { return }
        writer.async {
            defer { self.slot.signal() }
            guard let bytes = frame(), bytes.count <= 4 * 1024 * 1024 else { return }
            var size = UInt32(bytes.count).bigEndian
            do {
                try self.output.write(contentsOf: Data(bytes: &size, count: 4))
                if !bytes.isEmpty { try self.output.write(contentsOf: bytes) }
            } catch {
                self.failed(error)
            }
        }
    }
}

func captureLive(filter: SCContentFilter, configuration: SCStreamConfiguration,
                 directory: URL, selected: String, useH264: Bool, frameRate: Int) async throws {
    let fifo = directory.appendingPathComponent("frames")
    let status = directory.appendingPathComponent("status.txt")
    signal(SIGPIPE, SIG_IGN)
    let fd = fifo.path.withCString { open($0, O_WRONLY | O_NONBLOCK | O_NOFOLLOW) }
    guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    let output = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    var info = stat()
    guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFIFO else {
        throw POSIXError(.EINVAL)
    }
    guard fcntl(fd, F_SETFL, 0) == 0 else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
    let encoder = try useH264
        ? H264Encoder(width: configuration.width, height: configuration.height, frameRate: frameRate)
        : nil
    let capture = LiveCapture(output: output, h264: encoder)
    let stream = SCStream(filter: filter, configuration: configuration, delegate: capture)
    try stream.addStreamOutput(capture, type: .screen,
                               sampleHandlerQueue: DispatchQueue(label: "dev.pomecode.simulatorcapture.live"))
    try await stream.startCapture()
    try "capturing \(selected)\n".write(to: status, atomically: true, encoding: .utf8)
    while FileManager.default.fileExists(atPath: fifo.path) {
        try await Task.sleep(for: .seconds(1))
        if let error = capture.failure() { throw error }
        capture.heartbeat()
    }
    try await stream.stopCapture()
}
