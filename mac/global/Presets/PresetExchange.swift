import Foundation

// A single portable preset. Only user-authored policy, layouts and material IDs
// cross the boundary. The app's defaults, library and file locations never do.
private struct PresetDocument:Codable {
    struct Layout:Codable {
        let wheel:WheelProfile
        let mix:WheelMix
    }
    static let limit=1_048_576
    let format:String
    let version:Int
    let policy:HandoffPolicy
    let styleID:String
    let soundBank:String?
    let profiles:[String:Layout]

    init(_ preset:WorkPreset,packs:[String:SignalPack])throws {
        format="huh.preset"
        version=1
        var normalized=preset.policy
        normalized.shareSource=false
        normalized.name=normalized.name.trimmingCharacters(in:.whitespacesAndNewlines)
        policy=normalized
        styleID=preset.styleID
        soundBank=preset.soundBank
        var layouts=preset.profiles
        if layouts[preset.styleID]==nil {
            guard let style=preset.styleID=="native" ? SignalStyle.native : packs[preset.styleID]?.style else {
                throw BridgeError(L("请先连接当前布局的素材包，再导出默认布局。","Connect the current pack before exporting its default layout."))
            }
            layouts[preset.styleID]=WheelProfile(style)
        }
        var result=[String:Layout]()
        for (key,profile) in layouts {
            let copy=profile.independentCopy(style:packs[key]?.style)
            result[key]=Layout(wheel:copy,mix:copy.mix)
        }
        profiles=result
    }

    static func read(_ url:URL)throws->Self {
        guard url.isFileURL else { throw BridgeError(L("请选择本机的 JSON 预设文件。","Select a local JSON preset file.")) }
        let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile==true,info.isSymbolicLink==false else { throw BridgeError(L("请选择普通的预设文件。","Select a regular preset file.")) }
        let oversized=BridgeError(L("预设文件不能超过 1 MiB。","Preset files cannot exceed 1 MiB."))
        guard (info.fileSize ?? 0)<=limit else { throw oversized }
        let file=try FileHandle(forReadingFrom:url)
        defer { try? file.close() }
        let bytes=try file.read(upToCount:limit+1) ?? Data()
        guard bytes.count<=limit else { throw oversized }
        struct Header:Decodable { let format:String; let version:Int }
        let decoder=JSONDecoder()
        guard let header=try? decoder.decode(Header.self,from:bytes),header.format=="huh.preset" else {
            throw BridgeError(L("无法识别预设。请选择 Huh? 导出的 JSON 文件，素材包请在素材库添加。","Unrecognized preset. Select JSON exported by Huh?. Add packs in Assets."))
        }
        guard header.version==1 else { throw BridgeError(L("不支持预设版本 \(header.version)，当前支持版本 1。","Unsupported preset version \(header.version). Only version 1 is supported.")) }
        guard let document=try? decoder.decode(Self.self,from:bytes) else {
            throw BridgeError(L("预设内容不完整，请检查方向、意图、音效和输出偏好。","Incomplete preset. Check directions, intents, sounds and output settings."))
        }
        return document
    }

    func decoded(packs:[String:SignalPack])throws->WorkPreset {
        var preset=WorkPreset(policy:policy,styleID:styleID,soundBank:soundBank)
        // An imported preset cannot opt the recipient into sharing source data.
        preset.policy.shareSource=false
        guard preset.validContent,policy.name.count<=24,policy.name.rangeOfCharacter(from:.controlCharacters)==nil else {
            throw BridgeError(L("预设名称或预设要求无效。","Invalid preset name or instructions."))
        }
        guard profiles[styleID] != nil,SignalPack.validID(styleID),
              soundBank.map({ $0==WorkPreset.mute || SignalPack.validID($0) }) ?? true else {
            throw BridgeError(L("预设缺少当前布局，或引用了无效的素材包。","The current layout is missing or the preset references an invalid pack."))
        }
        for (key,layout) in profiles {
            var wheel=layout.wheel
            wheel.mix=layout.mix
            try wheel.validateExchange(key,packs:packs)
            // Imported IDs must never attach to an unrelated local template.
            preset.profiles[key]=wheel.resolving([])
        }
        return preset
    }
}

