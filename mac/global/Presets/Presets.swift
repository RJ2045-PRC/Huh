import Foundation

enum AttachmentPolicy:String,CaseIterable,Codable {
    case auto="自动配图", window="应用窗口", regions="标注区域", text="仅文字"
    func choice(limit:Scope)->Scope? {
        if self == .text || limit == .text { return .text }
        if self == .window { return limit == .regions ? .regions : .window }
        return self == .regions ? .regions : nil
    }
}

struct HandoffPolicy:Codable,Equatable {
    var name:String
    var mode:ContextMode = .balanced
    var pictures:AttachmentPolicy = .auto
    var guide=""
    var expanded=false
    var shareSource=false
    // Version 1 readers require these two keys even for their local-only mode.
    private enum LegacyKeys:String,CodingKey { case engine,model,window }
    private enum CodingKeys:String,CodingKey { case name,mode,pictures,guide,expanded,shareSource }

    func encode(to encoder:Encoder)throws {
        var fields=encoder.container(keyedBy:CodingKeys.self)
        try fields.encode(name,forKey:.name)
        try fields.encode(mode,forKey:.mode)
        // Older readers can still open a record and use a narrower, masked image.
        try fields.encode(pictures == .window ? AttachmentPolicy.regions : pictures,forKey:.pictures)
        try fields.encode(guide,forKey:.guide)
        try fields.encode(expanded,forKey:.expanded)
        if shareSource { try fields.encode(true,forKey:.shareSource) }
        var legacy=encoder.container(keyedBy:LegacyKeys.self)
        if pictures == .window { try legacy.encode(true,forKey:.window) }
        try legacy.encode("结构化文本",forKey:.engine)
        try legacy.encode("deepseek-flash",forKey:.model)
    }
}

extension HandoffPolicy {
    init(from decoder:Decoder)throws {
        let fields=try decoder.container(keyedBy:CodingKeys.self)
        name=try fields.decode(String.self,forKey:.name)
        mode=try fields.decode(ContextMode.self,forKey:.mode)
        pictures=try fields.decode(AttachmentPolicy.self,forKey:.pictures)
        guide=try fields.decode(String.self,forKey:.guide)
        expanded=try fields.decode(Bool.self,forKey:.expanded)
        shareSource=try fields.decodeIfPresent(Bool.self,forKey:.shareSource) ?? false
        let legacy=try decoder.container(keyedBy:LegacyKeys.self)
        if pictures == .regions,try legacy.decodeIfPresent(Bool.self,forKey:.window)==true { pictures = .window }
    }
}

struct WorkPreset:Identifiable,Codable,Equatable {
    private enum CodingKeys:String,CodingKey { case id,policy,styleID,profiles }
    var id=UUID()
    var policy:HandoffPolicy
    var styleID=SignalStyle.native.rawValue
    var profiles=[String:WheelProfile]()
    static let mute=":mute"
    var soundBank:String?
    var name:String { policy.name }
    var validContent:Bool {
        let title=name.trimmingCharacters(in:.whitespacesAndNewlines)
        return !title.isEmpty && title.count<=24 && policy.guide.count<=1000
    }
    func duplicate()->Self {
        var copy=self
        copy.id=UUID()
        copy.policy.name=""
        return copy
    }
    func profile(_ style:SignalStyle)->WheelProfile {
        profiles[style.rawValue]?.restored(for:style) ?? WheelProfile(style)
    }

    // Only the selected layout and its placed signals affect playback and the card.
    var activePackIDs:Set<String> {
        var ids=Set([styleID])
        if let bank=soundBank,bank != Self.mute { ids.insert(bank) }
        if let wheel=profiles[styleID] {
            for key in wheel.active {
                if let icon=wheel.mix.icons[key] { ids.insert(icon.packID) }
                if case .asset(let sound)=wheel.mix.sounds[key] { ids.insert(sound.packID) }
            }
        }
        ids.remove("native")
        return ids
    }

    func packIssue(_ pack:SignalPack)->String? {
        guard let wheel=profiles[styleID] else { return nil }
        let id=pack.style.rawValue
        if styleID==id && !wheel.isValid(for:pack.style) { return L("轮盘布局不匹配","Wheel layout mismatch") }
        for key in wheel.active {
            if let icon=wheel.mix.icons[key],icon.packID==id,pack.icons[icon.signal]==nil {
                return L("缺少图标 ","Missing icon ")+icon.signal
            }
            if case .asset(let sound)=wheel.mix.sounds[key],sound.packID==id,pack.sound(for:sound.signal)==nil {
                return L("缺少音效 ","Missing sound ")+sound.signal
            }
        }
        return nil
    }
}

struct PresetLibrary:Codable {
    var items:[WorkPreset]
    var active:UUID
    static let windowDefaultsKey="work.windowDefaults.v1"
    static let key="work.presets.v1"
    static let mixKey="work.wheelMix.v1"
    private struct Extras:Codable {
        var soundBank:String?
        var profiles:[String:WheelMix]
    }

