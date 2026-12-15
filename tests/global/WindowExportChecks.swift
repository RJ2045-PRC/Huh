import AppKit

func checkWindowExport(_ root:URL) throws {
    let suite="huh.window."+UUID().uuidString
    let store=UserDefaults(suiteName:suite)!
    defer { store.removePersistentDomain(forName:suite) }
    let policy=HandoffPolicy(name:"日常使用",pictures:.window)
    let legacy=WorkPreset(policy:HandoffPolicy(name:"日常使用",pictures:.regions))
    let readOnly=WorkPreset(policy:HandoffPolicy(name:"论文阅读",pictures:.text))
    let custom=WorkPreset(policy:HandoffPolicy(name:"只看选区",pictures:.regions))
    let library=PresetLibrary(items:[legacy,readOnly,custom],active:legacy.id)
    library.persist(store)
    store.removeObject(forKey:PresetLibrary.windowDefaultsKey)
    let loaded=PresetLibrary.load(store,styles:[.native])
    precondition(loaded.current.policy==policy && loaded.items[1]==readOnly && loaded.items[2]==custom)
    var saved=loaded
    saved.current.policy.pictures = .regions
    saved.persist(store)
    precondition(PresetLibrary.load(store,styles:[.native]).current.policy.pictures == .regions)
    let bytes=try JSONEncoder().encode(policy)
    let old=try JSONSerialization.jsonObject(with:bytes) as! [String:Any]
    precondition(old["pictures"] as? String == "标注区域")
    let decoded=try JSONDecoder().decode(HandoffPolicy.self,from:bytes)
    precondition(decoded==policy && policy.pictures.choice(limit:.regions) == .regions)
    precondition(policy.pictures.choice(limit:.text) == .text)

    // Two synthetic windows with different heights and a contrasting desktop.
    let size=CGSize(width:1380,height:650)
    let left=CGRect(x:38,y:41,width:820,height:540)
    let right=CGRect(x:910,y:90,width:440,height:410)
    let synthetic=NSImage(size:size,flipped:true) { canvas in
        NSColor.magenta.setFill()
        canvas.fill()
        let image=NSImage(cgImage:sampleScreen(left.size),size:left.size)
        image.draw(in:left,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        NSColor.white.setFill()
        right.fill()
        NSColor(srgbRed:0.16,green:0.26,blue:0.46,alpha:1).setFill()
        CGRect(x:right.minX,y:right.minY,width:right.width,height:54).fill()
        paintText("笔记    /    核对清单",at:CGPoint(x:935,y:105),size:18,color:.white,weight:.medium)
        paintText("核对上期的统计口径",at:CGPoint(x:940,y:232),size:24,color:.black)
        return true
    }.cgImage(forProposedRect:nil,context:nil,hints:nil)!
    func mark(_ name:String,_ bounds:CGRect,_ box:CGRect,_ signal:String,_ text:String)->Mark {
        var m=Mark(date:Date(),screen:size,point:CGPoint(x:box.maxX-9,y:box.midY),
                   selected:Target(rect:box,text:text),context:"",signal:signal,note:"核对",fingerprint:"")
        m.windowID="win-"+name
        m.windowRect=bounds
        m.sourceApp=name
        m.sourceAppVerified=true
        m.preset=policy
        m.iconPNG=MarkIcon.snapshot(m,profile:WheelProfile(.native),packs:[:],glyph:.line)
        return m
    }
    var a=mark("报表",left,CGRect(x:480,y:271,width:151,height:103),"?","退款率 3.8%")
    a.repeats=[.init(point:a.point,date:Date())]
    let b=mark("笔记",right,CGRect(x:935,y:227,width:265,height:45),"标注","核对上期的统计口径")
    let c=mark("报表",left,CGRect(x:91,y:271,width:215,height:103),"✓","成交金额 ¥86,400")
    let archive=Archive(directory:root.appendingPathComponent("window-cases"))
    let folder=try archive.save([a,b,c],image:synthetic)
    let group=HistoryGroup(id:folder,marks:archive.read(folder,first:archive.recent()[0].1))
    precondition(group.sources=="报表、笔记" && group.marks[1].windowRect==right)
    let board=NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let share=PluginShare(file:root.appendingPathComponent(".window-share"))
    let bridge=Bridge(store:store,share:share)
    precondition(bridge.copy(groups:[group],board:board))
    let direct=board.string(forType:.string)!
    precondition(direct.contains("图1#3") && direct.contains("图2#2") && direct.contains("应用\"笔记\""))
    precondition(!direct.contains("screen.png") && !direct.contains("annotated.png"))
    let urls=["window-1.png","window-2.png"].map { folder.appendingPathComponent($0) }
    let pictures=try urls.map { try Data(contentsOf:$0) }
    let fresh=HistoryGroup(id:folder,marks:group.marks,frozenImage:synthetic)
    precondition(bridge.copy(groups:[fresh],board:board))
    let immediate=try urls.map { try Data(contentsOf:$0) }
    precondition(board.string(forType:.string)==direct)
    func rgba(_ data:Data)->[UInt8] {
        let image=NSBitmapImageRep(data:data)!.cgImage!
        let format=CGImageAlphaInfo.premultipliedLast.rawValue
        let canvas=CGContext(data:nil,width:image.width,height:image.height,bitsPerComponent:8,
                             bytesPerRow:image.width*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:format)!
        canvas.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height))
        return Array(UnsafeBufferPointer(start:canvas.data!.assumingMemoryBound(to:UInt8.self),count:image.width*image.height*4))
    }
    for (i,rect) in [left,right].enumerated() {
        // A screen bitmap and its decoded PNG can have different color profiles.
        let a=rgba(immediate[i]), b=rgba(pictures[i])
        precondition(a.count==b.count)
        var maximum=0,delta=0
        for j in a.indices {
            let difference=abs(Int(a[j])-Int(b[j]))
            maximum=max(maximum,difference)
            delta+=difference
        }
        print("Window",i+1,"immediate / archive max and mean sRGB channel difference",maximum,Double(delta)/Double(a.count))
        precondition(maximum<=3 && delta<=a.count)
        let bitmap=NSBitmapImageRep(data:pictures[i])!
        let scale=CGFloat(bitmap.pixelsWide)/rect.width
        precondition(scale>=1 && CGFloat(bitmap.pixelsHigh)==rect.height*scale)
        precondition(direct.contains("图\(i+1) 应用窗口 \"\(urls[i].path)\""))
        let start=bitmap.colorAt(x:5,y:5)!.usingColorSpace(.deviceRGB)!
        let end=bitmap.colorAt(x:bitmap.pixelsWide-6,y:bitmap.pixelsHigh-6)!.usingColorSpace(.deviceRGB)!
        for (x,y) in [(0,0),(bitmap.pixelsWide-1,0),(0,bitmap.pixelsHigh-1),(bitmap.pixelsWide-1,bitmap.pixelsHigh-1)] {
            let pixel=bitmap.colorAt(x:x,y:y)!.usingColorSpace(.deviceRGB)!
            let expected=y == 0 ? start : end
            precondition(abs(pixel.greenComponent-expected.greenComponent)<0.03)
        }
        precondition(end.greenComponent>0.8)
        precondition(i == 0 ? start.greenComponent>0.8 : start.greenComponent<0.5 && start.blueComponent>start.redComponent)
        if let path=ProcessInfo.processInfo.environment["HUH_TEST_PREVIEWS"] {
            try pictures[i].write(to:URL(fileURLWithPath:path).appendingPathComponent("Window\(i+1).png"))
        }
    }
    bridge.copyMode = .plugin
    precondition(bridge.copy(groups:[group],board:board))
    let code=String(board.string(forType:.string)!.split(separator:" ").last!)
    let snap=try share.read(code)
    let shareBody=direct.split(separator:"\n").filter { !$0.hasPrefix("[请按 #") }.map { line in
        urls.reduce(String(line)) { $0.replacingOccurrences(of:" \"\($1.path)\"",with:"") }
    }.joined(separator:"\n")
    precondition(snap.images==pictures && shareBody==snap.text && !snap.text.contains(folder.path))
    try share.revoke()
    bridge.copyMode = .standard
    bridge.scope = .text
    precondition(bridge.copy(groups:[group],board:board))
    let text=board.string(forType:.string)!
    precondition(!text.contains(".png") && text.contains("应用\"报表\"") && text.contains("应用\"笔记\""))
    bridge.scope = .window
    a.windowRect=nil
    let obscured=HistoryGroup(id:folder,marks:[a,b])
    bridge.prepare(group:obscured)
    let preview=bridge.outgoing!
    precondition(preview.illustrated.map(\.part.scope)==[.regions,.window])
    precondition(preview.text.contains("图1 标注区域") && preview.text.contains("图2 应用窗口"))
    let fallback=try preview.illustrated[0].imageData()
    let bitmap=NSBitmapImageRep(data:fallback)!
    precondition(bitmap.colorAt(x:4,y:4)!.usingColorSpace(.deviceRGB)!.greenComponent<0.3)
    print("Window export: legacy defaults, two apps, three original indices, pixel boundaries, PNG equality, text-only and masked fallback OK")
}
