import AppKit
import SwiftUI

extension LibraryWindowDriver {
    func checkSettingsAndHistory(navigation: HistoryList, defaults: UserDefaults, batchDir: URL, controller: NSHostingController<HomeView>, bridge: Bridge) throws {
        click(710)
        precondition(prefs.pane == .general)
        window.setContentSize(CGSize(width:1300,height:746))
        settle()
        checkSettingsNavigation(sidebarWidth:194)
        try renderPage("宽窗设置")
        window.setContentSize(CGSize(width:1120,height:740))
        settle()
        checkSettingsNavigation(sidebarWidth:194)
        // AppKit resamples Dock images. Compare the tile, hook and dot in sRGB instead of TIFF bytes.
        func iconColors(_ image:NSImage)->[CGFloat] {
            let bitmap=NSBitmapImageRep(data:image.tiffRepresentation!)!
            return [(0.19,0.5),(0.5,0.5),(0.5,0.68)].flatMap { x,y -> [CGFloat] in
                let color=bitmap.colorAt(x:Int(Double(bitmap.pixelsWide)*x),y:Int(Double(bitmap.pixelsHigh)*y))!.usingColorSpace(.sRGB)!
                return [color.redComponent,color.greenComponent,color.blueComponent]
            }
        }
        let iconSamples=AppIcon.allCases.map { iconColors($0.image) }
        for (i,icon) in AppIcon.allCases.enumerated() {
            click(155,x:342+105*CGFloat(i))
            precondition(prefs.appIcon==icon && defaults.string(forKey:"appIcon")==icon.rawValue)
            let actual=iconColors(NSApp.applicationIconImage)
            let distances=iconSamples.map { sample in zip(sample,actual).reduce(CGFloat.zero) { $0+abs($1.0-$1.1) } }
            precondition(distances.firstIndex(of:distances.min()!)==i,"Unexpected Dock icon for \(icon)")
        }
        precondition(Preferences(defaults:defaults).appIcon == .classic)
        click(155,x:657)
        precondition(prefs.appIcon == .blueberry && prefs.pane == .general)
        print("Icons: F4 default and fallback, seven unique resources, stable clicks, application icon and persistence OK")
        click(186)
        precondition(prefs.pane==nil && navigation.filter == .all && navigation.selection==batchDir && navigation.query=="为什么")
        navigation.query=""
        settle()
        // The two frame thumbnails are beside the individual checkboxes.
        try renderPage("GroupedLibrary",window)
        click(188,x:244)
        click(294,x:244,flags:.command)
        precondition(navigation.selected.count==2)
        click(188,x:244,flags:.shift)
        precondition(navigation.selected.count==2)
        key(0,"A",[.command,.shift])
        precondition(navigation.selected.isEmpty)
        key(0,"a",.command)
        precondition(navigation.selected.count==navigation.groups.count && navigation.selected.count>=2)
        key(51,"\u{7f}",.command)
        precondition(navigation.removal?.count==navigation.selected.count)
        navigation.removal=nil
        key(53,"\u{1b}")
        precondition(navigation.selected.count==1)
        key(49," ")
        precondition(window.pictureWindow != nil)
        window.pictureWindow?.close()
        key(126,"\u{f700}",.command)
        key(125,"\u{f701}",.shift)
        precondition(navigation.selected.count==2)
        key(51,"\u{7f}")
        precondition(navigation.removal?.count==2)
        navigation.removal=nil
        key(117,"\u{f728}")
        precondition(navigation.removal?.count==2)
        navigation.removal=nil
        let field=NSTextView(frame:NSRect(x:5,y:5,width:120,height:30))
        field.string="text"
        controller.view.addSubview(field)
        window.makeFirstResponder(field)
        key(0,"a",.command)
        precondition(field.selectedRange().length==4 && navigation.selected.count==2)
        key(51,"\u{7f}")
        precondition(navigation.removal==nil)
        window.makeFirstResponder(nil)
        field.removeFromSuperview()
        print("Keyboard: visible select-all, navigation, range, escape, both delete actions and field isolation OK")
        window.setContentSize(CGSize(width:865,height:590))
        settle()
        click(380)
        precondition(prefs.pane == .presets)
        prefs.wheelStyle = .native
        settle()
        try renderPage("紧凑导航")
        click(560)
        precondition(prefs.pane == .general)
        checkSettingsNavigation(sidebarWidth:64)
        click(30)
        click(452,x:110)
        precondition(prefs.pane == .packs)
        click(380,x:110)
        precondition(prefs.pane == .presets)
        try renderPage("NarrowCards")
        click(560,x:110)
        precondition(prefs.pane == .general)
        checkSettingsNavigation(sidebarWidth:194)
        print("Settings: fixed tab positions and mouse selection at 1300×746, 1120×740 and 865×590 with both sidebar states")
        for pane in Pane.allCases {
            prefs.pane=pane
            settle()
            precondition(controller.view.fittingSize.width <= 865)
            try renderPage(pane.rawValue)
        }
        prefs.wheelStyle=prefs.packs["study"]!.style
        prefs.pane=nil
        window.orderOut(nil)
        if ProcessInfo.processInfo.environment["HUH_TEST_PREVIEWS"] != nil {
            let empty=HomeView(prefs:prefs,history:HistoryList(store:defaults),bridge:bridge,capture:{},practice:{},records:{})
            let welcome=LibraryWindow(contentViewController:NSHostingController(rootView:empty))
            welcome.setContentSize(CGSize(width:865,height:590))
            welcome.setFrameOrigin(NSPoint(x:-4500,y:0))
            welcome.orderBack(nil)
            settle()
            try renderPage("Welcome",welcome)
            welcome.orderOut(nil)
        }
    }

