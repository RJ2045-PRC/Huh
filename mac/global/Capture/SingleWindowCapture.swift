import CoreGraphics
import ScreenCaptureKit

enum SingleWindowCapture {
    static func image(id: String, frame: CGRect, scale: CGFloat) async -> CGImage? {
        let parts = id.split(separator: "-", omittingEmptySubsequences: false)
        let width = (frame.size.width * scale).rounded()
        let height = (frame.size.height * scale).rounded()
        // Limit one BGRA backing image to 128 MiB, while allowing full 6K windows.
        guard !Task.isCancelled, parts.count == 2,
              let pid = pid_t(parts[0]), pid > 0,
              let number = CGWindowID(parts[1]), number != kCGNullWindowID,
              frame.origin.x.isFinite, frame.origin.y.isFinite, scale > 0,
              width >= 1, height >= 1, width * height <= 33_554_432,
              CGPreflightScreenCaptureAccess() else { return nil }

        // A system call already in progress may outlive cancellation. Finish the
        // stream at the deadline so the caller can use the frozen visible pixels.
        let (results, reply) = AsyncStream<CGImage>.makeStream()
        let timeout = Task {
            try await Task.sleep(for: .seconds(2))
            reply.finish()
        }
        let capture = Task {
            defer { reply.finish() }
            guard matches(number, pid: pid, frame: frame) else { return }
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            guard !Task.isCancelled,
                  let window = content.windows.first(where: { $0.windowID == number }),
                  window.owningApplication?.processID == pid, window.frame == frame else { return }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let config = SCStreamConfiguration()
            config.width = Int(width)
            config.height = Int(height)
            config.scalesToFit = true
            config.showsCursor = false
            config.includeChildWindows = false
            config.ignoreShadowsSingleWindow = true
            config.ignoreGlobalClipSingleWindow = true
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            guard !Task.isCancelled, image.width == config.width, image.height == config.height,
                  matches(number, pid: pid, frame: frame) else { return }
            reply.yield(image)
        }
        defer {
            timeout.cancel()
            capture.cancel()
        }
        for await image in results { return image }
        return nil
    }

    private static func matches(_ number: CGWindowID, pid: pid_t, frame: CGRect) -> Bool {
        guard let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow, number) as? [[String: Any]],
              rows.count == 1, let row = rows.first,
              row[kCGWindowNumber as String] as? CGWindowID == number,
              row[kCGWindowOwnerPID as String] as? pid_t == pid,
              row[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.normalWindow)),
              row[kCGWindowAlpha as String] as? Double == 1,
              row[kCGWindowIsOnscreen as String] as? Bool == true,
              let raw = row[kCGWindowSharingState as String] as? UInt32,
              let sharing = CGWindowSharingType(rawValue: raw), sharing == .readOnly || sharing == .readWrite,
              let bounds = row[kCGWindowBounds as String] as? NSDictionary,
              CGRect(dictionaryRepresentation: bounds) == frame else { return false }
        return true
    }
}
