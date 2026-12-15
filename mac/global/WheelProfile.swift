import Foundation

struct SignalIntent: Codable, Equatable {
    static let nameLimit=24
    static let instructionLimit=500
    var name: String
    var instruction: String

    var role:IntentRole?
    var link:Bool?
    var surrounding:Bool?
    var image:ImagePreference?
    var templateID:UUID?

    init(_ name:String,_ instruction:String,role:IntentRole?=nil,link:Bool?=nil) {
        self.name=name; self.instruction=instruction
        self.role=role; self.link=link
    }
    var valid:Bool {
        !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && name.count<=Self.nameLimit && instruction.count<=Self.instructionLimit
    }

    static let presets=[
        "record":"记录这个位置。",
        "misleading":"识别这里可能误导判断的内容。",
        "pause":"暂缓处理，回到上一步。",
        "approve":"认可这个处理方式。",
        "milestone":"记录这个阶段的成果。",
        "verified":"这里已经核查完毕。",
        "reverse":"从相反的角度重新审视这个问题。",
        "risk":"指出这里可能的风险及影响。",
        "next":"给出下一步的具体建议。",
        "in-progress":"标记我正在处理的内容。",
        "priority":"优先分析这个问题，给出解决方案。",
        "clarify":"帮我梳理这里遇到的困难。",
        "missing":"列出还需补充的信息和证据。",
        "explain":"解释这个结果，检查是否有遗漏。",
        "source":"核对这里的来源和潜在误导。"
    ]

    static func standard(_ signal: String) -> Self {
        switch signal {
        case "?": return Self("提问", "解释选中内容的含义。",role:.question)
        case "!": return Self("注意", "检查这里是否存在问题，并说明依据。",role:.check)
        case "✓": return Self("确认", "保留这个方案，后续沿用。",role:.keep)
        case "⚑": return Self("标记", "把这里列为后续需要回看的重点。",role:.bookmark)
        case "★": return Self("收藏", "把这部分加入收藏。")
        case "↻": return Self("重做", "换一种思路重新处理。")
        case "＋": return Self("补充", "补上缺少的细节。")
        case "✕": return Self("删除", "检查这部分能否删去。")
        default: return Self(signal, "")
        }
    }
}

struct SignalAsset:Codable,Hashable {
    let packID:String
    let signal:String
}

enum WheelSound:Codable,Equatable {
    case muted, original, asset(SignalAsset)
}

enum WheelEffect:String,CaseIterable,Codable {
    case ripple="涟漪", rise="浮升", pulse="脉冲", off="关闭"
}

// Stored separately from work.presets.v1. A logical signal can change its appearance
// without losing its instruction, and multiple signals may have the same artwork.
struct WheelMix:Codable,Equatable {
    var icons=[String:SignalAsset]()
    var sounds=[String:WheelSound]()
    var effects=[String:WheelEffect]()
    var layout:[String]?
    var diagonals:[String]?
    var extraIntents=[String:SignalIntent]()
}

struct WheelProfile: Codable, Equatable {
    private(set) var baseOrder:[String]
    var mix=WheelMix()
    private(set) var order:[String] {
        get { mix.layout ?? baseOrder }
        set {
            if newValue.count==baseOrder.count && !newValue.contains(where:{ $0.hasPrefix("~") }) {
                baseOrder=newValue
                mix.layout=nil
            } else { mix.layout=newValue }
        }
    }
    private(set) var overrides: [String:SignalIntent] = [:]

    private enum CodingKeys:String,CodingKey { case baseOrder="order",overrides }
    private var style=SignalStyle.native
    init(_ style: SignalStyle) { self.style=style; baseOrder = style.slots }

    var geometry:SignalStyle {
        if order.count==style.slots.count { return style }
        return SignalStyle(rawValue:style.rawValue,name:style.name,slots:order,catalog:catalog,labels:style.labels,presets:style.presets)
    }
    var directions:[String] { geometry.directions }
    private static func keys(for style:SignalStyle)->[String] {
        style.catalog + (0..<max(0,8-style.catalog.count)).map { "~"+String($0) }
    }
    var catalog:[String] { order.count==8 ? Self.keys(for:style) : style.catalog+active.filter{$0.hasPrefix("~")} }
    func standard(_ id:String)->SignalIntent {
        id.hasPrefix("~") ? SignalIntent.standard(defaultAsset(id).signal) : style.standard(id)
    }
    func defaultAsset(_ id:String)->SignalAsset {
        if id.hasPrefix("~") {
            let i=Int(id.dropFirst()) ?? 0
            return SignalAsset(packID:"native",signal:SignalStyle.native.catalog[4+max(0,min(i,3))])
        }
        return SignalAsset(packID:style.rawValue,signal:id)
    }
    func icon(_ signal:String,packs:[String:SignalPack])->(signal:String,pack:SignalPack?) {
        guard !signal.isEmpty else { return ("",nil) }
        if let asset=mix.icons[signal] {
            if asset.packID=="native",SignalStyle.native.catalog.contains(asset.signal) { return (asset.signal,nil) }
            if let pack=packs[asset.packID],pack.icons[asset.signal] != nil { return (asset.signal,pack) }
        }
        let asset=defaultAsset(signal)
        if asset.packID=="native",SignalStyle.native.catalog.contains(asset.signal) { return (asset.signal,nil) }
        if let pack=packs[asset.packID],pack.style.catalog.contains(asset.signal) { return (asset.signal,pack) }
        return ("?",nil)
    }
    func effect(_ signal:String,packs:[String:SignalPack])->PingEffect? {
        switch mix.effects[signal] {
        case .off: return nil
        case .rise: return .rise
        case .pulse: return .pulse
        case .ripple: return .ripple
        case nil:
            let icon=icon(signal,packs:packs)
            return icon.pack?.effect(for:icon.signal) ?? .ripple
        }
    }
    mutating func resize(_ count:Int) {
        guard count != order.count, [4,8].contains(count) else { return }
        let current=order
        if count==4 {
            mix.diagonals=stride(from:1,to:8,by:2).map { current[$0] }
            order=stride(from:0,to:8,by:2).map { current[$0] }
        } else {
            let saved=mix.diagonals ?? (baseOrder.count==8 ? [1,3,5,7].map { baseOrder[$0] } : nil)
            let spare=Self.keys(for:style).filter { !current.contains($0) }
            let additions=saved ?? Array(spare.prefix(4))
            order=current.indices.flatMap { i in [current[i],current.contains(additions[i]) ? "" : additions[i]] }
            mix.diagonals=nil
        }
    }

