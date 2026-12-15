import AppKit

func checkGlyphMotion(size: CGSize, image: CGImage) throws {
    let suite="huh.glyph."+UUID().uuidString
    let defaults=UserDefaults(suiteName:suite)!
    defer { defaults.removePersistentDomain(forName:suite) }
    defaults.set(try JSONEncoder().encode([String:PackLocation]()),forKey:"packLocations")
    var prefs=Preferences(defaults:defaults)
    precondition(prefs.nativeGlyph == .classic && prefs.wheelMotion == .standard)
    prefs.nativeGlyph = .line; prefs.wheelMotion = .lively
    prefs=Preferences(defaults:defaults)
    precondition(prefs.nativeGlyph == .line && prefs.wheelMotion == .lively)
    defaults.set("unknown",forKey:NativeGlyph.key)
    precondition(NativeGlyph.stored(defaults) == .classic)

    let side=48
    func ink(_ glyph:NativeGlyph,_ signal:String,_ progress:CGFloat)->(drawn:Bool,pixels:Int) {
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:side,pixelsHigh:side,bitsPerSample:8,samplesPerPixel:4,
                                 hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let context=NSGraphicsContext(bitmapImageRep:rep)!
        let drawn=glyph.draw(signal,in:CGRect(x:0,y:0,width:side,height:side),color:.white,progress:progress,context:context.cgContext)
        context.flushGraphics()
        var count=0
        for x in 0..<side { for y in 0..<side where (rep.colorAt(x:x,y:y)?.alphaComponent ?? 0)>0.5 { count += 1 } }
        return (drawn,count)
    }
    for signal in SignalStyle.native.catalog {
        precondition(!ink(.classic,signal,1).drawn)
        for glyph in [NativeGlyph.line,.solid] {
            let half=ink(glyph,signal,0.4), full=ink(glyph,signal,1)
            precondition(full.drawn && half.pixels>0 && half.pixels<full.pixels && ink(glyph,signal,0).pixels==0)
        }
        precondition(ink(.solid,signal,1).pixels>ink(.line,signal,1).pixels)
    }
    precondition(!ink(.line,"ask",1).drawn)

    for look in WheelAppearance.allCases {
        let host=NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
        let root=NSView(frame:CGRect(origin:.zero,size:size))
        host.contentView=root
        let wheel=GlassWheel(pack:nil,profile:WheelProfile(.native),look:look,point:CGPoint(x:600,y:400),
                             screen:size,image:image,glyph:.line,motion:.lively)
        root.addSubview(wheel)
        wheel.present(); wheel.select("!")
        func centre()->CGFloat {
            let bitmap=wheel.bitmapImageRepForCachingDisplay(in:wheel.bounds)!
            wheel.cacheDisplay(in:wheel.bounds,to:bitmap)
            return bitmap.colorAt(x:bitmap.pixelsWide/2,y:bitmap.pixelsHigh/2)!.alphaComponent
        }
        RunLoop.main.run(until:Date().addingTimeInterval(0.09))
        _=centre()
        RunLoop.main.run(until:Date().addingTimeInterval(0.7))
        precondition(wheel.hitTest(.zero)==nil && (look == .floating ? centre()<0.05 : centre()>0.9))
        wheel.dismiss()
        RunLoop.main.run(until:Date().addingTimeInterval(0.2))
        precondition(wheel.superview==nil)
    }
    print("Glyphs: classic default, persistence, eight vector signals in two weights, lively C/D open and cleanup OK")
}
