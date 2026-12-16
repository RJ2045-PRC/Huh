import AppKit

struct WindowSource: Codable, Equatable {
    let id: String
    let app: String?
    // Complete, unoccluded window in frozen display coordinates (left/top origin, points).
    let rect: CGRect?
    // A separate geometry record keeps older readers from treating an
    // occluded display crop as a complete window.
    var fragment: WindowFragment?
}

struct WindowFragment: Codable, Equatable {
    let frame: CGRect
    let blockers: [CGRect]

    func containsVisible(_ point: CGPoint, screen: CGSize) -> Bool {
        CGRect(origin: .zero, size: screen).contains(point) && frame.contains(point)
            && !blockers.contains { $0.contains(point) }
    }
}

struct WindowAnchor {
    let id: String
    let rect: CGRect

    private let app: String?
    private var title: String?
    private var stableTitle = false
    private let display: CGRect?
    private let isAttributable: Bool
    private var comparison: Comparison = .live

    private enum Comparison {
        case live
        case uncertain
        case matched(previousOccluders: [CGRect])
    }

    init(id: String, rect: CGRect) {
        self.init(id: id, rect: rect, app: nil, display: nil, isAttributable: true)
    }

    private init(id: String, rect: CGRect, app: String?, display: CGRect?, isAttributable: Bool) {
        self.id = id
        self.rect = rect
        self.app = app
        self.display = display
        self.isAttributable = isAttributable
    }

