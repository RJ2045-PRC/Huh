import Foundation

func checkPackExchange(_ pack:SignalPack,directory:URL)throws {
    let suite="huh.reconnect."+UUID().uuidString
    let store=UserDefaults(suiteName:suite)!
    defer { store.removePersistentDomain(forName:suite) }
    store.set(try JSONEncoder().encode(Shortcut.finishDefaults[0]),forKey:"shortcut")
    let prefs=Preferences(defaults:store,legacyAssets:nil)
    let id=pack.style.rawValue
    let file=directory.appendingPathComponent("external.json")
    defer { try? FileManager.default.removeItem(at:file) }
    try prefs.connect(pack.location)
    var source=WorkPreset(policy:HandoffPolicy(name:"外部八向"),styleID:id,soundBank:id)
    source.policy.shareSource=true
    try prefs.exportPreset(source,to:file)
    let snapshot=try prefs.prepareImport(from:file)
    precondition(!snapshot.preset.policy.shareSource)
    var foreign=try JSONSerialization.jsonObject(with:Data(contentsOf:file)) as! [String:Any]
    var policy=foreign["policy"] as! [String:Any]
    policy["shareSource"]=true
    foreign["policy"]=policy
    try JSONSerialization.data(withJSONObject:foreign).write(to:file)
    let untrusted=try prefs.prepareImport(from:file)
    precondition(!untrusted.preset.policy.shareSource)
    source.policy.shareSource=false
    precondition(snapshot.directionCount==8 && snapshot.preset.profiles[id]?.intent("ask")==pack.style.standard("ask"))
    var wheel=source.profile(pack.style)
    wheel.mix.icons["ask"]=SignalAsset(packID:"native",signal:"!")
    wheel.mix.sounds["ask"] = .asset(SignalAsset(packID:id,signal:"alert"))
    wheel.mix.effects["ask"] = .off
    source.profiles[id]=wheel
    try prefs.exportPreset(source,to:file)
    let bytes=try Data(contentsOf:file)
    precondition(!String(decoding:bytes,as:UTF8.self).contains(pack.location.directory.path))
    prefs.disconnect(id)
    let receiver=Preferences(defaults:store,legacyAssets:nil)
    let active=receiver.library.active
    let request=try receiver.prepareImport(from:file)
    precondition(request.missingPackIDs==[id] && request.directionCount==8)
    try Data("changed".utf8).write(to:file)
    try receiver.addImported(request,name:request.suggestedName)
    let added=receiver.library.items.last!
    precondition(receiver.library.active==active && receiver.missingPackIDs(for:added)==[id])
    // A valid manifest with the same ID may still be incompatible with this preset.
    let partial=directory.appendingPathComponent("partial-pack.json")
    defer { try? FileManager.default.removeItem(at:partial) }
    let candidate=PackLocation(manifest:partial,directory:pack.location.directory)
    let manifest=try Data(contentsOf:pack.location.manifest)
    func variant(without kind:String,signal:String)throws {
        var body=try JSONSerialization.jsonObject(with:manifest) as! [String:Any]
        var entries=body["signals"] as! [String:[String:Any]]
        entries[signal]!.removeValue(forKey:kind)
        body["signals"]=entries
        try JSONSerialization.data(withJSONObject:body).write(to:partial)
    }
    try variant(without:"sound",signal:"alert")
    let pathBefore=store.data(forKey:"packLocations")
    do {
        try receiver.connect(candidate,replacing:id,requiredBy:added)
        preconditionFailure("Accepted a missing sound on reconnect")
    } catch { precondition(error.localizedDescription.contains("缺少音效 alert")) }
    precondition(receiver.packs[id]==nil && store.data(forKey:"packLocations")==pathBefore)
    precondition(receiver.library.active==active && receiver.library.items.last==added)
    // An unrelated preset may use this pack. Keep it available and flag only the broken one.
    try receiver.connect(candidate)
    let incomplete=Preferences(defaults:store,legacyAssets:nil)
    precondition(incomplete.missingPackIDs(for:added)==[id] && incomplete.missingPackIDs(for:incomplete.library.current).isEmpty)
    var mixed=WorkPreset(policy:HandoffPolicy(name:"混搭图标"))
    var native=WheelProfile(.native)
    native.mix.icons["!"]=SignalAsset(packID:id,signal:"ask")
    mixed.profiles["native"]=native
    receiver.library.save(mixed,activate:false)
    precondition(receiver.missingPackIDs(for:mixed).isEmpty)
    let old=receiver.packs[id]
    try variant(without:"icon",signal:"ask")
    do {
        try receiver.connect(candidate,replacing:id,requiredBy:added)
        preconditionFailure("Repair broke another preset")
    } catch { precondition(error.localizedDescription.contains("缺少图标 ask")) }
    precondition(receiver.packs[id] === old && receiver.missingPackIDs(for:mixed).isEmpty)
    let changed=Preferences(defaults:store,legacyAssets:nil)
    precondition(changed.missingPackIDs(for:mixed)==[id] && changed.missingPackIDs(for:added).isEmpty)
    precondition(changed.library.items.last==mixed && native.icon("!",packs:changed.packs).signal=="!")
    try changed.connect(pack.location,replacing:id,requiredBy:mixed)
    let repaired=Preferences(defaults:store,legacyAssets:nil)
    precondition(repaired.missingPackIDs(for:mixed).isEmpty && repaired.missingPackIDs(for:added).isEmpty)
    precondition(repaired.library.active==active && repaired.library.items==changed.library.items)
    precondition(native.icon("!",packs:repaired.packs).signal=="ask")
    print("Pack compatibility: missing sound, icon-only mismatch, stale manifest after restart and unaffected presets OK")
    receiver.disconnect(id)
    receiver.library.select(added.id)
    precondition(receiver.wheelStyle == .native && receiver.library.current.styleID==id)
    try receiver.reconnectLeague(at:pack.location.directory,requiredBy:added)
    let restored=Preferences(defaults:store,legacyAssets:nil)
    let saved=restored.library.current
    precondition(saved.id==added.id && restored.missingPackIDs(for:saved).isEmpty && restored.wheelStyle==pack.style)
    precondition(restored.profile.order==wheel.order && restored.profile.mix==wheel.mix)
    precondition(restored.profile.icon("ask",packs:restored.packs).signal=="!" && restored.profile.effect("ask",packs:restored.packs)==nil)
    precondition(restored.profile.intent("ask")==pack.style.standard("ask"))
    try restored.exportPreset(saved,to:file)
    let roundTrip=try Data(contentsOf:file)
    precondition(bytes==roundTrip)
    print("External preset: snapshot, disconnected import, reconnect, restart and byte-identical re-export OK")
}

