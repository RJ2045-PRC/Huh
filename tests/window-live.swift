import AppKit

@main struct Probe {
    @MainActor static func main() async {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        guard CGPreflightScreenCaptureAccess() else { print("SKIP: recording permission unavailable"); return }
        guard let screen = NSScreen.screens.first else { print("SKIP: no display"); return }
        let back = NSWindow(contentRect: CGRect(x: screen.visibleFrame.minX + 24, y: screen.visibleFrame.minY + 24, width: 360, height: 240), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        let front = NSWindow(contentRect: CGRect(x: back.frame.midX, y: back.frame.minY, width: 180, height: 240), styleMask: .borderless, backing: .buffered, defer: false)
        for (win, color) in [(back, NSColor.red), (front, NSColor.blue)] {
            win.backgroundColor = color
            win.isOpaque = true
            win.hasShadow = true
            win.orderFrontRegardless()
            win.display()
        }
        front.setFrameOrigin(NSPoint(x: back.frame.midX, y: back.frame.minY))
        front.order(.above, relativeTo: back.windowNumber)
        defer { front.orderOut(nil); back.orderOut(nil) }
        try? await Task.sleep(for: .milliseconds(350))
        let number = CGWindowID(back.windowNumber)
        func bounds() -> CGRect {
            let row = (CGWindowListCopyWindowInfo(.optionIncludingWindow, number) as! [[String: Any]])[0]
            return CGRect(dictionaryRepresentation: row[kCGWindowBounds as String] as! NSDictionary)!
        }
        let id = "\(getpid())-\(number)"
        let old = bounds()
        precondition(old.height > 100)
        print("document frame in points", old.size)
        let frontNumber = CGWindowID(front.windowNumber)
        let frontRows = CGWindowListCopyWindowInfo(.optionIncludingWindow, frontNumber) as! [[String: Any]]
        let frontFrame = CGRect(dictionaryRepresentation: frontRows[0][kCGWindowBounds as String] as! NSDictionary)!
        precondition(old.intersection(frontFrame).width == 180)
        let frontImage = await SingleWindowCapture.image(id: "\(getpid())-\(frontNumber)", frame: frontFrame, scale: 1)!
        let blue = NSBitmapImageRep(cgImage:frontImage).colorAt(x:40,y:50)!.usingColorSpace(.sRGB)!
        precondition(blue.blueComponent > 0.7 && blue.redComponent < 0.45)
        let wrongOwner = await SingleWindowCapture.image(id: "\(getpid()+1)-\(number)", frame: old, scale: 1)
        precondition(wrongOwner == nil)
        print("front window is blue and covers half of target; wrong PID rejected")
        func probe(_ label: String, _ rect: CGRect, _ scale: CGFloat) async {
            guard let image = await SingleWindowCapture.image(id: id, frame: rect, scale: scale) else { fatalError("nil for \(label)") }
            let bitmap = NSBitmapImageRep(cgImage: image)
            for x in [image.width / 8, 7 * image.width / 8] {
                let color = bitmap.colorAt(x: x, y: image.height / 2)!.usingColorSpace(.sRGB)!
                precondition(color.redComponent > 0.85 && color.greenComponent < 0.4 && color.blueComponent < 0.3 && color.alphaComponent > 0.9)
            }
            print("\(label): \(image.width)x\(image.height), samples red")
        }
        let cover = NSWindow(contentRect: back.frame.insetBy(dx: -4, dy: -4), styleMask: .borderless, backing: .buffered, defer: false)
        cover.level = .screenSaver
        cover.backgroundColor = .gray
        cover.isOpaque = true
        cover.orderFrontRegardless()
        cover.display()
        defer { cover.orderOut(nil) }
        try? await Task.sleep(for: .milliseconds(150))
        await probe("occluded under freeze overlay", old, screen.backingScaleFactor)
        cover.orderOut(nil)
        back.setFrameOrigin(NSPoint(x: screen.frame.minX - 64, y: back.frame.minY))
        try? await Task.sleep(for: .milliseconds(120))
        let moved = bounds()
        precondition(moved.minX < 0)
        let stale = await SingleWindowCapture.image(id: id, frame: old, scale: 1)
        precondition(stale == nil)
        await probe("offscreen portion", moved, 1)
        print("stale geometry rejected")
    }
}
