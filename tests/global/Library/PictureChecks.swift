import AppKit
import CoreFoundation
import SwiftUI

private final class ThumbnailCheckState:ObservableObject {
    @Published var shown=true
}

private struct ThumbnailCheckView:View {
    @ObservedObject var state:ThumbnailCheckState
    let group:HistoryGroup
    var body:some View {
        GeometryReader { geometry in
            RecordThumbnail(group:group,visible:state.shown).frame(height:geometry.size.height*0.49)
        }
    }
}

private func photo(in layer:CALayer?,width:Int)->CALayer? {
    guard let layer else { return nil }
    if let contents=layer.contents,CFGetTypeID(contents as CFTypeRef)==CGImage.typeID {
        let image=contents as! CGImage
        if image.width==width { return layer }
    }
    for child in layer.sublayers ?? [] {
        if let match=photo(in:child,width:width) { return match }
    }
    return nil
}

func checkRecordPictures() throws {
    let folder=FileManager.default.temporaryDirectory.appendingPathComponent("huh-pictures-"+UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:folder) }
    let pixels=CGSize(width:2880,height:1800)
    let context=CGContext(data:nil,width:Int(pixels.width),height:Int(pixels.height),bitsPerComponent:8,bytesPerRow:0,
                          space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(NSColor.systemBlue.cgColor)
    context.fill(CGRect(origin:.zero,size:pixels))
    context.setFillColor(NSColor.systemGreen.cgColor)
    context.fill(CGRect(x:0,y:0,width:1800,height:950))
    let logical=CGSize(width:1440,height:900)
    func mark(_ x:CGFloat,_ y:CGFloat,_ note:String)->Mark {
        let rect=CGRect(x:x,y:y,width:90,height:60)
        return Mark(date:Date(),screen:logical,point:CGPoint(x:rect.midX,y:rect.midY),
                    selected:Target(rect:rect,text:"",kind:"区域"),context:"",signal:"?",note:note,fingerprint:"")
    }
    let marks=[mark(300,160,"第一条"),mark(700,460,"第二条")]
    let archive=Archive(directory:folder)
    let directory=try archive.save(marks,image:context.makeImage()!)
    let group=HistoryGroup(id:directory,marks:marks)
    let coincident=HistoryGroup(id:directory,marks:[marks[0],marks[0],marks[0]])
    for scope in [Scope.full,.regions] {
        let bounds=coincident.bounds(for:scope)
        let badges=RecordMark.layout(coincident,within:bounds).map(\.badge)
        for i in badges.indices {
            precondition(bounds.contains(badges[i]) && !badges[..<i].contains { $0.intersects(badges[i]) })
        }
    }
    let source=RecordPictures.source(group)
    let thumbnail=RecordPictures.read(source,thumbnail:true)!
    precondition(thumbnail.width==1400 && thumbnail.height==875)
    precondition(RecordPictures.read(source,thumbnail:true) === thumbnail)
    let full=RecordPictures.read(source,thumbnail:false)!
    precondition(full.width==2880 && full.height==1800)

    let screen=CGRect(x:-2000,y:50,width:1920,height:1010)
    let frame=RecordPictureWindow.frame(in:screen)
    precondition(frame==CGRect(x:-1904,y:100.5,width:1728,height:909))
    let viewport=CGSize(width:900,height:650)
    var camera=RecordCamera()
    camera.showFit(pixels,in:viewport)
    let fitted=camera.rect(for:pixels)
    precondition(fitted==CGRect(x:0,y:43.75,width:900,height:562.5))
    let focal=CGPoint(x:430,y:300)
    camera.zoom(to:0.5,around:focal,pixels:pixels,in:viewport,backing:2)
    let zoomed=camera.rect(for:pixels)
    precondition(!camera.fit && camera.scale==0.5 && zoomed.width==1440 && zoomed.height==900)
    precondition(abs((focal.x-zoomed.minX)/camera.scale-focal.x/(900/2880.0))<0.0001)
    camera.pan(CGPoint(x:-3000,y:4000),pixels:pixels,in:viewport)
    precondition(camera.origin==CGPoint(x:-540,y:0))
    camera.showFit(pixels,in:viewport)
    precondition(camera.rect(for:pixels)==fitted)

    let suite="huh.test."+UUID().uuidString
    let store=UserDefaults(suiteName:suite)!
    defer { store.removePersistentDomain(forName:suite) }
    let prefs=Preferences(defaults:store)
    prefs.audio=false
    prefs.wheel=true
    prefs.wheelStyle = .native
    let viewer=RecordPictureWindow(group:group,selected:0,on:nil,prefs:prefs)
    viewer.setFrameOrigin(CGPoint(x:-5000,y:0))
    viewer.orderBack(nil)
    defer { if viewer.isVisible { viewer.close() } }
    let root=viewer.contentView!
    let toolbar=root.subviews[0] as! NSStackView
    let canvas=root.subviews[1]
    let sizing=toolbar.views[0] as! NSSegmentedControl
    let toggle=toolbar.views[1] as! NSButton
    let note=toolbar.views[2] as! NSTextField
    let deadline=Date().addingTimeInterval(3)
    while !sizing.isEnabled,Date()<deadline {
        RunLoop.main.run(until:Date().addingTimeInterval(0.015))
    }
    precondition(sizing.isEnabled && note.stringValue=="1. 第一条")
    root.layoutSubtreeIfNeeded()
    let start=ProcessInfo.processInfo.systemUptime
    for i in 0..<24 {
        viewer.setContentSize(CGSize(width:850+i*8,height:540+i*4))
        root.layoutSubtreeIfNeeded()
        CATransaction.flush()
    }
    print("Record viewer: 24 offscreen layout resizes in \(Int((ProcessInfo.processInfo.systemUptime-start)*1000)) ms")
    root.layoutSubtreeIfNeeded()
    let artwork=canvas.layer!.sublayers!.first { $0.contents.map { CFGetTypeID($0 as CFTypeRef)==CGImage.typeID } ?? false }!
    let bitmap=artwork.contents as! CGImage
    precondition(bitmap.width==2880 && bitmap.height==1800 && artwork.frame.width<=canvas.bounds.width+0.01)
    let artworkSize=artwork.frame.size
    let fittedOrigin=CGPoint(x:(canvas.bounds.width-artworkSize.width)/2,y:(canvas.bounds.height-artworkSize.height)/2)
    let secondBadge=RecordMark.layout(group,within:CGRect(origin:.zero,size:logical))[1].badge
    let secondMark=CGPoint(x:fittedOrigin.x+secondBadge.midX*artworkSize.width/logical.width,
                           y:fittedOrigin.y+secondBadge.midY*artworkSize.height/logical.height)
    var inWindow=canvas.convert(secondMark,to:nil)
    func mouse(_ type:NSEvent.EventType,count:Int) {
        let event=NSEvent.mouseEvent(with:type,location:inWindow,modifierFlags:[],timestamp:0,
                                    windowNumber:viewer.windowNumber,context:nil,eventNumber:0,clickCount:count,pressure:1)!
        if type == .leftMouseDown { canvas.mouseDown(with:event) }
        else if type == .mouseMoved { canvas.mouseMoved(with:event) }
        else if type == .leftMouseDragged { canvas.mouseDragged(with:event) }
        else { canvas.mouseUp(with:event) }
    }
    mouse(.leftMouseDown,count:1); mouse(.leftMouseUp,count:1)
    precondition(note.stringValue=="2. 第二条")
    toggle.performClick(nil)
    precondition(note.alphaValue==0)
    mouse(.mouseMoved,count:0)
    precondition(note.alphaValue==1 && note.stringValue=="2. 第二条")
    func key(_ code:UInt16,_ chars:String,_ flags:NSEvent.ModifierFlags=[],up:Bool=false) {
        let event=NSEvent.keyEvent(with:up ? .keyUp : .keyDown,location:.zero,modifierFlags:flags,timestamp:0,
            windowNumber:viewer.windowNumber,context:nil,characters:chars,charactersIgnoringModifiers:chars,
            isARepeat:false,keyCode:code)!
        if up || !viewer.performKeyEquivalent(with:event) { viewer.sendEvent(event) }
    }
    func typeNote(_ text:String) {
        guard let editor=viewer.firstResponder as? NSTextView else { preconditionFailure("No history editor") }
        editor.selectAll(nil)
        editor.insertText(text,replacementRange:editor.selectedRange())
    }
    func localButton(_ name:String)->NSButton {
        let controls=canvas.subviews.filter { !$0.isHidden }.flatMap(\.subviews)
        guard let button=controls.compactMap({ $0 as? NSButton }).first(where:{ $0.title==name && $0.isEnabled && !$0.isHidden }) else {
            preconditionFailure("No usable \(name) next to mark")
        }
        let center=button.convert(CGPoint(x:button.bounds.midX,y:button.bounds.midY),to:root)
        precondition(root.hitTest(center)===button,"Button is not reachable")
        return button
    }
    func checkCard(_ card:NSView,at point:CGPoint) {
        precondition(canvas.bounds.contains(card.frame) && !card.frame.contains(point))
        precondition(card.frame.insetBy(dx:-84,dy:-84).contains(point),"Note detached from mark")
    }
    func snapshot(_ name:String)throws {
        guard let path=ProcessInfo.processInfo.environment["HUH_TEST_PREVIEWS"] else { return }
        root.layoutSubtreeIfNeeded()
        let image=root.bitmapImageRepForCachingDisplay(in:root.bounds)!
        root.cacheDisplay(in:root.bounds,to:image)
        try image.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path).appendingPathComponent(name+".png"))
    }
    let toolbarEdit=toolbar.views[3] as! NSButton
    let edit=localButton("编辑")
    let fixedPosition=toolbarEdit.frame
    checkCard(edit.superview!,at:secondMark)
    precondition(edit.superview!.subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue=="第二条" })
    try snapshot("Hover")
    let badgeOrigin=inWindow
    let end=edit.convert(CGPoint(x:edit.bounds.midX,y:edit.bounds.midY),to:nil)
    for step in 1...12 {
        let f=CGFloat(step)/12
        inWindow=CGPoint(x:badgeOrigin.x+(end.x-badgeOrigin.x)*f,y:badgeOrigin.y+(end.y-badgeOrigin.y)*f)
        mouse(.mouseMoved,count:0)
        precondition(edit.window===viewer,"Lost edit control while approaching it")
    }
    edit.performClick(nil)
    typeNote("撤回这次修改")
    root.layoutSubtreeIfNeeded()
    precondition(toolbarEdit.frame==fixedPosition,"The edit button moved when the note changed")
    checkCard(localButton("完成").superview!,at:secondMark)
    try snapshot("InlineEditor")
    localButton("取消").performClick(nil)
    let reverted=try archive.record(directory,first:marks[0])
    precondition(reverted.marks.map(\.note)==["第一条","第二条"])
    localButton("删除").performClick(nil)
    precondition(viewer.group.marks.map(\.note)==["第一条"])
    key(6,"z",.command)
    inWindow=badgeOrigin
    let original=try Data(contentsOf:source)
    var latest:HistoryGroup?
    viewer.onChange={ latest=$0 }
    mouse(.leftMouseDown,count:1); mouse(.leftMouseUp,count:1)
    mouse(.leftMouseDown,count:2); mouse(.leftMouseUp,count:2)
    typeNote("改一")
    typeNote("实时修改")
    let edited=try archive.record(directory,first:marks[0])
    precondition(latest?.revision==edited.revision && latest?.matches("实时修改")==true)
    precondition(edited.marks[1].note=="实时修改" && edited.marks[1].point==marks[1].point)
    key(36,"\r")
    key(51,"\u{7f}")
    precondition(viewer.group.marks.count==1)
    key(6,"z",.command)
    precondition(viewer.group.marks[1].note=="实时修改")
    key(6,"z",.command)
    precondition(viewer.group.marks[1].note=="第二条")
    let blank=CGPoint(x:fittedOrigin.x+artworkSize.width*0.75,y:fittedOrigin.y+artworkSize.height*0.6)
    inWindow=canvas.convert(blank,to:nil)
    toggle.performClick(nil); toggle.performClick(nil)
    mouse(.mouseMoved,count:0)
    precondition(note.alphaValue==0)
    mouse(.leftMouseDown,count:1); mouse(.leftMouseUp,count:1)
    checkCard(localButton("完成").superview!,at:blank)
    typeNote("新增批注")
    localButton("完成").performClick(nil)
    let added=viewer.group.marks[2]
    precondition(abs(added.point.x-1080)<0.01 && abs(added.point.y-540)<0.01 && added.source==nil && added.windowID==nil)
    let board=NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let bridge=Bridge(store:store)
    bridge.scope = .text
    precondition(bridge.copy(groups:[viewer.group],board:board))
    precondition(board.string(forType:.string)?.contains("新增批注")==true)
    key(6,"z",.command)
    mouse(.leftMouseDown,count:1)
    inWindow.y+=70
    mouse(.leftMouseDragged,count:1); mouse(.leftMouseUp,count:1)
    precondition(viewer.group.marks.count==3 && viewer.group.marks[2].signal != "标注")
    precondition(viewer.firstResponder === canvas && !canvas.subviews.contains { $0 is MarkCard })
    let release=inWindow
    inWindow=canvas.convert(blank,to:nil)
    mouse(.mouseMoved,count:0)
    precondition(!canvas.subviews.contains { $0 is MarkCard },"New Ping reopened its card")
    inWindow=badgeOrigin
    mouse(.mouseMoved,count:0)
    precondition(canvas.subviews.contains { ($0 as? MarkCard)?.index==1 })
    checkNoteInput(canvas,window:viewer) { text in
        key(36,"\r")
        precondition(viewer.group.marks.map(\.note)==["第一条","第二条",text])
        key(6,"z",.command)
    }
    inWindow=release
    key(6,"z",.command)
    key(49," ")
    mouse(.leftMouseDown,count:1)
    inWindow.x+=50; inWindow.y+=30
    mouse(.leftMouseDragged,count:1); mouse(.leftMouseUp,count:1)
    key(49," ",up:true)
    typeNote("手动选区")
    key(36,"\r")
    precondition(viewer.group.marks[2].selected.kind=="区域" && viewer.group.marks[2].context.isEmpty)
    key(6,"z",.command)
    let unchanged=try Data(contentsOf:source)
    precondition(unchanged==original && viewer.group.marks.count==2)
    toggle.performClick(nil)
    precondition(note.alphaValue==1)
    let edge=CGPoint(x:fittedOrigin.x+artworkSize.width-12,y:fittedOrigin.y+6)
    inWindow=canvas.convert(edge,to:nil)
    mouse(.leftMouseDown,count:1); mouse(.leftMouseUp,count:1)
    typeNote("边缘测试")
    let edgeCard=localButton("完成").superview!
    checkCard(edgeCard,at:edge)
    let badge=RecordMark.layout(viewer.group,within:CGRect(origin:.zero,size:logical))[2].badge
    let edgeBadge=CGRect(x:fittedOrigin.x+badge.minX*artworkSize.width/logical.width,
                         y:fittedOrigin.y+badge.minY*artworkSize.height/logical.height,
                         width:badge.width*artworkSize.width/logical.width,height:badge.height*artworkSize.height/logical.height)
    precondition(!edgeCard.frame.intersects(edgeBadge),"Editor covered the badge at the top edge")
    key(53,"\u{1b}")
    precondition(viewer.group.marks.count==2 && viewer.isVisible)
    inWindow=canvas.convert(blank,to:nil)
    mouse(.leftMouseDown,count:2); mouse(.leftMouseUp,count:2)
    precondition(sizing.selectedSegment==1 && abs(artwork.frame.width*viewer.backingScaleFactor-2880)<0.01)
    mouse(.leftMouseDown,count:2); mouse(.leftMouseUp,count:2)
    precondition(sizing.selectedSegment==0 && abs(artwork.frame.width-artworkSize.width)<0.01)
    func closeKey(_ code:UInt16,_ chars:String,_ host:RecordPictureWindow) {
        let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,
                                  windowNumber:host.windowNumber,context:nil,characters:chars,charactersIgnoringModifiers:chars,
                                  isARepeat:false,keyCode:code)!
        host.sendEvent(event)
    }
    var closed=false
    viewer.onClose={ _ in closed=true }
    closeKey(53,"\u{1b}",viewer)
    precondition(closed && !viewer.isVisible)
    let other=RecordPictureWindow(group:group,selected:1,on:nil)
    closed=false
    other.onClose={ _ in closed=true }
    closeKey(49," ",other)
    other.sendEvent(NSEvent.keyEvent(with:.keyUp,location:.zero,modifierFlags:[],timestamp:0,windowNumber:other.windowNumber,
                                     context:nil,characters:" ",charactersIgnoringModifiers:" ",isARepeat:false,keyCode:49)!)
    precondition(closed)

    let state=ThumbnailCheckState()
    let host=NSHostingView(rootView:ThumbnailCheckView(state:state,group:group))
    host.wantsLayer=true
    let library=NSWindow(contentRect:CGRect(x:-5000,y:0,width:850,height:540),styleMask:[.titled,.resizable],
                         backing:.buffered,defer:false)
    library.isReleasedWhenClosed=false
    library.contentView=host
    library.orderBack(nil)
    defer { library.close() }
    func thumbnailLayer()->CALayer? { photo(in:host.layer,width:1400) }
    func waitForThumbnail(shown:Bool) {
        let deadline=Date().addingTimeInterval(3)
        repeat {
            RunLoop.main.run(until:Date().addingTimeInterval(0.015))
            host.layoutSubtreeIfNeeded()
            CATransaction.flush()
        } while (thumbnailLayer() != nil) != shown && Date()<deadline
        precondition((thumbnailLayer() != nil)==shown)
    }
    waitForThumbnail(shown:true)
    let retained=thumbnailLayer()!
    let beforeResize=ProcessInfo.processInfo.systemUptime
    for i in 0..<24 {
        library.setContentSize(CGSize(width:850+i*8,height:540+i*4))
        host.layoutSubtreeIfNeeded()
        CATransaction.flush()
        precondition(thumbnailLayer() === retained)
    }
    print("Record thumbnail: 24 offscreen layout resizes in \(Int((ProcessInfo.processInfo.systemUptime-beforeResize)*1000)) ms")
    state.shown=false
    waitForThumbnail(shown:false)
    library.setContentSize(CGSize(width:876,height:580))
    host.layoutSubtreeIfNeeded()
    precondition(thumbnailLayer()==nil)
    state.shown=true
    waitForThumbnail(shown:true)
    precondition((thumbnailLayer()!.contents as! CGImage) === thumbnail)

    do {
        _=try archive.saveEdits([],to:edited)
        preconditionFailure("Stale revision overwrote edits")
    } catch is BridgeError {}
    let empty=try archive.saveEdits([],to:viewer.group)
    let reopened=try archive.record(directory,first:marks[0])
    precondition(reopened.marks.isEmpty && !reopened.matches("第一条") && !bridge.copy(groups:[empty],board:board))
    print("History edits: hidden hover, live autosave, grouped undo, add, delete, Ping, box, clipboard, empty and stale revisions OK")
    try FileManager.default.removeItem(at:source)
    precondition(RecordPictures.read(source,thumbnail:true) === thumbnail)
    precondition(RecordPictures.read(source,thumbnail:false)==nil)
    print("Record pictures: raster reuse, original pixel dimensions, marker hit testing, fit, 1:1, pan bounds and two close shortcuts verified")
}