func checkPresetExchange(_ directory:URL)throws {
    let fm=FileManager.default
    let folder=directory.appendingPathComponent("preset-exchange-"+UUID().uuidString,isDirectory:true)
    try fm.createDirectory(at:folder,withIntermediateDirectories:true)
    defer { try? fm.removeItem(at:folder) }
    let suite="huh.preset-exchange."+UUID().uuidString
    let store=UserDefaults(suiteName:suite)!
    defer { store.removePersistentDomain(forName:suite) }

    let endpoint="https://exchange-fixture.invalid/v1/chat/completions"
    let thread="fixture-local-thread"
    let history="fixture-local-history"
    store.set(endpoint,forKey:"intent.service")
    store.set(thread,forKey:"pinnedID")
    store.set([history],forKey:"pending")
    // A shortcut reserved for finishing prevents global registration in this fixture.
    store.set(try JSONEncoder().encode(Shortcut.finishDefaults[0]),forKey:"shortcut")
    let path=folder.appendingPathComponent("fixture-local-assets",isDirectory:true)
    let location=PackLocation(manifest:path.appendingPathComponent("pack.json"),directory:path)
    store.set(try JSONEncoder().encode(["fixture-icon":location]),forKey:"packLocations")
    let prefs=Preferences(defaults:store,resources:folder,legacyAssets:nil)

    let native=SignalStyle.native
    var wheel=WheelProfile(native)
    wheel.move("!",to:0)
    let four=wheel.order
    wheel.resize(8)
    wheel.move("★",to:1)
    wheel.remove("✕")
    let icon=SignalAsset(packID:"fixture-icon",signal:"art")
    let sound=SignalAsset(packID:"fixture-sound",signal:"cue")
    let bank="fixture-bank"
    wheel.mix.icons["?"]=icon
    wheel.mix.sounds["★"] = .asset(sound)
    wheel.mix.sounds["!"] = .muted
    wheel.mix.effects["★"] = .pulse
    wheel.mix.effects["?"] = .off
    let template=prefs.templates[1]
    wheel.set(template.bound,for:"?")
    wheel.set(SignalIntent("旁注","保留数字与单位。",role:.bookmark),for:"★")
    let name=String(repeating:"研",count:24)
    let policy=HandoffPolicy(name:name,mode:.compact,pictures:.regions,
                             guide:"核对单位和比较基准。",expanded:true)
    let source=WorkPreset(policy:policy,profiles:[native.rawValue:wheel],soundBank:bank)
    let active=prefs.library.active
    prefs.library.save(source,activate:false)
    let originalItems=prefs.library.items
    let before=store.persistentDomain(forName:suite)!

    let file=folder.appendingPathComponent("shared.json")
    try prefs.exportPreset(source,to:file)
    let data=try Data(contentsOf:file)
    let json=try JSONSerialization.jsonObject(with:data) as! [String:Any]
    precondition(Set(json.keys)==["format","version","policy","styleID","profiles","soundBank"])
    precondition(json["version"] as? Int==1 && json["format"] as? String=="huh.preset")
    let exported=String(decoding:data,as:UTF8.self)
    for privateValue in [source.id.uuidString,template.id.uuidString,active.uuidString,"templateID",
                         "exchange-fixture.invalid",thread,history,path.lastPathComponent] {
        precondition(!exported.localizedCaseInsensitiveContains(privateValue),"Private field exported: \(privateValue)")
    }

    var legacyPolicy=json["policy"] as! [String:Any]
    precondition(legacyPolicy["engine"] as? String=="结构化文本" && legacyPolicy["model"] as? String=="deepseek-flash")
    legacyPolicy["engine"]="类 Jev"
    legacyPolicy["model"]="fixture-chat-model"
    var legacyDocument=json
    legacyDocument["policy"]=legacyPolicy
    let oldFile=folder.appendingPathComponent("legacy.json")
    try JSONSerialization.data(withJSONObject:legacyDocument).write(to:oldFile)
    let legacy=try prefs.prepareImport(from:oldFile)
    precondition(legacy.preset.policy==policy)
    let reexport=folder.appendingPathComponent("reexport.json")
    try prefs.exportPreset(legacy.preset,to:reexport)
    let reexported=try Data(contentsOf:reexport)
    precondition(reexported==data)

    let preview=try prefs.prepareImport(from:file)
    precondition(preview.preset.policy==policy && preview.preset.styleID==native.rawValue)
    precondition(preview.preset.soundBank==bank && preview.directionCount==8)
    let references=Set([icon.packID,sound.packID,bank])
    precondition(references.isSubset(of:preview.packIDs) && Set(preview.missingPackIDs)==references)
    var expected=wheel
    expected.set(template.value,for:"?")
    let importedWheel=preview.preset.profile(native)
    precondition(importedWheel==expected && importedWheel.order.count==8)
    var resized=importedWheel
    resized.resize(4)
    precondition(resized.order==four)
    precondition(preview.suggestedName != name && preview.suggestedName.count<=24)
    var suggested=preview.preset.duplicate()
    suggested.policy.name=preview.suggestedName
    precondition(prefs.library.valid(suggested))
    precondition(prefs.library.active==active && prefs.library.items==originalItems)
    precondition(NSDictionary(dictionary:before).isEqual(to:store.persistentDomain(forName:suite)!))

    func assertRejected(_ label:String,_ action:()throws->Void) {
        do { try action(); preconditionFailure("Accepted \(label)") }
        catch { }
    }

    for invalidName in [name," \n "] {
        assertRejected("invalid import name \(invalidName.debugDescription)") {
            try prefs.addImported(preview,name:invalidName)
        }
    }
    precondition(prefs.library.items==originalItems)
    prefs.library.save(suggested,activate:false)
    assertRejected("name taken after preview") {
        try prefs.addImported(preview,name:preview.suggestedName)
    }
    precondition(prefs.library.items==originalItems+[suggested])

    try prefs.addImported(preview,name:"本机导入")
    let imported=prefs.library.items.first { $0.name=="本机导入" }!
    precondition(imported.id != source.id && imported.id != active && imported.id != suggested.id)
    precondition(prefs.library.active==active && prefs.library.items.first { $0.id==source.id }==source)
    var expectedPolicy=policy
    expectedPolicy.name="本机导入"
    precondition(imported.policy==expectedPolicy && imported.soundBank==bank && imported.profile(native)==expected)
    var templates=prefs.templates
    templates[1].value.instruction="这项编辑只影响本机模板。"
    prefs.saveTemplates(templates)
    let restored=Preferences(defaults:store,resources:folder,legacyAssets:nil)
    precondition(restored.library.active==active && restored.library.items.first { $0.id==imported.id }==imported)
    precondition(restored.library.items.first { $0.id==source.id }?.profile(native).intent("?")==templates[1].bound)

    let invalid=folder.appendingPathComponent("invalid.json")
    func rejectJSON(_ value:Any,label:String)throws {
        try JSONSerialization.data(withJSONObject:value).write(to:invalid)
        assertRejected(label) { _=try prefs.prepareImport(from:invalid) }
    }
    var malformed=json
    malformed["format"]="huh.pack"
    try rejectJSON(malformed,label:"wrong file type")
    malformed=json
    malformed["version"]=2
    try rejectJSON(malformed,label:"unknown version")
    malformed=json
    malformed["profiles"]=[]
    try rejectJSON(malformed,label:"invalid profile structure")
    var profiles=json["profiles"] as! [String:[String:Any]]
    var nativeProfile=profiles[native.rawValue]!
    var base=nativeProfile["wheel"] as! [String:Any]
    base["order"]=["?","!","✓","?"]
    nativeProfile["wheel"]=base
    profiles[native.rawValue]=nativeProfile
    malformed=json
    malformed["profiles"]=profiles
    try rejectJSON(malformed,label:"repeated direction")
    base["order"]=["?","!","✓","非法方向"]
    nativeProfile["wheel"]=base
    profiles[native.rawValue]=nativeProfile
    malformed=json
    malformed["profiles"]=profiles
    try rejectJSON(malformed,label:"invalid direction")
    malformed=json
    malformed["soundBank"]="../local/assets"
    try rejectJSON(malformed,label:"embedded path")
    let limit=1_048_576
    try (data+Data(repeating:0x20,count:limit-data.count)).write(to:invalid)
    _=try prefs.prepareImport(from:invalid)
    try (data+Data(repeating:0x20,count:limit+1-data.count)).write(to:invalid)
    assertRejected("file over 1 MiB") { _=try prefs.prepareImport(from:invalid) }
    print("Preset exchange: portable round trip, 4/8 directions, missing packs, intent snapshots, naming, persistence and invalid files OK")
}
