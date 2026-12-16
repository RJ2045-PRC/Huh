import AppKit

func checkWheelSize() {
    let four=SignalStyle(rawValue:"four",name:"Four",slots:["up","right","down","left"],
                         catalog:[],labels:[:],presets:[:])
    let eight=SignalStyle(rawValue:"eight",name:"Eight",slots:(0..<8).map(String.init),
                          catalog:[],labels:[:],presets:[:])
    let laptop=CGSize(width:1280,height:800)
    let desktop=CGSize(width:1920,height:1080)
    let tiny=CGSize(width:42,height:26)
    for style in [SignalStyle.native,four,eight] {
        let normal=WheelSizing(style:style,screen:laptop)
        let levels=WheelSizing.steps.map { WheelSizing(style:style,screen:laptop,step:$0) }
        precondition(zip(levels,levels.dropFirst()).allSatisfy { $0.radius<$1.radius })
        let reference=laptop.height*(style == eight ? 0.22 : style == four ? 0.20 : 0.19)/2
        precondition(abs(normal.radius-reference*0.75)<0.0001)
        precondition(abs(levels.first!.radius-reference*0.60)<0.0001)
        precondition(abs(levels.last!.radius-reference*1.40)<0.0001)
        precondition(abs(levels[6].radius-reference)<0.0001)
        precondition(WheelSizing(style:style,screen:laptop,step:99).radius==normal.radius)
        precondition(WheelSizing(style:style,screen:laptop,step:-1).radius==normal.radius)
        precondition(WheelSizing(style:style,screen:desktop).radius>normal.radius)
        precondition(WheelSizing(style:style,screen:CGSize(width:laptop.height,height:laptop.width)).radius==normal.radius)
        precondition(WheelSizing(style:style,screen:CGSize(width:2400,height:laptop.height)).radius==normal.radius)
        for size in [laptop,desktop,tiny] {
            for step in [0,WheelSizing.defaultStep,8] {
                let sizing=WheelSizing(style:style,screen:size,step:step)
                let middle=CGPoint(x:size.width/2,y:size.height/2)
                precondition(sizing.center(for:middle)==middle)
                precondition(sizing.cancelRadius<sizing.orbit && sizing.orbit+sizing.buttonRadius<sizing.radius)
                precondition(sizing.buttonRadius<sizing.orbit*sin(sizing.angleStep/2))
                let anchors=[CGPoint.zero,CGPoint(x:size.width,y:0),CGPoint(x:0,y:size.height),
                             CGPoint(x:size.width,y:size.height),middle]
                for anchor in anchors {
                    let center=sizing.center(for:anchor)
                    precondition(center.x>=sizing.radius && center.x<=size.width-sizing.radius)
                    precondition(center.y>=sizing.radius && center.y<=size.height-sizing.radius)
                    let frame=sizing.frame(for:anchor)
                    precondition(abs(frame.midX-center.x)<0.0001 && abs(frame.midY-center.y)<0.0001)
                    precondition(frame.contains(anchor))
                    precondition(sizing.direction(from:anchor,to:center)==nil)
                    precondition(sizing.direction(from:anchor,to:anchor)==nil)
                }
                let justOutside=CGPoint(x:middle.x+sizing.cancelRadius+0.1,y:middle.y)
                precondition(sizing.direction(from:middle,to:justOutside)==style.slots.count/4)
                for index in style.slots.indices {
                    let angle=CGFloat(index)*sizing.angleStep
                    let cursor=CGPoint(x:middle.x+sizing.orbit*sin(angle),y:middle.y-sizing.orbit*cos(angle))
                    precondition(sizing.direction(from:middle,to:cursor)==index)
                }
            }
        }
    }

    let suite="huh.wheel-size.tests."+UUID().uuidString
    let defaults=UserDefaults(suiteName:suite)!
    defer { defaults.removePersistentDomain(forName:suite) }
    let prefs=Preferences(defaults:defaults,legacyAssets:nil)
    let size=laptop
    let image=sampleScreen(size)
    let window=FreezeWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
    let view=FreezeView(image:image,size:size,wheel:true,practice:true,pack:nil,profile:WheelProfile(.native))
    window.contentView=view
    view.prefs=prefs
    func mouse(_ type:NSEvent.EventType,_ p:CGPoint)->NSEvent {
        NSEvent.mouseEvent(with:type,location:view.convert(p,to:nil),modifierFlags:[],timestamp:0,
                           windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
    }
    let anchor=CGPoint(x:5,y:5)
    prefs.wheelSizeStep=0
    let small=WheelSizing(style:.native,screen:size,step:0)
    let large=WheelSizing(style:.native,screen:size,step:8)
    let center=small.center(for:anchor)
    let cursor=CGPoint(x:center.x+small.orbit,y:center.y)
    view.mouseDown(with:mouse(.leftMouseDown,anchor))
    prefs.wheelSizeStep=8
    view.mouseDragged(with:mouse(.leftMouseDragged,cursor))
    let wheel=view.subviews.compactMap { $0 as? GlassWheel }.first!
    precondition(wheel.look == .floating && wheel.frame==small.frame(for:anchor))
    precondition(view.picked?.signal=="!")
    let key=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,
                            windowNumber:window.windowNumber,context:nil,characters:"d",charactersIgnoringModifiers:"d",
                            isARepeat:false,keyCode:2)!
    view.keyDown(with:key)
    precondition(wheel.look == .radial && wheel.frame==small.frame(for:anchor) && view.picked?.signal=="!")
    view.mouseUp(with:mouse(.leftMouseUp,cursor))
    precondition(view.draft.marks.map(\.point)==[anchor] && view.draft.marks.map(\.signal)==["!"])

    view.mouseDown(with:mouse(.leftMouseDown,anchor))
    let newCenter=large.center(for:anchor)
    view.mouseDragged(with:mouse(.leftMouseDragged,newCenter))
    let nextWheel=view.subviews.compactMap { $0 as? GlassWheel }.first!
    precondition(nextWheel.frame==large.frame(for:anchor) && view.picked?.signal=="")
    view.mouseUp(with:mouse(.leftMouseUp,newCenter))
    precondition(view.draft.marks.count==1)

    let middle=CGPoint(x:size.width/2,y:size.height/2)
    let compact=WheelSizing(style:eight,screen:size,step:0)
    let eightWheel=GlassWheel(pack:nil,profile:WheelProfile(eight),look:.floating,point:middle,screen:size,
                              image:image,sizing:compact)
    view.addSubview(eightWheel)
    eightWheel.present()
    eightWheel.select(eight.slots[2])
    func bitmap()->NSBitmapImageRep {
        let raster=eightWheel.bitmapImageRepForCachingDisplay(in:eightWheel.bounds)!
        eightWheel.cacheDisplay(in:eightWheel.bounds,to:raster)
        return raster
    }
    func alpha(_ raster:NSBitmapImageRep,_ offset:CGPoint)->CGFloat {
        let scale=CGFloat(raster.pixelsWide)/eightWheel.bounds.width
        return raster.colorAt(x:raster.pixelsWide/2+Int((offset.x*scale).rounded()),
                              y:raster.pixelsHigh/2+Int((offset.y*scale).rounded()))!.alphaComponent
    }
    let offsets=eight.slots.indices.map { index in
        let angle=CGFloat(index)*compact.angleStep
        return CGPoint(x:compact.orbit*sin(angle),y:compact.orbit*cos(angle))
    }
    // A busy main loop can miss the opening animation's last timer tick.
    // Require all eight buttons in the same frame, with a bounded wait.
    let deadline=ProcessInfo.processInfo.systemUptime+1
    RunLoop.main.run(until:Date().addingTimeInterval(0.23))
    var floating=bitmap()
    while ProcessInfo.processInfo.systemUptime<deadline && offsets.contains(where:{ alpha(floating,$0)<=0.9 }) {
        RunLoop.main.run(until:Date().addingTimeInterval(1.0/60))
        floating=bitmap()
    }
    precondition(alpha(floating,.zero)<0.05)
    for offset in offsets {
        precondition(alpha(floating,offset)>0.9)
    }
    eightWheel.changeLook(.radial)
    precondition(eightWheel.frame==compact.frame(for:middle) && alpha(bitmap(),.zero)>0.9)
    eightWheel.removeFromSuperview()
    print("Wheel size: logical display, nine steps, compact screens, small eight-way rendering, shared C/D geometry and fixed anchor OK")
}