    func checkReview(mark: Mark, batch: [Mark], folder: URL, batchDir: URL, bridge: Bridge) throws {
        var goal=mark, sources=batch
        goal.sourceApp="Preview"
        goal.sourceAppVerified=true
        goal.source=CapturedSource(title:"Report.pdf",resource:"/Examples/Report.pdf",role:"AXStaticText")
        goal.intent=IntentTemplate.examples[0].bound
        sources[0].intent=IntentTemplate.examples[1].bound
        sources[1].intent=IntentTemplate.examples[2].bound
        let samples=[HistoryGroup(id:folder,marks:[goal]),HistoryGroup(id:batchDir,marks:sources)]
        var outgoing=Outgoing(groups:samples,limit:.regions,context:TaskContext(samples,mode:.balanced))
        outgoing.override = .regions
        outgoing.sourceOverride=true
        let review=NSHostingController(rootView:CopyReview(bridge:bridge,item:outgoing))
        let sheet=EditingWindow(contentViewController:review)
        let reviewSize=review.view.fittingSize
        print("Review size",reviewSize)
        precondition(reviewSize.width <= 810 && reviewSize.height <= 590)
        sheet.setContentSize(reviewSize)
        sheet.setFrameOrigin(NSPoint(x:-4500,y:0))
        sheet.appearance=NSAppearance(named:.aqua)
        sheet.orderBack(nil)
        settle()
        review.view.layoutSubtreeIfNeeded()
        sheet.displayIfNeeded()
        if let path=ProcessInfo.processInfo.environment["HUH_TEST_PREVIEWS"] {
            let view=review.view
            let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:bitmap)
            try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path).appendingPathComponent("Review.png"))
        }
        sheet.orderOut(nil)
        outgoing.copyMode = .plugin
        let pluginReview=EditingWindow(contentViewController:NSHostingController(rootView:CopyReview(bridge:bridge,item:outgoing)))
        let pluginSize=pluginReview.contentView!.fittingSize
        precondition(pluginSize.width<=810 && pluginSize.height<=590)
        pluginReview.setContentSize(pluginSize)
        pluginReview.setFrameOrigin(NSPoint(x:-4500,y:0))
        pluginReview.orderBack(nil)
        settle()
        try renderPage("PluginReview",pluginReview)
        pluginReview.orderOut(nil)
        print("Home: stable sidebar targets, settings and multi-group review sizing OK")
    }
}