    // The old app may rewrite the entire library. Join only by stable preset and
    // pack IDs, never by title or array index. No paths, credentials or history.
    func persist(_ store:UserDefaults) {
        var extras=[String:Extras]()
        for item in items {
            let profiles=item.profiles.mapValues(\.mix).filter { $0.value != WheelMix() }
            if item.soundBank != nil || !profiles.isEmpty {
                extras[item.id.uuidString]=Extras(soundBank:item.soundBank,profiles:profiles)
            }
        }
        guard let data=try? JSONEncoder().encode(self),let mix=try? JSONEncoder().encode(extras) else { return }
        store.set(data,forKey:Self.key)
        store.set(true,forKey:Self.windowDefaultsKey)
        if !extras.isEmpty || store.data(forKey:Self.mixKey) != nil { store.set(mix,forKey:Self.mixKey) }
    }
    var current:WorkPreset {
        get { items.first { $0.id==active } ?? items[0] }
        set { if let i=items.firstIndex(where:{$0.id==active}),newValue.id==active { items[i]=newValue } }
    }
    func valid(_ p:WorkPreset)->Bool {
        let name=p.name.trimmingCharacters(in:.whitespacesAndNewlines)
        return p.validContent &&
            !items.contains { $0.id != p.id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
    }
    mutating func save(_ preset:WorkPreset,activate:Bool=true) {
        guard valid(preset) else { return }
        var value=preset
        value.policy.name=value.name.trimmingCharacters(in:.whitespacesAndNewlines)
        if let i=items.firstIndex(where:{$0.id==value.id}) { items[i]=value }
        else { items.append(value) }
        if activate { active=value.id }
    }
    mutating func select(_ id:UUID) {
        if items.contains(where:{$0.id==id}) { active=id }
    }
    mutating func remove(_ id:UUID) {
        guard items.count>1 else { return }
        items.removeAll { $0.id==id }
        if active==id { active=items[0].id }
    }
    mutating func resolve(_ templates:[IntentTemplate]) {
        for i in items.indices {
            items[i].profiles=items[i].profiles.mapValues { $0.resolving(templates) }
        }
    }
    static func load(_ store:UserDefaults,styles:[SignalStyle])->Self {
        if let data=store.data(forKey:key),
           var saved=try? JSONDecoder().decode(Self.self,from:data),
           saved.items.contains(where:{$0.id==saved.active}),
           Set(saved.items.map(\.id)).count==saved.items.count {
            if !store.bool(forKey:windowDefaultsKey) {
                // Limit the upgrade to the old bundled output defaults. Imported
                // policies and historical snapshots are decoded independently.
                for i in saved.items.indices {
                    let policy=saved.items[i].policy
                    if policy == HandoffPolicy(name:"日常使用") ||
                       policy == HandoffPolicy(name:"日常使用",pictures:.regions) ||
                       policy == HandoffPolicy(name:"UI 设计",pictures:.regions) {
                        saved.items[i].policy.pictures = .window
                    }
                }
            }
            if let bytes=store.data(forKey:mixKey),
               let mixes=try? JSONDecoder().decode([String:Extras].self,from:bytes) {
                for i in saved.items.indices {
                    guard let extra=mixes[saved.items[i].id.uuidString] else { continue }
                    saved.items[i].soundBank=extra.soundBank
                    for (key,mix) in extra.profiles { saved.items[i].profiles[key]?.mix=mix }
                }
            }
            return saved
        }
        var daily=WorkPreset(policy:HandoffPolicy(name:"日常使用",mode:ContextMode(rawValue:store.string(forKey:"context.mode") ?? "") ?? .balanced,pictures:.window))
        daily.styleID=store.string(forKey:"wheelStyle") ?? "native"
        for style in styles { daily.profiles[style.rawValue]=WheelProfile.load(style,from:store) }
        func make(_ policy:HandoffPolicy,_ intents:[SignalIntent])->WorkPreset {
            var wheel=WheelProfile(.native)
            for (key,intent) in zip(SignalStyle.native.slots,intents) { wheel.set(intent,for:key) }
            return WorkPreset(policy:policy,profiles:["native":wheel])
        }
        let ui=make(HandoffPolicy(name:"UI 设计",pictures:.window),[
            SignalIntent("修改","按批注修改此处。",role:.target),
            SignalIntent("参考","只参考批注指定的部分。",role:.reference,link:true),
            SignalIntent("保留","保留此处的位置和行为。",role:.keep,link:true),
            SignalIntent("避免","避免沿用此处的做法。",role:.avoid,link:true)
        ])
        let paper=make(HandoffPolicy(name:"论文阅读",mode:.compact,pictures:.window),[
            SignalIntent("解释","解释概念、物理机制及其在研究中的作用。",role:.question),
            SignalIntent("质疑","核查结论的依据、假设和局限。",role:.check),
            SignalIntent("查证","追溯原文和证据，无法确认时注明。",role:.check),
            SignalIntent("文献标记","列为后续阅读重点。",role:.bookmark)
        ])
        let code=make(HandoffPolicy(name:"软件开发",mode:.compact),[
            SignalIntent("修复","定位触发条件和根因，提出最小修复方案。",role:.target),
            SignalIntent("排查","分析原因并给出验证步骤。",role:.check),
            SignalIntent("保持不变","保留现有行为。",role:.keep,link:true),
            SignalIntent("重构","在保持行为的前提下简化实现。",role:.target)
        ])
        return Self(items:[daily,ui,paper,code],active:daily.id)
    }
}
