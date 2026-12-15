import AppKit

final class ExitPins {
    private var panel: NSPanel?
    private var monitor: Any?
    private var timeout: Timer?
    private var change: NSObjectProtocol?
    private var activation: NSObjectProtocol?
    func clear() {
        timeout?.invalidate(); timeout = nil
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        if let change { NSWorkspace.shared.notificationCenter.removeObserver(change); self.change = nil }
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation); self.activation = nil }
        panel?.orderOut(nil); panel = nil
    }
    func show(_ marks: [Mark], on screen: NSScreen) {
        clear()
        let windows = WindowAnchor.visible(on:screen)
        let visible = marks.filter {
            $0.windowID != nil && $0.windowID == WindowAnchor.at($0.point,in:windows)
        }
        guard !visible.isEmpty else { return }
        let w = NSPanel(contentRect:screen.frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        w.level = .floating; w.hasShadow = false; w.isOpaque = false; w.backgroundColor = .clear
        w.ignoresMouseEvents = true; w.hidesOnDeactivate = false
        w.collectionBehavior = [.fullScreenAuxiliary,.ignoresCycle,.stationary]
        let view = NSImageView(frame:CGRect(origin:.zero,size:screen.frame.size))
        view.image = NSImage(size:screen.frame.size, flipped:true) { _ in
            for mark in visible {
                let x=max(0,min(screen.frame.width-24,mark.point.x-12))
                let y=max(0,min(screen.frame.height-24,mark.point.y-12))
                let frame=CGRect(x:x,y:y,width:24,height:24)
                MarkIcon.backing(frame)
                MarkIcon.draw(mark,in:frame.insetBy(dx:2,dy:2))
            }
            return true
        }
        w.contentView = view; panel = w; w.orderFrontRegardless()
        monitor = NSEvent.addGlobalMonitorForEvents(matching:[.scrollWheel,.leftMouseDown,.rightMouseDown,.otherMouseDown,.leftMouseDragged]) { [weak self] _ in self?.clear() }
        change = NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.activeSpaceDidChangeNotification,object:nil,queue:.main) { [weak self] _ in self?.clear() }
        let panelID="\(ProcessInfo.processInfo.processIdentifier)-\(w.windowNumber)"
        activation = NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main) { [weak self] _ in
            // The transparent, screen-sized feedback panel sits above its own targets.
            let current = WindowAnchor.visible(on:screen).filter { $0.id != panelID }
            if visible.contains(where:{ WindowAnchor.at($0.point,in:current) != $0.windowID }) {
                self?.clear()
            }
        }
        timeout = Timer.scheduledTimer(withTimeInterval:3,repeats:false) { [weak self] _ in self?.clear() }
    }
}
