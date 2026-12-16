import AppKit

// Sampled on Ping, not when a historical record is copied. Never a replacement
// for the original point, pixels or a user-authored instruction.
struct CapturedSource: Codable, Equatable {
    var title: String?
    var resource: String?
    var role: String?
    var label: String?
    var bundleID: String?
    var observedAt = Date()
    var shortened = false

    var hasDetails: Bool { title != nil || resource != nil || role != nil || label != nil }
}

enum SourceProbe {
    // Only document/web-area addresses qualify. A link under the pointer is
    // usually a destination, not the page being marked.
    static func address(_ raw: String) -> (resource: String, shortened: Bool)? {
        guard !raw.isEmpty, raw.utf8.count <= 4096, !raw.contains(where: { $0.isNewline }),
              raw.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        if raw.hasPrefix("/") && !raw.hasPrefix("//") { return (raw, false) }
        guard var parts = URLComponents(string: raw), let scheme = parts.scheme?.lowercased(),
              parts.user == nil, parts.password == nil else { return nil }
        if scheme == "file" {
            guard ["", "localhost"].contains(parts.host?.lowercased() ?? ""),
                  parts.port == nil, parts.query == nil, parts.fragment == nil,
                  parts.path.hasPrefix("/"), !parts.path.hasPrefix("//"),
                  parts.path.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
            return (parts.path, false)
        }
        guard ["http","https"].contains(scheme), let host = parts.host, !host.isEmpty else { return nil }
        let shortened = parts.query != nil || parts.fragment != nil
        parts.query = nil
        parts.fragment = nil
        guard let address = parts.string else { return nil }
        return (address, shortened)
    }

    static func read(pid: pid_t, windowID: CGWindowID, frame: CGRect, point: CGPoint, title: String?) -> CapturedSource? {
        guard pid > 0, pid != getpid(), windowID != 0, frame.contains(point), !Task.isCancelled else { return nil }
        func sameWindow() -> Bool {
            guard let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow,windowID) as? [[String:Any]],
                  rows.count == 1, let row = rows.first,
                  row[kCGWindowOwnerPID as String] as? pid_t == pid,
                  row[kCGWindowNumber as String] as? CGWindowID == windowID,
                  row[kCGWindowIsOnscreen as String] as? Bool == true,
                  row[kCGWindowName as String] as? String == title,
                  let bounds = row[kCGWindowBounds as String] as? NSDictionary else { return false }
            return CGRect(dictionaryRepresentation: bounds) == frame
        }
        guard sameWindow() else { return nil }
        var result = CapturedSource(title: shortLabel(title), bundleID: NSRunningApplication(processIdentifier:pid)?.bundleIdentifier)
        guard AXIsProcessTrusted() else { return result }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.08)
        var hit: AXUIElement?
        AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit)
        // Avoid resolving an overlapping window with the same dimensions by
        // asking the target process for its unique matching window.
        guard let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        let matching = windows.filter { bounds($0) == frame }
        guard matching.count == 1, let window = matching.first else { return result }
        if let hit {
            let parent = element(hit, kAXWindowAttribute)
            if CFEqual(hit,window) || parent.map({ CFEqual($0,window) }) == true {
                inspect(hit, window: window, result: &result)
            }
        }
        if result.resource == nil {
            let doc = attribute(window,kAXDocumentAttribute)
            if let raw = (doc as? URL)?.absoluteString ?? doc as? String, let address = address(raw) {
                result.resource = address.resource
                result.shortened = address.shortened
            }
        }
        guard !Task.isCancelled, sameWindow() else { return nil }
        return result
    }

    private static func inspect(_ hit: AXUIElement, window: AXUIElement, result: inout CapturedSource) {
        let role = attribute(hit,kAXRoleAttribute) as? String
        // Do not collect editable values, selections, passwords or document bodies.
        if attribute(hit,kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole { return }
        result.role = role
        if let role, ["AXButton","AXCheckBox","AXRadioButton","AXMenuButton","AXPopUpButton","AXTab"].contains(role) {
            result.label = shortLabel(attribute(hit,kAXTitleAttribute) as? String)
                ?? shortLabel(attribute(hit,kAXDescriptionAttribute) as? String)
        }
        var current: AXUIElement? = hit
        for _ in 0..<16 {
            guard let node = current, !CFEqual(node,window), !Task.isCancelled else { break }
            if attribute(node,kAXRoleAttribute) as? String == "AXWebArea" {
                let url = attribute(node,kAXURLAttribute)
                if let raw = (url as? URL)?.absoluteString ?? url as? String, let address = address(raw) {
                    result.resource = address.resource
                    result.shortened = address.shortened
                }
            }
            current = element(node,kAXParentAttribute)
        }
    }

    private static func shortLabel(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in:.whitespacesAndNewlines),
              !value.isEmpty, value.count <= 200, !value.contains("://"),
              value.rangeOfCharacter(from:.controlCharacters) == nil else { return nil }
        return value
    }
    private static func attribute(_ node: AXUIElement,_ name: String) -> CFTypeRef? {
        guard !Task.isCancelled else { return nil }
        AXUIElementSetMessagingTimeout(node,0.08)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node,name as CFString,&value) == .success else { return nil }
        return value
    }
    private static func element(_ node: AXUIElement,_ name: String) -> AXUIElement? {
        guard let value = attribute(node,name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
    private static func bounds(_ window: AXUIElement) -> CGRect? {
        var frame = CGRect.zero
        guard let position = attribute(window,kAXPositionAttribute), CFGetTypeID(position) == AXValueGetTypeID(),
              let size = attribute(window,kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID(),
              AXValueGetValue(position as! AXValue,.cgPoint,&frame.origin),
              AXValueGetValue(size as! AXValue,.cgSize,&frame.size) else { return nil }
        return frame
    }
}
