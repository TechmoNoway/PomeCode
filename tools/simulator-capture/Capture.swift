import AppKit
import CoreImage
import CoreMedia
import ScreenCaptureKit

private enum CaptureError: LocalizedError {
    case targetNotFound(String)
    case multipleTargets(String)
    case noFrames

    var errorDescription: String? {
        switch self {
        case let .targetNotFound(title):
            return "No visible Simulator window matches '\(title)'."
        case let .multipleTargets(title):
            return "More than one visible Simulator window matches '\(title)'. Use the full title."
        case .noFrames:
            return "ScreenCaptureKit returned no complete frames."
        }
    }
}

func completeFrame(_ sample: CMSampleBuffer, _ type: SCStreamOutputType) -> CVPixelBuffer? {
    guard type == .screen, sample.isValid,
          let attachments = CMSampleBufferGetSampleAttachmentsArray(
            sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
          let rawStatus = attachments.first?[.status] as? Int,
          SCFrameStatus(rawValue: rawStatus) == .complete
    else { return nil }
    return sample.imageBuffer
}

private final class FrameRecorder: NSObject, SCStreamOutput {
    private let directory: URL
    private let queue = DispatchQueue(label: "dev.pomecode.simulatorcapture.frames")
    private let context = CIContext(options: [.useSoftwareRenderer: true])
    private var nextCapture: UInt64 = 0
    private var count = 0
    private var writeError: (any Error)?

    init(directory: URL) {
        self.directory = directory
    }

    func add(to stream: SCStream) throws {
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
    }

    func finish() throws -> Int {
        try queue.sync {
            if let writeError { throw writeError }
            guard count > 0 else { throw CaptureError.noFrames }
            return count
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer,
                of type: SCStreamOutputType) {
        guard writeError == nil, let buffer = completeFrame(sample, type) else { return }

        let now = DispatchTime.now().uptimeNanoseconds
        guard now >= nextCapture else { return }
        nextCapture = now + 500_000_000
        let file = directory.appendingPathComponent(String(format: "frame-%03d.png", count + 1))
        do {
            try context.writePNGRepresentation(
                of: CIImage(cvPixelBuffer: buffer), to: file, format: .RGBA8,
                colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!
            )
            count += 1
        } catch {
            writeError = error
        }
    }
}

@main
private struct Capture {
    @MainActor
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.count == 2 && args[0] == "--check-permission" {
            let directory = URL(fileURLWithPath: args[1], isDirectory: true)
            let status = directory.appendingPathComponent("permission.txt")
            do {
                let result = CGPreflightScreenCaptureAccess() ? "allowed\n" : "denied\n"
                try result.write(to: status, atomically: true, encoding: .utf8)
            } catch {
                fputs("Could not write screen recording status: \(error)\n", stderr)
                exit(1)
            }
            return
        }
        if args == ["--request-permission"] {
            NSApplication.shared.setActivationPolicy(.accessory)
            if !CGPreflightScreenCaptureAccess() {
                _ = CGRequestScreenCaptureAccess()
            }
            return
        }
        let mode = args.count >= 3 ? args[2] : ""
        let useH264 = mode == "live-h264"
        let live = mode == "live" || useH264
        let duration = Int(mode)
        let requestedFPS = args.count == 4 ? Int32(args[3]) : 30
        guard (args.count == 3 && (live || duration.map { (1...120).contains($0) } == true)) ||
              (args.count == 4 && live && (requestedFPS == 30 || requestedFPS == 60)),
              let frameRate = requestedFPS else {
            fputs("Usage: Capture OUTPUT_DIRECTORY SIMULATOR_TITLE SECONDS|live|live-h264 [30|60]\n", stderr)
            exit(2)
        }
        let directory = URL(fileURLWithPath: args[0], isDirectory: true)
        let title = args[1]
        let status = directory.appendingPathComponent("status.txt")
        NSApplication.shared.setActivationPolicy(.accessory)
        do {
            guard CGPreflightScreenCaptureAccess() else {
                try "permission-required\n".write(to: status, atomically: true, encoding: .utf8)
                _ = CGRequestScreenCaptureAccess()
                return
            }
            try "looking-for-window\n".write(to: status, atomically: true, encoding: .utf8)
            let content = try await SCShareableContent.excludingDesktopWindows(
                true, onScreenWindowsOnly: true
            )
            let candidates = content.windows.filter {
                $0.owningApplication?.bundleIdentifier == "com.apple.iphonesimulator"
                    && $0.windowLayer == 0 && $0.frame.width >= 150 && $0.frame.height >= 150
            }
            let exact = candidates.filter { $0.title?.caseInsensitiveCompare(title) == .orderedSame }
            let matches = exact.isEmpty ? candidates.filter {
                $0.title?.localizedCaseInsensitiveContains(title) == true
            } : exact
            try candidates.map { "\($0.windowID)\t\($0.title ?? "(untitled)")" }
                .joined(separator: "\n")
                .write(to: directory.appendingPathComponent("windows.txt"),
                       atomically: true, encoding: .utf8)
            guard !matches.isEmpty else { throw CaptureError.targetNotFound(title) }
            guard matches.count == 1 else { throw CaptureError.multipleTargets(title) }
            let window = matches[0]
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let configuration = SCStreamConfiguration()
            let maxDimension: CGFloat = live ? 960 : 1080
            let scale = min(2, maxDimension / max(filter.contentRect.width, filter.contentRect.height))
            configuration.width = max(1, Int((filter.contentRect.width * scale / 2).rounded())) * 2
            configuration.height = max(1, Int((filter.contentRect.height * scale / 2).rounded())) * 2
            configuration.pixelFormat = useH264
                ? kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange : kCVPixelFormatType_32BGRA
            configuration.minimumFrameInterval = CMTime(value: 1, timescale: frameRate)
            configuration.queueDepth = 3
            configuration.showsCursor = false
            configuration.ignoreShadowsSingleWindow = true
            let selected = "window=\(window.windowID) title=\(window.title ?? "") pixels=\(configuration.width)x\(configuration.height) max_fps=\(frameRate)"
            if live {
                try await captureLive(filter: filter, configuration: configuration,
                                      directory: directory, selected: selected, useH264: useH264,
                                      frameRate: Int(frameRate))
                return
            }
            let recorder = FrameRecorder(directory: directory)
            let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
            try recorder.add(to: stream)
            try await stream.startCapture()
            try "capturing \(selected)\n".write(to: status, atomically: true, encoding: .utf8)
            try await Task.sleep(for: .seconds(duration!))
            try await stream.stopCapture()
            let count = try recorder.finish()
            try "done frames=\(count) \(selected)\n"
                .write(to: status, atomically: true, encoding: .utf8)
        } catch {
            try? "error \(error.localizedDescription)\n"
                .write(to: status, atomically: true, encoding: .utf8)
            exit(1)
        }
    }
}
