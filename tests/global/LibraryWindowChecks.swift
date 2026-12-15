import AppKit
import SwiftUI

extension PracticeRecords {
    func checkLibraryWindow(_ draft: DraftRecords, prefs: Preferences, defaults: UserDefaults, profile: WheelProfile, manifestURL: URL, league: SignalStyle) throws {
        let batchDir = draft.batchDir
        // Send clicks only to this off-screen window. Keep the navigation targets stationary.
        let navigation=HistoryList(store:defaults)
        let bridge=Bridge(store:defaults)
        navigation.refresh(archive)
        navigation.selection=batchDir
        navigation.query="为什么"
        let home=HomeView(prefs:prefs,history:navigation,bridge:bridge,capture:{},practice:{},records:{})
        let controller=NSHostingController(rootView:home)
        let window=LibraryWindow(contentViewController:controller)
        window.initialFirstResponder=window.contentView
        window.setContentSize(CGSize(width:1120,height:740))
        window.setFrameOrigin(NSPoint(x:-4500,y:0))
        window.orderBack(nil)
        let ui = LibraryWindowDriver(window: window, prefs: prefs)
        ui.settle()
        precondition(navigation.visible(bridge).contains { $0.id==batchDir })
        ui.key(0,"a",.command)
        precondition(navigation.selected==Set(navigation.visible(bridge).map(\.id)) && !(window.firstResponder is NSTextView))
        ui.key(3,"f",.command)
        ui.settle()
        ui.key(0,"a",.command)
        precondition((window.firstResponder as? NSTextView)?.selectedRange().length==3)
        ui.key(36,"\r")
        ui.settle()
        precondition(!(window.firstResponder is NSTextView))
        try ui.checkGallery(navigation: navigation, archive: archive, profile: profile, manifestURL: manifestURL, league: league)
        try ui.checkSettingsAndHistory(navigation: navigation, defaults: defaults, batchDir: batchDir, controller: controller, bridge: bridge)
        try ui.checkReview(mark: mark, batch: draft.batch, folder: folder, batchDir: batchDir, bridge: bridge)
        try ui.checkWheelEditorGestures()
    }
}

struct LibraryWindowDriver {
    let window: LibraryWindow
    let prefs: Preferences

    func settle() { RunLoop.main.run(until:Date().addingTimeInterval(0.18)) }
    func click(_ y:CGFloat,x:CGFloat=32,flags:NSEvent.ModifierFlags=[],in sheet:NSWindow?=nil,nativeTracking:Bool=false) {
        let window=sheet ?? window
        let point=NSPoint(x:x,y:window.contentView!.bounds.height-y)
        func event(_ type:NSEvent.EventType)->NSEvent {
            NSEvent.mouseEvent(with:type,location:point,modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,
                               windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
        }
        if nativeTracking {
            // Native controls can wait for the mouse-up synchronously during mouse-down.
            NSApp.postEvent(event(.leftMouseUp),atStart:true)
            window.sendEvent(event(.leftMouseDown))
            if let up=NSApp.nextEvent(matching:.leftMouseUp,until:.distantPast,inMode:.default,dequeue:false),
               up.windowNumber==window.windowNumber,up.locationInWindow==point {
                _=NSApp.nextEvent(matching:.leftMouseUp,until:.distantPast,inMode:.default,dequeue:true)
                window.sendEvent(up)
            }
        } else {
            window.sendEvent(event(.leftMouseDown))
            window.sendEvent(event(.leftMouseUp))
        }
        settle()
    }
    func key(_ code:UInt16,_ chars:String,_ flags:NSEvent.ModifierFlags=[]) {
        let e=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,
                               windowNumber:window.windowNumber,context:nil,characters:chars,charactersIgnoringModifiers:chars,
                               isARepeat:false,keyCode:code)!
        if !window.performKeyEquivalent(with:e) { window.sendEvent(e) }
    }
    func pageBitmap(_ host:NSWindow?=nil)->NSBitmapImageRep {
        let view=(host ?? window).contentView!
        let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
        view.cacheDisplay(in:view.bounds,to:bitmap)
        return bitmap
    }
    func renderPage(_ name:String,_ host:NSWindow?=nil) throws {
        guard let path=ProcessInfo.processInfo.environment["HUH_TEST_PREVIEWS"] else { return }
        let bitmap=pageBitmap(host)
        if let host,let context=NSGraphicsContext(bitmapImageRep:bitmap) {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current=context
            host.effectiveAppearance.performAsCurrentDrawingAppearance {
                NSColor.windowBackgroundColor.setFill()
                NSRect(origin:.zero,size:bitmap.size).fill(using:.destinationOver)
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        let file=URL(fileURLWithPath:path).appendingPathComponent(name+".png")
        try bitmap.representation(using:.png,properties:[:])!.write(to:file)
    }
    // SwiftUI draws these labels directly. Scan from empty space without assuming a theme or display scale.
    func firstEdge(_ xs:Range<Int>,y:Int)->Int {
        let bitmap=pageBitmap()
        let scale=CGFloat(bitmap.pixelsWide)/window.contentView!.bounds.width
        func pixel(_ x:Int)->NSColor? {
            bitmap.colorAt(x:Int(CGFloat(x)*scale),y:Int(CGFloat(y)*scale))
        }
        let background=pixel(xs.lowerBound)
        guard let edge=xs.first(where:{ pixel($0) != background }) else { preconditionFailure("Missing edge at y=\(y)") }
        return edge
    }
    func checkPageTitle() {
        // At 1120 pt the 760 pt column starts at 277.5 pt. Allow for the first glyph's side bearing.
        let x=firstEdge(206..<320,y:35)
        precondition((276...289).contains(x),"Misaligned page title at \(x)")
    }
    func settingsTabs(in view:NSView)->NSSegmentedControl? {
        if let tabs=view as? NSSegmentedControl,tabs.segmentCount==Pane.settings.count { return tabs }
        return view.subviews.lazy.compactMap { settingsTabs(in:$0) }.first
    }
    func checkSettingsNavigation(sidebarWidth:CGFloat) {
        let content=window.contentView!
        func tabs()->NSSegmentedControl {
            guard let control=settingsTabs(in:content) else { preconditionFailure("Missing Settings tabs") }
            return control
        }
        let initial=tabs()
        let frame=initial.convert(initial.bounds,to:nil)
        let width=content.bounds.width
        let paneWidth=width-sidebarWidth-1 // Sidebar divider.
        let expectedRight=width-22-max(0,(paneWidth-44-760)/2)
        precondition(abs(frame.maxX-expectedRight)<4,"Settings tabs at \(frame.maxX), expected near \(expectedRight) (window \(width))")
        let indices=Pane.settings.indices
        precondition(indices.allSatisfy { initial.label(forSegment:$0)==Pane.settings[$0].rawValue })
        for index in Array(indices)+Array(indices.reversed()) {
            let x=frame.minX+frame.width*(CGFloat(index)+0.5)/CGFloat(indices.count)
            click(content.bounds.height-frame.midY,x:x,nativeTracking:true)
            let current=tabs()
            precondition(prefs.pane==Pane.settings[index] && current.selectedSegment==index,
                         "Settings tab \(Pane.settings[index].rawValue) did not select (window \(width), sidebar \(sidebarWidth))")
            precondition(current.convert(current.bounds,to:nil)==frame,
                         "Settings tabs moved after selecting \(Pane.settings[index].rawValue) (window \(width), sidebar \(sidebarWidth))")
        }
    }
}
