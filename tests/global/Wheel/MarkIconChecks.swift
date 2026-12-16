import AppKit

func checkMarkIcons() throws {
    let fm=FileManager.default
    let root=fm.temporaryDirectory.appendingPathComponent("huh-icons-"+UUID().uuidString)
    defer { try? fm.removeItem(at:root) }
    let textures=root.appendingPathComponent("textures")
    try fm.createDirectory(at:textures,withIntermediateDirectories:true)
    // Two distinct halves catch vertical inversion as well as tinting or incorrect mixed-asset resolution.
    let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:128,pixelsHigh:128,bitsPerSample:8,samplesPerPixel:4,
        hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:32)!
    for y in 0..<128 {
        for x in 0..<128 {
            let pixel=rep.bitmapData!.advanced(by:y*rep.bytesPerRow+x*4)
            pixel[0]=y<64 ? 255 : 0
            pixel[1]=0
            pixel[2]=y<64 ? 0 : 255
            pixel[3]=255
        }
    }
    let source=try rep.representation(using:.png,properties:[:]).unwrapIcon()
    try source.write(to:textures.appendingPathComponent("two.png"))
    precondition(MarkIcon.image(source)==nil)
    let ids=["one","two","three","four"]
    let signals=Dictionary(uniqueKeysWithValues:ids.map { ($0,["label":$0,"icon":"textures/two.png"]) })
    let body:[String:Any]=["version":1,"id":"fixture","name":"双色","source":"test","wheel":ids,"signals":signals]
    let manifest=root.appendingPathComponent("pack.json")
    try JSONSerialization.data(withJSONObject:body).write(to:manifest)
    let pack=try SignalPack(PackLocation(manifest:manifest,directory:root))
    let size=CGSize(width:640,height:480)
    func mark(_ signal:String)->Mark {
        Mark(date:Date(),screen:size,point:CGPoint(x:200,y:200),
             selected:Target(rect:CGRect(x:180,y:185,width:60,height:32),text:""),context:"",signal:signal,note:"",fingerprint:"")
    }
    var profile=WheelProfile(.native)
    profile.mix.icons["?"]=SignalAsset(packID:"fixture",signal:"one")
    let window=FreezeWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
    let view=FreezeView(image:sampleScreen(size),size:size,wheel:true,practice:true,pack:nil,profile:profile,packs:["fixture":pack])
    window.contentView=view
    let point=CGPoint(x:220,y:190)
    for _ in 0..<2 {
        for type:NSEvent.EventType in [.leftMouseDown,.leftMouseUp] {
            let event=NSEvent.mouseEvent(with:type,location:view.convert(point,to:nil),modifierFlags:.shift,timestamp:0,
                windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            if type == .leftMouseDown { view.mouseDown(with:event) } else { view.mouseUp(with:event) }
        }
    }
    let saved=try view.draft.marks.first.unwrapIcon()
    precondition(view.draft.marks.count==1 && saved.count==2 && saved.signal=="?")
    let persisted=try JSONDecoder().decode(Mark.self,from:JSONEncoder().encode(saved))
    let png=try persisted.iconPNG.unwrapIcon()
    let bitmap=NSBitmapImageRep(data:png)!
    precondition(bitmap.pixelsWide==64 && bitmap.pixelsHigh==64 && png.count<=MarkIcon.byteLimit)
    func verifyColors(_ rep:NSBitmapImageRep,_ top:CGPoint,_ bottom:CGPoint) {
        let a=rep.colorAt(x:Int(top.x),y:Int(top.y))!.usingColorSpace(.deviceRGB)!
        let b=rep.colorAt(x:Int(bottom.x),y:Int(bottom.y))!.usingColorSpace(.deviceRGB)!
        precondition(a.redComponent>0.9 && a.blueComponent<0.1 && b.redComponent<0.1 && b.blueComponent>0.9)
    }
    verifyColors(bitmap,CGPoint(x:32,y:12),CGPoint(x:32,y:52))
    let archive=Archive(directory:root.appendingPathComponent("records"))
    let folder=try archive.save([saved],image:sampleScreen(size))
    let history=HistoryGroup(id:folder,marks:[persisted])
    try fm.removeItem(at:textures)
    for scope in [Scope.full,.regions,.window] {
        let crop=scope == .window ? CGRect(x:85,y:60,width:320,height:240) : history.bounds(for:scope)
        let part=CapturePart(frame:1,numbers:[1],scope:scope,rect:crop)
        let output=NSBitmapImageRep(data:try ExportPicture(history,part).imageData())!
        let badge=RecordMark.layout(history,within:crop)[0].badge
        let x=(badge.minX+14-crop.minX)*CGFloat(output.pixelsWide)/crop.width
        let sy=CGFloat(output.pixelsHigh)/crop.height
        verifyColors(output,CGPoint(x:x,y:(badge.minY+6-crop.minY)*sy),CGPoint(x:x,y:(badge.maxY-6-crop.minY)*sy))
    }
    precondition(MarkIcon.image(Data([0,1,2]))==nil && MarkIcon.image(Data(count:MarkIcon.byteLimit+1))==nil)
    let legacy=try JSONDecoder().decode(Mark.self,from:JSONEncoder().encode(mark("!")))
    precondition(legacy.iconPNG==nil && MarkIcon.fallback(legacy)=="!")
    var custom=mark("other")
    custom.intent=SignalIntent("复核","核查")
    precondition(MarkIcon.fallback(custom)=="复核" && MarkIcon.fallback(mark("标注"))=="✎")
    let classic=MarkIcon.snapshot(legacy,profile:profile,packs:[:],glyph:.classic)
    let vector=MarkIcon.snapshot(legacy,profile:profile,packs:[:],glyph:.line)
    precondition(classic != nil && vector != nil && classic != vector && MarkIcon.image(vector) != nil)
    print("Mark icons: mixed wheel gesture, merged count, 64 px PNG, stable colors/orientation after asset removal, all three export crops, legacy and invalid snapshots verified")
}

private extension Optional {
    func unwrapIcon() throws -> Wrapped {
        guard let value=self else { throw BridgeError("图标测试缺少值") }
        return value
    }
}