private extension WheelProfile {
    func validateExchange(_ id:String,packs:[String:SignalPack])throws {
        let style=id=="native" ? SignalStyle.native : packs[id]?.style
        let error=BridgeError(L("轮盘布局无效，请检查方向数量、重复信号和素材标识。","Invalid layout. Check the direction count, duplicate signals and asset IDs."))
        let extras=["~0","~1","~2","~3"]
        func original(_ key:String)->Bool {
            if let style { return style.catalog.contains(key) }
            return SignalPack.validID(key)
        }
        func allowed(_ key:String)->Bool {
            if original(key) { return true }
            return extras.prefix(max(0,8-(style?.catalog.count ?? baseOrder.count))).contains(key)
        }
        func validOrder(_ slots:[String],key:(String)->Bool)->Bool {
            let used=slots.filter { !$0.isEmpty }
            return [4,8].contains(slots.count) && Set(used).count==used.count && used.allSatisfy(key)
        }
        guard SignalPack.validID(id), validOrder(baseOrder,key:original), validOrder(order,key:allowed),
              style.map({isValid(for:$0)}) ?? true else { throw error }
        if let diagonal=mix.diagonals {
            guard diagonal.count==4,order.count==4,validOrder(diagonal,key:allowed) else { throw error }
        }
        guard overrides.keys.allSatisfy(original),
              mix.extraIntents.allSatisfy({ $0.key.hasPrefix("~") && allowed($0.key) }),
              exchangeIntents.allSatisfy({ allowed($0.key) && $0.value.valid && $0.value.name.rangeOfCharacter(from:.controlCharacters)==nil }),
              mix.effects.keys.allSatisfy(allowed),mix.icons.keys.allSatisfy(allowed),mix.sounds.keys.allSatisfy(allowed) else { throw error }
        func validate(_ asset:SignalAsset,sound:Bool)throws {
            if asset.packID=="native" {
                guard sound ? Preferences.tones[asset.signal] != nil : SignalStyle.native.catalog.contains(asset.signal) else { throw error }
            } else {
                guard SignalPack.validID(asset.packID),SignalPack.validID(asset.signal) else { throw error }
                if let pack=packs[asset.packID] {
                    guard sound ? pack.sound(for:asset.signal) != nil : pack.icons[asset.signal] != nil else {
                        throw BridgeError(L("本机的「","Local pack “")+pack.style.displayName+L("」缺少素材 ","” is missing asset ")+asset.signal+L("，请检查素材包版本。",". Check the pack version."))
                    }
                }
            }
        }
        for asset in mix.icons.values { try validate(asset,sound:false) }
        for sound in mix.sounds.values {
            if case .asset(let asset)=sound { try validate(asset,sound:true) }
        }
    }
}

struct PresetImport {
    let preset:WorkPreset
    let suggestedName:String
    let packIDs:[String]
    let missingPackIDs:[String]
    var directionCount:Int? { preset.profiles[preset.styleID]?.order.count }
}

extension WorkPreset {
    // The file includes dormant layouts, spare signals and diagonal slots too.
    var referencedPackIDs:[String] {
        var ids=Set(profiles.keys)
        ids.insert(styleID)
        if let bank=soundBank,bank != WorkPreset.mute { ids.insert(bank) }
        for profile in profiles.values {
            for icon in profile.mix.icons.values { ids.insert(icon.packID) }
            for sound in profile.mix.sounds.values {
                if case .asset(let asset)=sound { ids.insert(asset.packID) }
            }
        }
        ids.remove("native")
        return ids.sorted()
    }
}

extension Preferences {
    func exportPreset(_ preset:WorkPreset,to url:URL)throws {
        guard url.isFileURL else { throw BridgeError(L("请选择本机的存储位置。","Choose a local folder.")) }
        let document=try PresetDocument(preset,packs:packs)
        _=try document.decoded(packs:packs)
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
        let bytes=try encoder.encode(document)
        guard bytes.count<=PresetDocument.limit else { throw BridgeError(L("预设文件不能超过 1 MiB。","Preset files cannot exceed 1 MiB.")) }
        try bytes.write(to:url,options:.atomic)
    }

    func prepareImport(from url:URL)throws->PresetImport {
        let preset=try PresetDocument.read(url).decoded(packs:packs)
        let base=preset.name.trimmingCharacters(in:.whitespacesAndNewlines)
        var title=base,index=1
        while library.items.contains(where:{ $0.name.localizedCaseInsensitiveCompare(title) == .orderedSame }) {
            let suffix=index==1 ? L(" 副本"," Copy") : L(" 副本 \(index)"," Copy \(index)")
            title=String(base.prefix(24-suffix.count))+suffix
            index+=1
        }
        let ids=preset.referencedPackIDs
        return PresetImport(preset:preset,suggestedName:title,packIDs:ids,missingPackIDs:ids.filter { packs[$0]==nil })
    }

    func addImported(_ request:PresetImport,name:String)throws {
        // Commit the previewed value, never re-open a file that may have changed.
        var copy=request.preset
        copy.id=UUID()
        copy.policy.name=name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard library.valid(copy),copy.name.rangeOfCharacter(from:.controlCharacters)==nil else {
            throw BridgeError(L("请输入不重复的预设名称，最多 24 字。","Enter a unique preset name, up to 24 characters."))
        }
        for (key,wheel) in copy.profiles { try wheel.validateExchange(key,packs:packs) }
        library.save(copy,activate:false)
    }
}
