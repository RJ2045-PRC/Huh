import AppKit
func checkCreator(_ parent:URL)throws {
    let guide=PackGuide()
    let instructions=try guide.instructions()
    precondition(instructions.contains("请为 Huh?") && instructions.contains("pack.schema.json"))
    let themed=try guide.instructions(theme:"  深海探险  ")
    precondition(themed.contains("请为 Huh? 制作一套「深海探险」") && themed.contains("pack.schema.json"))
    let schema=try JSONSerialization.jsonObject(with:Data(guide.read("examples/pack.schema.json").utf8)) as! NSDictionary
    let entries=schema.value(forKeyPath:"properties.signals.additionalProperties.properties.preset.enum") as! [String]
    precondition(Set(entries)==Set(SignalIntent.presets.keys))
    let root=try guide.example(in:parent)
    let url=root.appendingPathComponent("pack.json")
    let pack=try SignalPack(PackLocation(manifest:url,directory:root))
    precondition(pack.icons.count==4 && pack.manifest.wheel==["ask","alert","confirm","flag"])
    let suite="Huh.CreatorTests."+UUID().uuidString
    let defaults=UserDefaults(suiteName:suite)!
    defer { defaults.removePersistentDomain(forName:suite) }
    let prefs=Preferences(defaults:defaults,legacyAssets:nil)
    let examples=URL(fileURLWithPath:"examples",isDirectory:true)
    let folder=examples.appendingPathComponent("packs/Huh-Example")
    let sample=try SignalPack(PackLocation(manifest:folder.appendingPathComponent("pack.json"),directory:folder))
    precondition(sample.icons.count==4 && sample.manifest.wheel.allSatisfy { sample.sound(for:$0) != nil })
    for language in ["en","zh-CN"] {
        let file=examples.appendingPathComponent("presets/dashboard."+language+".json")
        let preview=try prefs.prepareImport(from:file)
        precondition(preview.directionCount==4 && preview.missingPackIDs.isEmpty)
        precondition(preview.preset.profile(.native).intent("?").role == .check)
    }
    precondition(prefs.packs.isEmpty && defaults.data(forKey:"packLocations")==nil)
    try prefs.connect(pack)
    precondition(prefs.packs[pack.style.rawValue] === pack && defaults.data(forKey:"packLocations") != nil)
    precondition(prefs.wheelStyle == .native && prefs.audioStyle == .native)
    prefs.wheelStyle=pack.style
    precondition(prefs.wheelStyle == pack.style && prefs.audioStyle == .native)
    do { _=try guide.example(in:parent); preconditionFailure("overwrote existing directory") } catch {}
    let original=try String(contentsOf:url,encoding:.utf8)
    let probe=parent.appendingPathComponent("probe.json")
    let bad=[original.replacingOccurrences(of:"\"version\" : 1",with:#""version":1,"version":2"#),
             original.replacingOccurrences(of:"\"label\" : \"提问\"",with:#""label":"提问","la\u0062el":"冲突""#),
             String(original.dropLast())+",}"]
    for text in bad {
        precondition(text != original)
        try text.write(to:probe,atomically:true,encoding:.utf8)
        do { _=try SignalPack.read(probe); preconditionFailure("invalid JSON accepted") } catch {}
    }
    print("Creator: custom theme, schema presets, preview, confirmed import, explicit wheel application, no overwrite, nested duplicate keys and trailing commas OK")
}
