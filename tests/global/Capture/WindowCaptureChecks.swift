import AppKit

func checkWindowCapture() {
    // A synthetic display to the left and above the primary display.
    let display = CGRect(x: -180, y: -120, width: 180, height: 120)
    let back = CGRect(x: 15, y: 20, width: 110, height: 80)
    let front = CGRect(x: 55, y: 35, width: 60, height: 50)
    let covered = CGPoint(x: 60, y: 40)
    let exposed = CGPoint(x: 20, y: 25)
    let desktop = CGPoint(x: 5, y: 10)
    let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
    let normalLevel = Int(CGWindowLevelForKey(.normalWindow))

    func row(_ number: UInt32, _ rect: CGRect, owner: String = "Viewer",
             pid: Int32 = 123, layer: Int? = nil, alpha: Double = 1, sharing: UInt32 = 1) -> [String: Any] {
        [
            kCGWindowNumber as String: NSNumber(value: number),
            kCGWindowOwnerPID as String: NSNumber(value: pid),
            kCGWindowOwnerName as String: owner,
            kCGWindowName as String: "A synthetic private document title",
            kCGWindowLayer as String: NSNumber(value: layer ?? normalLevel),
            kCGWindowAlpha as String: NSNumber(value: alpha),
            kCGWindowSharingState as String: NSNumber(value: sharing),
            kCGWindowBounds as String: rect.offsetBy(dx: display.minX, dy: display.minY).dictionaryRepresentation
        ]
    }

    func snapshot(_ rows: [[String: Any]]) -> [WindowAnchor] {
        WindowAnchor.read(rows, display: display, ownPID: 432)
    }

    func source(_ point: CGPoint, _ before: [[String: Any]], _ after: [[String: Any]]? = nil) -> WindowSource? {
        WindowAnchor.source(at: point, in: WindowAnchor.verified(snapshot(before), snapshot(after ?? before)),
                            screen: display.size)
    }

    let main = row(1, back)
    let leading = row(2, front, owner: "Editor")
    let frozen = snapshot([leading,main])
    let target = WindowAnchor.probe(at:exposed,in:WindowAnchor.verified(frozen,frozen),screen:display.size)!
    precondition(target.pid == 123 && target.windowID == 1)
    precondition(target.point == CGPoint(x:-160,y:-95) && target.frame == back.offsetBy(dx:-180,dy:-120))
    var changed=main
    changed[kCGWindowName as String]="Another tab"
    let swapped=WindowAnchor.verified(frozen,snapshot([leading,changed]))
    precondition(WindowAnchor.probe(at:exposed,in:swapped,screen:display.size) == nil)
    precondition(WindowAnchor.source(at:exposed,in:swapped,screen:display.size)?.app == "Viewer")
    precondition(WindowAnchor.probe(at:covered,in:WindowAnchor.verified(frozen,snapshot([main])),screen:display.size) == nil)
    precondition(SourceProbe.address("file:///tmp/hello%20world.pdf")?.resource == "/tmp/hello world.pdf")
    let page=SourceProbe.address("https://example.org/path?q=secret#section")
    precondition(page?.resource == "https://example.org/path" && page?.shortened == true)
    for invalid in ["file://remote/share", "file:///tmp/a%0Ab", "javascript:void(0)", "mailto:x", "a.pdf",
                    "https://user:pass@example.org", "https://example.org/\n[task]"] {
        precondition(SourceProbe.address(invalid) == nil)
    }
    let samples=SourceSamples()
    samples.request(exposed) { CapturedSource(resource:"/tmp/test.pdf") }
    samples.request(exposed) { preconditionFailure("duplicate request") }
    precondition(samples.ready()[exposed]?.resource == "/tmp/test.pdf")
    samples.cancel()
    let library=WindowAnchor.read([row(16,back,pid:432)],display:display,ownPID:432,documents:[16])
    let checked=WindowAnchor.verified(library,library)
    precondition(WindowAnchor.source(at:exposed,in:checked,screen:display.size)==WindowSource(id:"432-16",app:"Huh?",rect:back))
    precondition(source(exposed, [main]) == WindowSource(id: "123-1", app: "Viewer", rect: back))
    precondition(source(covered, [leading, main]) == WindowSource(id: "123-2", app: "Editor", rect: front))
    precondition(source(exposed, [leading, main]) == WindowSource(id: "123-1", app: "Viewer", rect: nil, fragment: WindowFragment(frame: back, blockers: [front])))
    precondition(source(desktop, [leading, main]) == nil)
    let beyondScreen = CGPoint(x: -1, y: 30)
    let spanning = row(3, CGRect(x: -30, y: 20, width: 90, height: 60))
    precondition(source(exposed, [spanning]) == WindowSource(id: "123-3", app: "Viewer", rect: nil, fragment: WindowFragment(frame: CGRect(x: -30, y: 20, width: 90, height: 60), blockers: [])))
    precondition(source(beyondScreen, [spanning]) == nil)
    let touching = row(4, CGRect(x: back.maxX, y: 20, width: 30, height: 60))
    precondition(source(exposed, [touching, main])?.rect == back)
    let below = row(5, CGRect(x: 15, y: 30, width: 70, height: 110))
    precondition(source(covered, [below])?.rect == nil)

    let blockers = [
        row(6, front, layer: menuLevel),
        row(7, front, pid: 432),
        row(8, front, sharing: 0),
        row(9, front, alpha: 0.8),
        row(10, front, layer: Int(CGWindowLevelForKey(.desktopIconWindow)))
    ]
    for blocker in blockers {
        precondition(source(covered, [blocker, main]) == nil)
        precondition(source(exposed, [blocker, main])?.id == "123-1")
        precondition(source(exposed, [blocker, main])?.rect == nil)
    }
    precondition(source(covered, [row(11, front, layer: menuLevel, alpha: 0), main])?.rect == back)

    let moved = row(1, back.offsetBy(dx: 1, dy: 0))
    precondition(source(exposed, [main], [moved]) == nil)
    let resized = row(1, back.insetBy(dx: 0, dy: 1))
    precondition(source(exposed, [main], [resized]) == nil)
    precondition(source(covered, [leading, main], [main, leading]) == nil)
    precondition(source(covered, [leading, main], [main]) == nil)
    precondition(source(covered, [main], [leading, main]) == nil)
    precondition(source(exposed, [leading, main], [main])?.rect == nil)
    precondition(source(exposed, [main], [touching, main])?.rect == back)
    let shiftedDisplay = display.offsetBy(dx: 5, dy: 0)
    let shiftedWindow = WindowAnchor.read([row(1, back.offsetBy(dx: 5, dy: 0))], display: shiftedDisplay, ownPID: 432)
    let shifted = WindowAnchor.verified(snapshot([main]), shiftedWindow)
    precondition(WindowAnchor.source(at: exposed, in: shifted, screen: display.size) == nil)

    let live = snapshot([main])
    precondition(WindowAnchor.at(exposed, in: live) == "123-1")
    precondition(WindowAnchor.source(at: exposed, in: live, screen: display.size) == nil)
    precondition(WindowAnchor.source(at: exposed, in: WindowAnchor.verified(live, live),
                                     screen: CGSize(width: display.width + 1, height: display.height)) == nil)
    precondition(WindowAnchor.at(covered, in: snapshot([blockers[0], main])) == nil)
    precondition(source(exposed, [], [main]) == nil)
    precondition(source(exposed, [main], []) == nil)
    var malformed = main
    malformed.removeValue(forKey: kCGWindowBounds as String)
    precondition(source(exposed, [malformed, main]) == nil)

    let capture = source(covered, [leading, main])!
    let data = try! JSONEncoder().encode(capture)
    precondition(!String(decoding: data, as: UTF8.self).contains("private document title"))
    precondition(try! JSONDecoder().decode(WindowSource.self, from: data) == capture)
}
