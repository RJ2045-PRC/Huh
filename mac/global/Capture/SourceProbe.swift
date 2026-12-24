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

    private static func sameWindow(_ pid:pid_t,_ windowID:CGWindowID,_ frame:CGRect,_ title:String?) -> Bool {
        guard let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow,windowID) as? [[String:Any]],
              rows.count == 1, let row = rows.first,
              row[kCGWindowOwnerPID as String] as? pid_t == pid,
              row[kCGWindowNumber as String] as? CGWindowID == windowID,
              row[kCGWindowIsOnscreen as String] as? Bool == true,
              row[kCGWindowName as String] as? String == title,
              let bounds = row[kCGWindowBounds as String] as? NSDictionary else { return false }
        return CGRect(dictionaryRepresentation: bounds) == frame
    }

    // Geometry only. Do not ask for the label, value, document or web address.
    // Query the captured application directly so the freeze overlay cannot win.
    struct Control {
        let frame:CGRect
        let role:String
        let subrole:String?
        let depth:Int
    }
    static func controlFrames(_ source:SourceTarget)->[CGRect] {
        controls(source).sorted { a,b in
            func rank(_ c:Control)->Int { ["AXImage","AXToolbar","AXGroup"].contains(c.role) ? 10+c.depth : c.depth }
            return rank(a)<rank(b)
        }.map(\.frame)
    }
    static func controls(_ source:SourceTarget)->[Control] {
        let pid=source.pid,point=source.point,frame=source.frame
        guard pid>0,source.windowID != 0,frame.contains(point),!Task.isCancelled,
              AXIsProcessTrusted(),sameWindow(pid,source.windowID,frame,source.title) else { return [] }
        let app=AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,0.06)
        var hit:AXUIElement?
        guard AXUIElementCopyElementAtPosition(app,Float(point.x),Float(point.y),&hit) == .success,
              let hit,let window=element(hit,kAXWindowAttribute),bounds(window)==frame,
              let windows=attribute(app,kAXWindowsAttribute) as? [AXUIElement],
              windows.filter({ bounds($0)==frame }).count==1 else { return [] }
        let roles:Set<String>=["AXButton","AXMenuButton","AXCheckBox","AXRadioButton","AXPopUpButton",
            "AXLink","AXImage","AXTab","AXTextField","AXComboBox","AXSlider","AXCell","AXRow","AXSwitch",
            "AXDisclosureTriangle","AXSegmentedControl","AXToolbar","AXGroup","AXSearchField"]
        var result=[Control](),current:AXUIElement?=hit
        for depth in 0..<7 {
            guard !Task.isCancelled,let node=current,!CFEqual(node,window) else { break }
            let subrole=attribute(node,kAXSubroleAttribute) as? String
            if subrole == kAXSecureTextFieldSubrole { return [] }
            let role=attribute(node,kAXRoleAttribute) as? String ?? ""
            if roles.contains(role),let rect=bounds(node),rect.contains(point),frame.contains(rect),
               rect.width>=8,rect.height>=8,rect.width*rect.height < frame.width*frame.height*0.65,
               result.last.map({rect.insetBy(dx:-1,dy:-1).contains($0.frame)}) ?? true,
               !result.contains(where:{ControlBoxes.near($0.frame,rect)}) {
                // Text nodes often expose only the ink. Prefer their enclosing button.
                result.append(Control(frame:rect,role:role,subrole:subrole,depth:depth))
            }
            current=element(node,kAXParentAttribute)
        }
        return !Task.isCancelled && sameWindow(pid,source.windowID,frame,source.title) ? result : []
    }

    static func read(pid: pid_t, windowID: CGWindowID, frame: CGRect, point: CGPoint, title: String?) -> CapturedSource? {
        guard pid > 0, pid != getpid(), windowID != 0, frame.contains(point), !Task.isCancelled else { return nil }
        guard sameWindow(pid,windowID,frame,title) else { return nil }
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
        guard !Task.isCancelled, sameWindow(pid,windowID,frame,title) else { return nil }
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
