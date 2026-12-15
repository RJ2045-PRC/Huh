import AppKit

func externalPack(_ path: String, manifestURL: URL) throws -> SignalPack {
    try SignalPack(PackLocation(manifest:manifestURL,directory:URL(fileURLWithPath:path)))
}

extension PracticeRecords {
    func checkLeaguePack(_ draft: DraftRecords, manifestURL: URL) throws -> SignalStyle {
        let edge = draft.edge
        let question = draft.question
        let manifest=try SignalPack.read(manifestURL)
        do {
            let temp=archive.directory.appendingPathComponent("invalid-manifest.json")
            func checkFailure(_ reason:String) {
                do { _=try SignalPack.read(temp); preconditionFailure("Invalid manifest accepted") }
                catch { precondition(error.localizedDescription.contains(reason),error.localizedDescription) }
            }
            checkFailure("找不到文件")
            try Data().write(to:temp)
            checkFailure("文件为空")
            try Data(repeating:32,count:65537).write(to:temp)
            checkFailure("超过 64 KiB")
            try Data("{}".utf8).write(to:temp)
            checkFailure("无法解析")
            print("Manifest: missing, empty, oversized and invalid JSON distinguished")
        }
        let league=manifest.style
        func soundName(_ id:String)->String? {
            manifest.signals[SignalStyle.nativeIDs[id] ?? id]?.sound.map { URL(fileURLWithPath:$0).deletingPathExtension().lastPathComponent }
        }
        let expectations = ["危险","推进","正在路上","全力进攻","请求协助","需要视野","敌人消失","敌方视野"]
        precondition(league.slots.map { league.labels[$0]! } == expectations && league.question == league.slots[6])
        precondition(SignalStyle.native.slots == ["?", "!", "✓", "⚑"])
        let cues = ["SRP_12","SRP_9","OnMyWay","SRP_4","ComeHere","SRP_7","MIA","AreaIsWarded"]
        for (i, label) in league.slots.enumerated() {
            let angle = CGFloat(i) * .pi / 4
            let cursor = CGPoint(x:point.x+137*sin(angle),y:point.y-137*cos(angle))
            precondition(league.direction(from:point,to:cursor,in:size) == i)
            precondition(soundName(label) == cues[i])
        }
        precondition(league.direction(from:point,to:CGPoint(x:point.x-WheelSizing(style:league,screen:size).cancelRadius*0.9,y:point.y),in:size) == nil)
        precondition(league.direction(from:edge.point,to:league.center(for:edge.point,in:size),in:size) == nil)
        precondition(SignalStyle.native.slots.map { soundName($0) } == ["MIA","SRP_12","OnMyWay","Base"])
        let invalid = archive.directory.appendingPathComponent("missing")
        do {
            _ = try externalPack(invalid.path, manifestURL: manifestURL)
            preconditionFailure("Incomplete package should fail")
        } catch is BridgeError {}
        print("Wheel: eight directions, cancel, native mix and missing directory OK")
        do {
            let suite="local.huh.test."+UUID().uuidString
            let defaults=UserDefaults(suiteName:suite)!
            defer { defaults.removePersistentDomain(forName:suite) }
            let oldLayout=Array(expectations.reversed())
            defaults.set(try JSONSerialization.data(withJSONObject:["order":oldLayout,"overrides":["危险":["name":"警示","instruction":"检查这里"]]]),forKey:"wheel.profile.league")
            let migrated=WheelProfile.load(league,from:defaults)
            precondition(migrated.order==Array(league.slots.reversed()) && migrated.intent("alert").name=="警示")
            var custom=WheelProfile(league)
            let check=SignalIntent("核对数据","核实单位与计算过程。")
            custom.move(league.question,to:0)
            custom.set(check,for:league.question)
            precondition(custom.order[0] == league.question && custom.order[6] == "alert")
            precondition(soundName(custom.order[0]) == "MIA")
            custom.save(league,to:defaults)
            var native=WheelProfile.load(.native,from:defaults)
            precondition(native == WheelProfile(.native))
            native.move("⚑",to:1)
            native.set(check,for:"⚑")
            native.save(.native,to:defaults)
            precondition(WheelProfile.load(.native,from:defaults) == native && native.order == ["?", "⚑", "✓", "!"])
            precondition(WheelProfile.load(league,from:defaults) == custom)
            var slots=custom
            slots.remove(league.question)
            precondition(slots.order[0].isEmpty && slots.firstSignal == "push" && slots.isValid(for:league))
            slots.place("like",at:0,style:league)
            slots.place("like",at:1,style:league)
            precondition(slots.order[0] == "push" && slots.order[1] == "like" && slots.active.count == 8)
            slots.place(league.question,at:1,style:league)
            precondition(slots.intent(league.question) == check && !slots.active.contains("like"))
            slots.place("★",at:0,style:league)
            precondition(slots.order[0] == "push")
            for id in slots.active { slots.remove(id) }
            slots.save(league,to:defaults)
            precondition(WheelProfile.load(league,from:defaults) == slots && slots.firstSignal == nil)
            slots.place("celebrate",at:6,style:league)
            slots.save(league,to:defaults)
            precondition(WheelProfile.load(league,from:defaults).firstSignal == "celebrate")
            var alternate=native
            alternate.place("★",at:3,style:.native)
            precondition(alternate.isValid(for:.native) && alternate.order[3] == "★")
            var tagged=mark
            tagged.intent=native.intent("⚑")
            let location=try archive.save([tagged],image:image)
            native.set(.standard("⚑"),for:"⚑")
            native.save(.native,to:defaults)
            let read=archive.recent().first { $0.0.lastPathComponent == location.lastPathComponent }!.1
            precondition(saved[0].1.intent == nil && read.intent == check && read.summary.contains(check.name))
            precondition(read.located(hash:hash,size:size,window:nil,clusters:[])?.intent == check)
            let history=HistoryGroup(id:location,marks:[question,read])
            precondition(history.matches("") && history.matches("计算过程") && history.matches("核对数据"))
            precondition(!history.matches("不匹配的历史关键词"))
            print("Home: matching non-first annotation by signal name and intention OK")
            for bad in [SignalIntent(" ",""),SignalIntent(String(repeating:"x",count:SignalIntent.nameLimit+1),""),SignalIntent("标题",String(repeating:"字",count:501))] {
                custom.set(bad,for:league.question)
                precondition(!custom.isValid(for:league))
            }
            defaults.set(try JSONEncoder().encode(native),forKey:"wheel.profile."+league.rawValue)
            precondition(WheelProfile.load(league,from:defaults) == WheelProfile(league))
            print("Customization: direction swap, sound, independent profiles, archived intent and invalid profile fallback OK")
        }
        if let external = ProcessInfo.processInfo.environment["HUH_LOL_ASSETS"] {
            let pack = try externalPack(external, manifestURL: manifestURL)
            let suite="huh.migrate."+UUID().uuidString
            let defaults=UserDefaults(suiteName:suite)!
            defer { defaults.removePersistentDomain(forName:suite) }
            defaults.set(external,forKey:"leagueDirectory")
            for path in ["Huh.app","Previews/Global-02/Huh.app","Elsewhere/Huh.app"] {
                let resources=archive.directory.appendingPathComponent(path+"/Contents/Resources")
                try FileManager.default.createDirectory(at:resources,withIntermediateDirectories:true)
                try FileManager.default.copyItem(at:manifestURL,to:resources.appendingPathComponent("HuhLeague.json"))
                let migrated=Preferences(defaults:defaults,resources:resources,legacyAssets:nil)
                precondition(migrated.unavailablePacks.isEmpty && migrated.packs["league"]?.icons.count==pack.icons.count)
                let saved=try JSONDecoder().decode([String:PackLocation].self,from:defaults.data(forKey:"packLocations")!)
                precondition(saved["league"]?.manifest==resources.appendingPathComponent("HuhLeague.json"))
            }
            if let path=ProcessInfo.processInfo.environment["HUH_TEST_APP"] {
                let bundle=Bundle(url:URL(fileURLWithPath:path))!
                precondition(bundle.bundleIdentifier=="local.huh.freeze")
                let actual=Preferences(defaults:defaults,resources:bundle.resourceURL!,legacyAssets:nil)
                precondition(actual.unavailablePacks.isEmpty && actual.packs["league"]?.icons.count==pack.icons.count)
                print("Signed preview bundle: loaded migrated assets",actual.packs["league"]!.icons.count)
            }
            let moved=Preferences(defaults:defaults,legacyAssets:nil)
            precondition(moved.packs["league"] != nil)
            moved.disconnect("league")
            precondition(Preferences(defaults:defaults,legacyAssets:nil).packs.isEmpty)
            print("Migration: old directory, nested preview, moved app, restart and explicit disconnect OK")
            for signal in league.slots + SignalStyle.native.slots {
                precondition((pack.sound(for:signal)?.duration ?? 0)>0)
            }
            precondition(pack.icons.count >= 8 && pack.tick != nil)
            for signal in pack.icons.keys { precondition(pack.sound(for:signal) != nil) }
            print("Connected signals with sounds:",pack.icons.count)
            precondition(pack.sound(for:"ask") === pack.sound(for:"?"))
            precondition(pack.sound(for:"alert") !== pack.sound(for:"ask"))
            print("Local files: eight decoded icons, eight ping sounds, Base and button OK")
            compareWheels(pack)
            try checkWheelScalePreview(pack)
            try checkWheelContext(pack)
            try checkWheelContext(pack,mixedCount:4)
            try checkWheelContext(pack,mixedCount:8)
            try checkPackExchange(pack,directory:archive.directory)
            print("Mixed wheels: external artwork, independent sound, mute, disabled effects and recovery in both sizes OK")
            let profile=WheelProfile(pack.style)
            precondition(profile.intent("ask").instruction.contains("遗漏"))
            let host=NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
            let view=FreezeView(image:image,size:size,wheel:true,practice:true,pack:pack,profile:profile)
            host.contentView=view
            func event(_ type:NSEvent.EventType,_ x:CGFloat)->NSEvent {
                NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:400),modifierFlags:[],timestamp:0,
                                   windowNumber:host.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
            }
            var fired=[String]()
            view.onSignal={ fired.append($0) }
            view.mouseDown(with:event(.leftMouseDown,600))
            view.mouseDragged(with:event(.leftMouseDragged,460))
            precondition(view.subviews.contains { $0 is GlassWheel })
            view.mouseUp(with:event(.leftMouseUp,600))
            precondition(fired.isEmpty && !view.hasDraft)
            view.mouseDown(with:event(.leftMouseDown,600))
            view.mouseUp(with:event(.leftMouseUp,460))
            let feedback=view.subviews.compactMap { $0 as? PingFeedback }.first!
            precondition(fired==["ask"] && view.hasDraft && feedback.hitTest(.zero)==nil)
            RunLoop.main.run(until:Date().addingTimeInterval(0.22))
            let bitmap=feedback.bitmapImageRepForCachingDisplay(in:feedback.bounds)!
            feedback.cacheDisplay(in:feedback.bounds,to:bitmap)
            precondition((bitmap.colorAt(x:bitmap.pixelsWide/2,y:bitmap.pixelsHigh/2)?.alphaComponent ?? 0)>0)
            RunLoop.main.run(until:Date().addingTimeInterval(0.8))
            precondition(!view.subviews.contains { $0 is PingFeedback || $0 is GlassWheel })
            print("Feedback: cancel, release, nonblocking visible frame and fade cleanup OK")
        }

        if let external = ProcessInfo.processInfo.environment["HUH_LOL_ASSETS"],
           ProcessInfo.processInfo.environment["HUH_TEST_PLAYBACK"] == "1" {
            let bank = try externalPack(external, manifestURL: manifestURL)
            for cue in (Array(bank.icons.keys) + ["⚑"]).compactMap({ bank.sound(for:$0) }) + [bank.tick!] {
                cue.volume = 0
                guard cue.play() else { throw CocoaError(.fileReadCorruptFile) }
                cue.stop()
            }
            print("Audio: all available signals, Base and button started via muted NSSound")
        }
        return league
    }
}
