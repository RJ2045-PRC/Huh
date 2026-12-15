import AppKit

extension PracticeRecords {
    // Both surfaces must work without a pack and use exactly the same live drag.
    func compareWheels(_ pack:SignalPack?) {
        let style=pack?.style ?? .native
        let host=NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
        let view=FreezeView(image:image,size:size,wheel:true,practice:true,pack:pack,profile:WheelProfile(style))
        host.contentView=view
        func mouse(_ type:NSEvent.EventType,_ x:CGFloat)->NSEvent {
            NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:400),modifierFlags:[],timestamp:0,
                               windowNumber:host.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
        }
        func key(_ look:String,flags:NSEvent.ModifierFlags=[]) {
            view.keyDown(with:NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,
                windowNumber:host.windowNumber,context:nil,characters:look,charactersIgnoringModifiers:look,
                isARepeat:false,keyCode:look=="c" ? 8 : 2)!)
        }
        var fired=[String](),ticks=0
        view.onSignal={ fired.append($0) }
        view.onTick={ ticks += 1 }
        view.mouseDown(with:mouse(.leftMouseDown,600))
        view.mouseDragged(with:mouse(.leftMouseDragged,460))
        let wheel=view.subviews.compactMap { $0 as? GlassWheel }.first!
        let left=style.slots[3*style.slots.count/4]
        precondition(wheel.look == .floating && view.picked?.signal==left && wheel.hitTest(.zero)==nil)
        func centerAlpha()->CGFloat {
            RunLoop.main.run(until:Date().addingTimeInterval(0.23))
            let bitmap=wheel.bitmapImageRepForCachingDisplay(in:wheel.bounds)!
            wheel.cacheDisplay(in:wheel.bounds,to:bitmap)
            return bitmap.colorAt(x:bitmap.pixelsWide/2,y:bitmap.pixelsHigh/2)!.alphaComponent
        }
        precondition(centerAlpha()<0.05)
        key("d",flags:.command)
        precondition(wheel.look == .floating)
        key("d")
        precondition(wheel.look == .radial && centerAlpha()>0.9)
        precondition(ticks==1 && fired.isEmpty && view.picked?.signal==left)
        view.mouseDragged(with:mouse(.leftMouseDragged,740))
        key("c")
        precondition(wheel.look == .floating && ticks==2)
        view.mouseUp(with:mouse(.leftMouseUp,740))
        precondition(fired==[style.slots[style.slots.count/4]])
        // Begin another drag during the exit. A stale exit must never hide the new wheel.
        view.cancelLayer() // Clear the active note before using practice-only C/D shortcuts.
        key("d")
        view.mouseDown(with:mouse(.leftMouseDown,600))
        view.mouseDragged(with:mouse(.leftMouseDragged,460))
        precondition(view.subviews.filter { $0 is GlassWheel }.count==1 && wheel.superview==nil)
        view.mouseUp(with:mouse(.leftMouseUp,600))
        precondition(fired.count==1)
        RunLoop.main.run(until:Date().addingTimeInterval(0.18))
        precondition(!view.subviews.contains { $0 is GlassWheel })
        print("Glass: \(style.slots.count) directions, C/D transparency, live switch, instant direction, cancellation and cleanup OK")
    }

    // Drive both wheel appearances through real gestures, archive and copy preview.
    func checkWheelContext(_ pack:SignalPack?,mixedCount:Int?=nil) throws {
        let suite="huh.wheel.context."+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        defaults.set(try JSONEncoder().encode([String:PackLocation]()),forKey:"packLocations")
        let prefs=Preferences(defaults:defaults)
        if let pack { try prefs.connect(pack.location); prefs.wheelStyle=pack.style }
        let store=Archive(directory:archive.directory.appendingPathComponent(suite))
        let bridge=Bridge(store:defaults)
        if let mixedCount,let pack {
            prefs.wheelStyle = .native
            var profile=prefs.profile
            profile.resize(mixedCount)
            let icon=SignalAsset(packID:pack.style.rawValue,signal:"alert")
            let sound=SignalAsset(packID:pack.style.rawValue,signal:"ask")
            profile.mix.icons["?"]=icon
            profile.mix.sounds["?"] = .asset(sound)
            profile.mix.effects["?"] = .off
            profile.mix.sounds["!"] = .original
            prefs.updateProfile(profile)
            let reloaded=Preferences(defaults:defaults,legacyAssets:nil)
            precondition(reloaded.profile==profile && reloaded.profile.geometry.slots.count==mixedCount)
            let resolved=profile.icon("?",packs:prefs.packs)
            precondition(resolved.pack?.icons[resolved.signal] === prefs.packs["league"]?.icons["alert"])
            let cue=prefs.soundChoice("?",profile:profile,bank:nil)
            precondition(cue==sound && prefs.packs[cue!.packID]?.sound(for:cue!.signal) === prefs.packs["league"]?.sound(for:"ask"))
            precondition(prefs.soundChoice("?",profile:profile,bank:WorkPreset.mute)==nil)
            precondition(prefs.soundChoice("!",profile:profile,bank:"league")==SignalAsset(packID:"native",signal:"!"))
            prefs.audio=false
            precondition(prefs.soundChoice("?",profile:profile,bank:nil)==nil)
            prefs.audio=true
            prefs.disconnect("league")
            precondition(prefs.missingPackIDs(for:prefs.library.current)==["league"] && prefs.profile.icon("?",packs:prefs.packs).signal=="?")
            try prefs.connect(pack.location)
            precondition(prefs.missingPackIDs(for:prefs.library.current).isEmpty && prefs.profile==profile)
        }
        let slots=prefs.profile.order
        let signals=[slots[0],slots[slots.count/4]]
        var groups=[HistoryGroup]()
        for (index,look) in [WheelAppearance.floating,.radial].enumerated() {
            prefs.wheelAppearance=look
            prefs.editingSignal=signals[index]
            prefs.bind(prefs.templates[index],to:prefs.editingSignal)
            let host=NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
            let view=FreezeView(image:image,size:size,wheel:prefs.wheelActive,practice:true,pack:prefs.pack,profile:prefs.profile,packs:prefs.packs)
            view.prefs=prefs
            host.contentView=view
            func event(_ type:NSEvent.EventType,_ location:CGPoint)->NSEvent {
                NSEvent.mouseEvent(with:type,location:location,modifierFlags:[],timestamp:0,
                                   windowNumber:host.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
            }
            let end=index==0 ? CGPoint(x:600,y:540) : CGPoint(x:740,y:400)
            view.mouseDown(with:event(.leftMouseDown,CGPoint(x:600,y:400)))
            view.mouseDragged(with:event(.leftMouseDragged,end))
            precondition(view.subviews.contains { ($0 as? GlassWheel)?.look==look })
            view.mouseUp(with:event(.leftMouseUp,end))
            if mixedCount != nil {
                precondition(view.subviews.contains { $0 is PingFeedback } == (index==1))
            }
            var marks=[Mark]()
            view.onSave={ batch,action in
                precondition(action == .copy)
                marks=batch
            }
            view.keyDown(with:NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,
                windowNumber:host.windowNumber,context:nil,characters:"\r",charactersIgnoringModifiers:"\r",
                isARepeat:false,keyCode:36)!)
            precondition(marks.count==1 && marks[0].signal==signals[index] && marks[0].intent==prefs.templates[index].bound)
            let folder=try store.save(marks,image:image)
            let first=store.recent().first { $0.0==folder }!.1
            groups.append(HistoryGroup(id:folder,marks:store.read(folder,first:first)))
        }
        prefs.bind(nil,to:signals[1])
        bridge.prepare(groups:groups)
        var review=bridge.outgoing!
        precondition(review.context.blocks.map(\.role)==[.target,.reference])
        precondition(review.context.blocks[1].suggested && review.context.blocks[1].link==1)
        precondition(review.frames==[1,2] && review.text.contains("图2#1") && review.text.contains("建议关联R1"))
        review.override = .text
        precondition(review.frames.isEmpty && !review.text.contains(".png") && review.text.contains("参考布局"))
        print("Merged: \(slots.count)-way C/D gestures -> intent snapshots -> archive -> cross-frame copy preview OK")
    }
}
