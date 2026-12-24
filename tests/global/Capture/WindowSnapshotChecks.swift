import AppKit

func checkWindowSnapshots(_ root: URL) throws {
    let size=CGSize(width:660,height:410)
    let frame=CGRect(x:-110,y:35,width:560,height:332)
    let cover=CGRect(x:248,y:60,width:202,height:162)
    let fragment=WindowFragment(frame:frame,blockers:[cover])
    let point=CGPoint(x:133,y:190)
    func raster(_ frozen:Bool,changed:Bool=false)->CGImage {
        NSImage(size:frozen ? size : frame.size,flipped:true) { rect in
            NSColor.magenta.setFill()
            rect.fill()
            let window=frozen ? frame : rect
            NSColor.white.setFill()
            window.fill()
            NSColor.black.setFill()
            CGRect(x:window.minX,y:window.minY,width:window.width,height:35).fill()
            NSColor.systemGreen.setFill()
            CGRect(x:window.minX,y:window.minY+54,width:window.width,height:128).fill()
            if frozen {
                NSColor.magenta.setFill()
                cover.fill()
            } else if changed {
                NSColor.black.setFill()
                CGRect(x:point.x-frame.minX-30,y:point.y-frame.minY-30,width:60,height:60).fill()
            }
            return true
        }.cgImage(forProposedRect:nil,context:nil,hints:nil)!
    }
    let frozen=raster(true)
    let shot=WindowSnapshot(window:raster(false),frozen:frozen,screen:size,fragment:fragment)!
    precondition(shot.agrees(at:point))
    let changed=WindowSnapshot(window:raster(false,changed:true),frozen:frozen,screen:size,fragment:fragment)
    precondition(changed?.agrees(at:point) != true)
    precondition(WindowSnapshot(window:sampleScreen(frame.size),frozen:frozen,screen:size,fragment:fragment)==nil)
    var mark=Mark(date:Date(),screen:size,point:point,
                  selected:Target(rect:CGRect(x:123,y:180,width:20,height:20),text:"画面位置",kind:"位置"),
                  context:"",signal:"?",note:"",fingerprint:"")
    mark.windowID="1-32"
    mark.windowFragment=fragment
    mark.sourceApp="测试文档"
    mark.sourceAppVerified=true
    let archive=Archive(directory:root.appendingPathComponent("overlapping"))
    let folder=try archive.save([mark],image:frozen,windows:[1:shot.png])
    let stored=archive.recent().first!.1
    precondition(stored.windowFragment==fragment && stored.windowRect==nil)
    let group=HistoryGroup(id:folder,marks:[stored])
    func check(_ full:Bool)throws {
        let context=TaskContext([group],mode:.balanced)
        let parts=context.parts(.window,automatic:false)
        let part=parts[0]
        precondition(parts.count==1 && part.scope == .window && part.visibleOnly != full)
        precondition(context.render(.window).contains(full ? "单窗截图" : "可见部分"))
        let picture=ExportPicture(group,part)
        let bytes=try picture.imageData()
        let bitmap=NSBitmapImageRep(data:bytes)!
        let rect=full ? frame : frame.intersection(CGRect(origin:.zero,size:size))
        let scale=CGFloat(bitmap.pixelsWide)/rect.width
        precondition(scale>=1 && CGFloat(bitmap.pixelsHigh)==rect.height*scale)
        func pixel(_ x:CGFloat,_ y:CGFloat)->NSColor {
            bitmap.colorAt(x:Int((x-rect.minX)*scale),y:Int((y-rect.minY)*scale))!.usingColorSpace(.sRGB)!
        }
        let covered=pixel(380,152), uncovered=pixel(65,150)
        precondition(uncovered.greenComponent>0.55 && uncovered.redComponent<0.5)
        precondition(full ? covered.greenComponent>0.55 : max(covered.greenComponent,covered.redComponent,covered.blueComponent)<0.3)
        precondition(pixel(380,285).greenComponent>0.8 && pixel(80,50).greenComponent<0.1)
        if full { precondition(pixel(-60,150).greenComponent>0.55) }
        if let path=ProcessInfo.processInfo.environment["HUH_TEST_PREVIEWS"] {
            try bytes.write(to:URL(fileURLWithPath:path).appendingPathComponent(full ? "BackgroundWindow.png" : "VisibleWindow.png"))
        }
        precondition(context.parts(.regions,automatic:false)[0].singleWindow==nil && context.parts(.text,automatic:false).isEmpty)
        precondition(context.parts(.full,automatic:false)[0].singleWindow==nil)
    }
    var prior=mark
    prior.windowID="other"
    let another=try archive.save([prior,mark,mark],image:frozen,windows:[2:shot.png])
    let before=try archive.record(another,first:prior)
    let after=try archive.saveEdits([before.marks[2]],to:before)
    let parts=TaskContext([after],mode:.balanced).parts(.window,automatic:false)
    precondition(parts.first?.numbers==[1] && parts.first?.singleWindow != nil)
    try check(true)
    try FileManager.default.removeItem(at:WindowSnapshot.file(in:folder,number:1))
    try check(false)
    mark.repeats=[.init(point:CGPoint(x:300,y:120),date:Date())]
    let invalid=TaskContext([HistoryGroup(id:folder,marks:[mark])],mode:.balanced)
    precondition(invalid.parts(.window,automatic:false)[0].scope == .regions)
    print("Window snapshots: offscreen origin, hidden pixels, changed content, masked fallback, archive and scope isolation OK")
}
