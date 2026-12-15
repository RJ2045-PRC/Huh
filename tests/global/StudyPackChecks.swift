import AppKit

extension PracticeRecords {
    func checkStudyPack(_ draft: DraftRecords, manifestURL: URL, league: SignalStyle) throws {
        let suite="huh.pack."+UUID().uuidString, fm=FileManager.default
        let defaults=UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let root=archive.directory.appendingPathComponent("study")
        let textures=root.appendingPathComponent("textures")
        try fm.createDirectory(at:textures,withIntermediateDirectories:true)
        let icon=textures.appendingPathComponent("study.png")
        let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:128,pixelsHigh:128,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:32)!
        rep.bitmapData?.initialize(repeating:0,count:rep.bytesPerRow*128)
        try rep.representation(using:.png,properties:[:])!.write(to:icon)
        let location=PackLocation(manifest:root.appendingPathComponent("pack.json"),directory:root)
        let keys=["ask","alert","confirm","flag"]
        func write(_ path:String="textures/study.png",order:[String]=keys,effect:String="rise")throws {
            let entries=Dictionary(uniqueKeysWithValues:Set(order).map { ($0,["label":$0,"icon":path,"effect":effect]) })
            let body:[String:Any]=["version":1,"id":"study","name":"阅读","source":"test","wheel":order,"signals":entries]
            try JSONSerialization.data(withJSONObject:body).write(to:location.manifest)
        }
        try write()
        defaults.set(try JSONEncoder().encode([String:PackLocation]()),forKey:"packLocations")
        let prefs=Preferences(defaults:defaults)
        precondition(!prefs.quiet && prefs.wheelStyle == .native && prefs.effects)
        precondition(prefs.appIcon == .blueberry && prefs.appIcon.resource=="Huh")
        defaults.set("unknown",forKey:"appIcon")
        precondition(Preferences(defaults:defaults).appIcon == .blueberry)
        defaults.removeObject(forKey:"appIcon")
        let resources=try AppIcon.allCases.map { icon -> Data in
            let url=Bundle.main.url(forResource:icon.resource,withExtension:"icns")!
            let data=try Data(contentsOf:url)
            precondition(NSImage(data:data)?.isValid==true && NSImage(named:icon.resource) != nil)
            return data
        }
        precondition(Set(resources).count==7)
        precondition(prefs.wheelAppearance == .floating)
        let statusMenu=NSMenu()
        let background=prefs.backgroundMenuItem()
        statusMenu.addItem(background)
        precondition(background.title=="显示轮盘背景" && background.state == .off)
        statusMenu.performActionForItem(at:0)
        precondition(background.state == .on && prefs.wheelAppearance == .radial)
        precondition(Preferences(defaults:defaults).wheelAppearance == .radial)
        statusMenu.performActionForItem(at:0)
        precondition(background.state == .off && prefs.wheelAppearance == .floating)
        print("Status menu: native action changes background in both directions, preference survives reload")
        prefs.wheelAppearance = .floating
        prefs.effects=false
        try prefs.connect(location)
        precondition(prefs.wheelStyle == .native && prefs.audioStyle == .native)
        prefs.wheelStyle=prefs.packs["study"]!.style
        let loaded=prefs.pack!
        precondition(loaded.icons.count==4 && loaded.effect(for:"ask") == .rise && loaded.sound(for:"?")==nil)
        precondition(prefs.audioStyle == .native && prefs.wheelStyle.rawValue=="study")
        prefs.wheelStyle = .native
        try prefs.reload(loaded)
        precondition(prefs.wheelStyle == .native && prefs.audioStyle == .native)
        prefs.wheelStyle=prefs.packs["study"]!.style
        try prefs.connect(location,forAudio:true)
        var profile=prefs.profile
        profile.move("ask",to:3)
        prefs.updateProfile(profile)
        let restored=Preferences(defaults:defaults)
        precondition(restored.profile==profile && restored.audioPack != nil && !restored.effects)
        precondition(Pane.settings==[.general,.keys,.copying,.privacy,.about] && Pane.copying.rawValue=="复制与插件")
        try checkLibraryWindow(draft, prefs: prefs, defaults: defaults, profile: profile, manifestURL: manifestURL, league: league)
        func reject() {
            do { try prefs.connect(location); preconditionFailure("Invalid pack accepted") }
            catch { precondition(prefs.profile==profile && prefs.pack?.icons.count==4) }
        }
        let working=prefs.pack!
        try write(order:["ask","alert","confirm","other"])
        reject()
        precondition(prefs.pack === working)
        let incompatible=Preferences(defaults:defaults,legacyAssets:nil)
        precondition(incompatible.wheelStyle == .native && incompatible.library.current.styleID=="study")
        precondition(incompatible.missingPackIDs(for:incompatible.library.current)==["study"])
        try write()
        try incompatible.connect(location,replacing:"study",requiredBy:incompatible.library.current)
        precondition(incompatible.profile==profile && incompatible.missingPackIDs(for:incompatible.library.current).isEmpty)
        print("Layout compatibility: incompatible revision, retained working layout, restart fallback and reconnect OK")
        try write(order:["ask","ask","flag","alert"]); reject()
        try write(effect:"script"); reject()
        try write("../study.png"); reject()
        try write("textures/absent.png"); reject()
        try fm.createSymbolicLink(at:textures.appendingPathComponent("link.png"),withDestinationURL:icon)
        try write("textures/link.png"); reject()
        precondition(defaults.string(forKey:"audioStyle")=="study")
        let fallback=Preferences(defaults:defaults)
        precondition(fallback.audioStyle == .native && fallback.missingAudioID=="study" && defaults.string(forKey:"audioStyle")=="study")
        precondition(fallback.wheelStyle == .native && fallback.unavailablePacks["study"] != nil)
        try write()
        try fallback.connect(location,replacing:"study")
        precondition(fallback.unavailablePacks.isEmpty && fallback.wheelStyle.rawValue=="study" && fallback.profile==profile && fallback.audioPack != nil)
        precondition(fallback.missingAudioID==nil && Preferences(defaults:defaults).audioStyle.rawValue=="study")
        prefs.disconnect("study")
        precondition(Preferences(defaults:defaults).audioStyle == .native)
        precondition(prefs.packs.isEmpty && prefs.wheelStyle == .native && prefs.audioStyle == .native && fm.fileExists(atPath:icon.path))
        print("Pack: four-way import, separate audio, restart, invalid layout/effect/path/link rejection and disconnect OK")
    }
}