    // Empty strings preserve physical positions in the existing string array.
    var active: [String] { order.filter { !$0.isEmpty } }
    var firstSignal: String? {
        let question = style.question
        return order.contains(question) ? question : active.first
    }
    mutating func place(_ signal: String, at position: Int, style: SignalStyle) {
        guard self.style==style,catalog.contains(signal),order.indices.contains(position) else { return }
        if order.contains(signal) { move(signal,to:position) }
        else { order[position]=signal }
    }
    mutating func remove(_ signal: String) {
        guard let i=order.firstIndex(of:signal) else { return }
        order[i]=""
    }

    func intent(_ signal: String) -> SignalIntent {
        mix.extraIntents[signal] ?? overrides[signal] ?? standard(signal)
    }

    mutating func set(_ value: SignalIntent, for signal: String) {
        guard !signal.isEmpty else { return }
        let override=value == standard(signal) ? nil : value
        if signal.hasPrefix("~") { mix.extraIntents[signal]=override }
        else { overrides[signal]=override }
    }

    mutating func move(_ signal: String, to position: Int) {
        guard let index = order.firstIndex(of:signal), order.indices.contains(position) else { return }
        order.swapAt(index,position)
    }

    var exchangeIntents:[String:SignalIntent] {
        overrides.merging(mix.extraIntents,uniquingKeysWith:{ _,extra in extra })
    }

    // Keep the meaning of a pack's default signals when the receiver has no
    // manifest or a later revision. Template identities are local to this Mac.
    func independentCopy(style:SignalStyle?)->Self {
        var copy=resolving([])
        if let style,style != .native {
            let used=Set(baseOrder+order+(mix.diagonals ?? []))
            for id in used where style.catalog.contains(id) && copy.overrides[id]==nil {
                copy.overrides[id]=style.standard(id)
            }
        }
        return copy
    }
    func resolving(_ templates:[IntentTemplate])->Self {
        var copy=self
        for (key,value) in exchangeIntents {
            if let id=value.templateID {
                var intent=value
                intent.templateID=nil
                let updated=templates.first(where:{$0.id==id})?.bound ?? intent
                if key.hasPrefix("~") { copy.mix.extraIntents[key]=updated }
                else { copy.overrides[key]=updated }
            }
        }
        return copy
    }

    func restored(for style:SignalStyle)->Self? {
        var result=self
        result.style=style
        if !result.isValid(for:style) { result.mix=WheelMix() }
        return result.isValid(for:style) ? result : nil
    }
    func isValid(for style: SignalStyle) -> Bool {
        let allowed=Self.keys(for:style)
        let base=baseOrder.filter{!$0.isEmpty}
        return baseOrder.count==style.slots.count && Set(base).count==base.count && Set(base).isSubset(of:style.catalog) &&
        [4,8].contains(order.count) && Set(active).count == active.count && Set(active).isSubset(of:allowed) &&
        (mix.diagonals == nil || mix.diagonals?.count==4) &&
        mix.extraIntents.allSatisfy { $0.key.hasPrefix("~") && allowed.contains($0.key) && $0.value.valid } &&
        overrides.allSatisfy { key, value in
            style.catalog.contains(key) && value.valid
        }
    }

    static func load(_ style: SignalStyle, from defaults: UserDefaults) -> Self {
        guard let bytes = defaults.data(forKey:"wheel.profile."+style.rawValue),
              var profile = try? JSONDecoder().decode(Self.self, from:bytes) else { return Self(style) }
        profile.style=style
        // Older eight-way layouts stored display names. Translate only unambiguous labels.
        func key(_ value:String)->String {
            if value.isEmpty || style.catalog.contains(value) { return value }
            let matches=style.labels.filter { $0.value==value }
            return matches.count==1 ? matches.first!.key : value
        }
        profile.order=profile.order.map(key)
        profile.overrides=Dictionary(profile.overrides.map { (key($0.key),$0.value) },uniquingKeysWith:{first,_ in first})
        return profile.isValid(for:style) ? profile : Self(style)
    }
    func save(_ style: SignalStyle, to defaults: UserDefaults) {
        guard isValid(for:style), let bytes = try? JSONEncoder().encode(self) else { return }
        defaults.set(bytes,forKey:"wheel.profile."+style.rawValue)
    }
}