    static func visible(on screen: NSScreen) -> [WindowAnchor] {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return [] }
        let display = CGDisplayBounds(number.uint32Value)
        guard display.size == screen.frame.size else { return [] }
        // The global shortcut also works over our own library. Only allow known
        // document windows, never floating controls or the freeze overlay.
        let documents=Set(NSApp.windows.compactMap { window -> CGWindowID? in
            guard window.isVisible,window is LibraryWindow || window is RecordPictureWindow else { return nil }
            return CGWindowID(exactly:window.windowNumber)
        })
        return read(rows, display: display, ownPID: ProcessInfo.processInfo.processIdentifier,documents:documents)
    }

    // Quartz lists windows front to back. Keep higher-level windows as blockers.
    static func read(_ rows: [[String: Any]], display: CGRect, ownPID: Int32,documents:Set<CGWindowID>=[]) -> [WindowAnchor] {
        guard valid(display), !display.isEmpty else { return [] }
        let normalLevel = Int(CGWindowLevelForKey(.normalWindow))
        var windows: [WindowAnchor] = []
        for (index, row) in rows.enumerated() {
            let alpha = row[kCGWindowAlpha as String] as? Double
            if alpha == 0 { continue }
            guard let bounds = row[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), valid(frame) else { return [] }
            guard overlaps(frame, display) else { continue }
            let pid = row[kCGWindowOwnerPID as String] as? Int32
            let number = row[kCGWindowNumber as String] as? CGWindowID
            let ownDocument = pid == ownPID && number.map(documents.contains) == true
            let owner = ownDocument ? "Huh?" : row[kCGWindowOwnerName as String] as? String
            let app = owner?.trimmingCharacters(in: .whitespacesAndNewlines)
            let sharing = (row[kCGWindowSharingState as String] as? UInt32).flatMap(CGWindowSharingType.init(rawValue:))
            let layer = row[kCGWindowLayer as String] as? Int
            let id = if let pid, let number { "\(pid)-\(number)" } else { "unknown-\(index)" }
            let isAttributable = pid.map { $0 > 0 && ($0 != ownPID || ownDocument) } == true
                && number.map { $0 != kCGNullWindowID } == true
                && layer == normalLevel && alpha == 1 && (sharing == .readOnly || sharing == .readWrite)
            windows.append(WindowAnchor(id: id, rect: frame.offsetBy(dx: -display.minX, dy: -display.minY),
                                        app: app?.isEmpty == false ? app : nil, display: display,
                                        isAttributable: isAttributable))
            windows[windows.count-1].title = row[kCGWindowName as String] as? String
        }
        return windows
    }

    static func verified(_ before: [WindowAnchor], _ after: [WindowAnchor]) -> [WindowAnchor] {
        let oldPositions = Dictionary(before.enumerated().map { ($0.element.id, $0.offset) },
                                      uniquingKeysWith: { _, _ in -1 })
        return after.map { window in
            var candidate = window
            candidate.comparison = .uncertain
            guard window.isAttributable, let i = oldPositions[window.id], i >= 0,
                  before[i].isAttributable, before[i].rect == window.rect,
                  before[i].display == window.display, before[i].app == window.app else { return candidate }
            // A window ahead of this one in either snapshot may have covered the
            // point or the crop, even if that window has moved or since disappeared.
            let occluders = before[..<i].map(\.rect).filter { overlaps($0, window.rect) }
            candidate.comparison = .matched(previousOccluders: occluders)
            candidate.stableTitle = before[i].title == window.title
            return candidate
        }
    }

    static func at(_ point: CGPoint, in windows: [WindowAnchor]) -> String? {
        hit(point, in: windows).map { windows[$0].id }
    }

    // The overlay now owns the foreground. Use the original display origin and
    // window identity, never the current frontmost process or mouse location.
    static func probe(at point: CGPoint, in windows: [WindowAnchor], screen: CGSize) -> SourceTarget? {
        guard let source = source(at:point,in:windows,screen:screen),
              let window = windows.first(where:{ $0.id == source.id }),
              window.stableTitle, let display = window.display else { return nil }
        let ids = source.id.split(separator:"-")
        guard ids.count == 2, let pid = pid_t(ids[0]), let number = CGWindowID(ids[1]) else { return nil }
        return SourceTarget(pid:pid,windowID:number,
                            frame:window.rect.offsetBy(dx:display.minX,dy:display.minY),
                            point:CGPoint(x:point.x+display.minX,y:point.y+display.minY),title:window.title)
    }

    static func source(at point: CGPoint, in windows: [WindowAnchor], screen: CGSize) -> WindowSource? {
        let display = CGRect(origin: .zero, size: screen)
        guard valid(display), screen.width > 0, screen.height > 0,
              display.contains(point), let i = hit(point, in: windows),
              case .matched(let previousOccluders) = windows[i].comparison else { return nil }
        let window = windows[i]
        guard window.display == nil || window.display?.size == screen else { return nil }
        let visible = display.intersection(window.rect)
        var blockers = [CGRect]()
        for rect in previousOccluders + windows[..<i].map(\.rect) {
            let overlap = visible.intersection(rect)
            if !overlap.isEmpty && !blockers.contains(overlap) { blockers.append(overlap) }
        }
        if display.contains(window.rect) && blockers.isEmpty {
            return WindowSource(id: window.id, app: window.app, rect: window.rect)
        }
        return WindowSource(id: window.id, app: window.app, rect: nil,
                            fragment: WindowFragment(frame: window.rect, blockers: blockers))
    }

    private static func hit(_ point: CGPoint, in windows: [WindowAnchor]) -> Int? {
        guard let i = windows.firstIndex(where: { $0.rect.contains(point) }), windows[i].isAttributable else { return nil }
        switch windows[i].comparison {
        case .live: return i
        case .uncertain: return nil
        case .matched(let occluders): return occluders.contains { $0.contains(point) } ? nil : i
        }
    }

    private static func valid(_ rect: CGRect) -> Bool {
        rect.minX.isFinite && rect.minY.isFinite && rect.maxX.isFinite && rect.maxY.isFinite
    }

    private static func overlaps(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        !lhs.intersection(rhs).isEmpty
    }
}

struct SourceTarget {
    let pid: pid_t
    let windowID: CGWindowID
    let frame: CGRect
    let point: CGPoint
    let title: String?

    func read() -> CapturedSource? {
        SourceProbe.read(pid:pid,windowID:windowID,frame:frame,point:point,title:title)
    }
}

// Each freeze owns its pending reads. Slow or unresponsive apps cannot hold
// up the overlay or multiply the save deadline by the number of marks.
final class SourceSamples: @unchecked Sendable {
    private let group = DispatchGroup()
    private let lock = NSLock()
    private var values = [CGPoint:CapturedSource]()
    private var tasks = [CGPoint:Task<Void,Never>]()

    // Start/cancel only on the main thread. The worker accesses values under lock.
    func request(_ point: CGPoint, read: @escaping @Sendable () -> CapturedSource?) {
        guard tasks[point] == nil else { return }
        group.enter()
        tasks[point] = Task.detached(priority:.userInitiated) { [self] in
            defer { group.leave() }
            guard !Task.isCancelled, let value = read(), !Task.isCancelled else { return }
            lock.withLock { values[point] = value }
        }
    }

    func ready() -> [CGPoint:CapturedSource] {
        _ = group.wait(timeout:.now() + .milliseconds(120))
        return lock.withLock { values }
    }

    func cancel() {
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
    }
}