func checkWheelScalePreview(_ pack:SignalPack)throws {
    guard let path=ProcessInfo.processInfo.environment["HUH_TEST_PREVIEWS"] else { return }
    let size=CGSize(width:1710,height:1107)
    let host=NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
    let view=NSImageView(frame:CGRect(origin:.zero,size:size))
    let image=sampleScreen(size)
    view.image=NSImage(cgImage:image,size:size)
    host.contentView=view
    let steps=[0,4,8]
    for look in WheelAppearance.allCases {
        for (i,step) in steps.enumerated() {
            let sizing=WheelSizing(style:pack.style,screen:size,step:step)
            let point=CGPoint(x:475+i*380,y:554)
            let wheel=GlassWheel(pack:pack,profile:WheelProfile(pack.style),look:look,point:point,screen:size,
                                 image:image,sizing:sizing)
            precondition(abs(sizing.radius*2-[146.124,182.655,340.956][i])<0.01)
            view.addSubview(wheel)
            wheel.present()
            wheel.select(pack.style.question)
        }
        RunLoop.main.run(until:Date().addingTimeInterval(0.34))
        let region=CGRect(x:285,y:362,width:1140,height:384)
        let rep=view.bitmapImageRepForCachingDisplay(in:region)!
        view.cacheDisplay(in:region,to:rep)
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path).appendingPathComponent("Wheel-"+look.rawValue+".png"))
        for subview in view.subviews where subview is GlassWheel { subview.removeFromSuperview() }
    }
    print("Connected eight-way wheel: three reference sizes at 1710×1107 pt, both appearances rendered OK")
}
