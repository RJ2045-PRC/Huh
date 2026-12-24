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
        navigation.taskForm=TaskForm(records:[batchDir])
        ui.settle(); ui.settle()
        guard let sheet=window.attachedSheet,let editor=sheet.firstResponder as? NSTextView else {
            preconditionFailure("Task name field did not receive focus")
        }
        editor.insertText("交互复核",replacementRange:editor.selectedRange())
        ui.settle()
        try ui.renderPage("TaskEditor",sheet)
        let bounds=sheet.contentView!.bounds
        ui.click(bounds.height-32,x:bounds.width-48,in:sheet,nativeTracking:true)
        ui.settle()
        guard let task=navigation.activeTask else { preconditionFailure("Task creation failed") }
        precondition(task.name=="交互复核" && navigation.visible(bridge).map(\.id)==[batchDir] && window.attachedSheet==nil)
        try ui.renderPage("TaskLibrary")
        func findCard(_ view:NSView)->MarkCard? {
            if let card=view as? MarkCard { return card }
            return view.subviews.lazy.compactMap(findCard).first
        }
        try MainActor.assumeIsolated {
            for size in [CGSize(width:865,height:590), CGSize(width:1120,height:740)] {
                window.setContentSize(size)
                ui.settle()
                precondition(findCard(window.contentView!)==nil && window.pictureWindow==nil)
                let point=CGPoint(x:size.width-200,y:size.height/2)
                let hit=window.contentView!.hitTest(point)
                ui.click(size.height/2,x:size.width-200)
                guard let viewer=window.pictureWindow,let reader=viewer.reader else { preconditionFailure("Screenshot click did not open reader \(size), hit \(String(describing:hit))") }
                precondition(reader.task==task.id && reader.pages.count==1 && findCard(viewer.contentView!)==nil)
                if size.width==1120 {
                    try ui.renderPage("Reader",viewer)
                    let width=viewer.frame.width
                    viewer.toggleSidebar()
                    ui.settle()
                    precondition(abs(viewer.frame.width-width)<1)
                    reader.browse(nil)
                    ui.settle()
                    try ui.renderPage("ReaderSidebar",viewer)
                    let id=reader.current
                    let step=reader.position==0 ? 1 : -1
                    reader.step(step)
                    precondition(reader.current != id && viewer.recordID==reader.current)
                    reader.reverse()
                    reader.step(step)
                    precondition(reader.current==id && navigation.activeTask?.id==task.id)
                }
                viewer.close()
                ui.settle()
            }
        }
        print("Checked clean previews at both sizes, click, page, reverse, and independent reader scope")
        let frame=navigation.groups.first { $0.id==batchDir }!
        navigation.clearChecked()
        navigation.saveTask(TaskForm(),name:"另一个任务")
        let other=navigation.activeTask!
        let invalid=MarkTransfer(session:UUID(),keys:[frame.key(1)])
        precondition(!navigation.accept([invalid],into:other.id))
        navigation.openTask(task.id)
        ui.settle()
        window.showRecordPicture(frame)
        MainActor.assumeIsolated {
            let book=window.pictureWindow!.reader!
            precondition(book.move([MarkTransfer(session:navigation.dragSession,keys:[frame.key(1)])],into:other))
            precondition(book.indices(frame)==[0])
            book.browse(other.id)
            precondition(book.indices(frame)==[1])
        }
        window.pictureWindow!.close()
        navigation.openTask(task.id)
        precondition(navigation.indices(frame)==[0] && navigation.destination==other.id)
        navigation.toggle([frame.key(0)])
        navigation.openTask(other.id)
        precondition(navigation.indices(frame)==[1])
        navigation.toggle([frame.key(1)])
        precondition(navigation.batch(navigation.visible(bridge)).first?.marks.count==2)
        navigation.toggle([frame.key(0)])
        let subset=navigation.batch(navigation.visible(bridge))
        precondition(subset.count==1 && subset[0].numbers==[2])
        var item=Outgoing(groups:subset,limit:.regions,context:TaskContext(subset,mode:.balanced))
        item.override = .regions
        let files=try item.exportImages()
        precondition(files.count==1 && item.text.contains(files[0].path) && item.illustrated[0].part.numbers==[2])
        let again=HistoryList(store:defaults)
        precondition(again.owner(frame,0)==task.id && again.owner(frame,1)==other.id && again.destination==other.id)
        navigation.clearChecked()
        navigation.deleteTask(other)
        navigation.deleteTask(task)
        print("Checked split frame across tasks, persisted ownership, exported #2 and verified the copied path")
        navigation.query="为什么"
        navigation.selection=batchDir
        ui.settle()
        print("Task sheet: keyboard focus, save, task filter and non-destructive removal OK")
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
