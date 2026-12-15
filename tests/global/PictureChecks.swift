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
            RecordThumbnail(group:group,selected:0,height:geometry.size.height*0.49,visible:state.shown,select:{ _ in })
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

    let viewer=RecordPictureWindow(group:group,selected:0,on:nil)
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
    let inWindow=canvas.convert(secondMark,to:nil)
    func mouse(_ type:NSEvent.EventType,count:Int) {
        let event=NSEvent.mouseEvent(with:type,location:inWindow,modifierFlags:[],timestamp:0,
                                    windowNumber:viewer.windowNumber,context:nil,eventNumber:0,clickCount:count,pressure:1)!
        if type == .leftMouseDown { canvas.mouseDown(with:event) }
        else { canvas.mouseUp(with:event) }
    }
    mouse(.leftMouseDown,count:1); mouse(.leftMouseUp,count:1)
    precondition(note.stringValue=="2. 第二条")
    toggle.performClick(nil)
    precondition(note.alphaValue==0)
    toggle.performClick(nil)
    precondition(note.alphaValue==1)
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

    try FileManager.default.removeItem(at:source)
    precondition(RecordPictures.read(source,thumbnail:true) === thumbnail)
    precondition(RecordPictures.read(source,thumbnail:false)==nil)
    print("Record pictures: raster reuse, original pixel dimensions, marker hit testing, fit, 1:1, pan bounds and two close shortcuts verified")
}
