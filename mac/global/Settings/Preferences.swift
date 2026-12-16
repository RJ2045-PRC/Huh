import AppKit
import Combine
import CoreFoundation

final class Preferences: ObservableObject {
    static let wheelSizeSteps=WheelSizing.steps
    static let defaultWheelSizeStep=WheelSizing.defaultStep
    private static let wheelSizeKey="wheelSizeStep"
    @Published private var storedWheelSizeStep:Int
    var wheelSizeStep:Int {
        get { storedWheelSizeStep }
        set {
            let step=Self.validWheelSizeStep(newValue)
            if storedWheelSizeStep != step { storedWheelSizeStep=step }
            store.set(step,forKey:Self.wheelSizeKey)
        }
    }
    private static func validWheelSizeStep(_ step:Int?)->Int {
        guard let step,wheelSizeSteps.contains(step) else { return defaultWheelSizeStep }
        return step
    }
    private static func loadWheelSizeStep(_ store:UserDefaults)->Int {
        guard let value=store.object(forKey:wheelSizeKey) as? NSNumber,
              CFGetTypeID(value) != CFBooleanGetTypeID() else { return defaultWheelSizeStep }
        return validWheelSizeStep(value as? Int)
    }

    @Published var pane:Pane? { didSet { if pane != oldValue { packError="" } } }
    @Published var editingPreset:WorkPreset?
    @Published var effects:Bool { didSet { store.set(effects,forKey:"effects") } }
    @Published var pins:Bool { didSet { store.set(pins,forKey:"pins") } }
    var onLanguageChange:()->Void = {}
    @Published var interfaceLanguage=Language.interface {
        didSet {
            guard interfaceLanguage != oldValue else { return }
            Language.setInterface(interfaceLanguage)
            store.set(interfaceLanguage.rawValue,forKey:Language.interfaceKey)
            status=""; packError=""
            onLanguageChange()
        }
    }
    @Published var outputLanguage=Language.outputChoice {
        didSet {
            Language.setOutput(outputLanguage)
            store.set(outputLanguage.rawValue,forKey:Language.outputKey)
        }
    }
    var onDockChange:()->Void = {}
    @Published var appIcon:AppIcon {
        didSet {
            store.set(appIcon.rawValue,forKey:"appIcon")
            NSApp.applicationIconImage=appIcon.image
        }
    }
    @Published var quiet:Bool { didSet { store.set(quiet,forKey:"quiet"); onDockChange() } }
    @Published var volume:Double { didSet { store.set(volume,forKey:"volume") } }
    @Published var finishKeys:[Shortcut] { didSet { store.set(try? JSONEncoder().encode(finishKeys),forKey:Shortcut.finishKeyPreference) } }
    @Published var keyIndex=0
    let hotkey = HotKey()
    let store: UserDefaults
    @Published var wheelAppearance:WheelAppearance {
        didSet { store.set(wheelAppearance.rawValue,forKey:"wheelAppearance") }
    }
    func backgroundMenuItem()->NSMenuItem {
        let item=NSMenuItem(title:L("显示轮盘背景","Show wheel background"),action:#selector(toggleWheelBackground(_:)),keyEquivalent:"")
        item.target=self
        item.state=wheelAppearance == .radial ? .on : .off
        return item
    }
    @objc private func toggleWheelBackground(_ sender:NSMenuItem) {
        wheelAppearance = wheelAppearance == .floating ? .radial : .floating
        sender.state=wheelAppearance == .radial ? .on : .off
    }
    @Published var nativeGlyph:NativeGlyph { didSet { store.set(nativeGlyph.rawValue,forKey:NativeGlyph.key) } }
    @Published var wheelMotion:WheelMotion { didSet { store.set(wheelMotion.rawValue,forKey:"wheelMotion") } }
    @Published var wheel: Bool { didSet { store.set(wheel,forKey:"wheel") } }
    @Published var audio: Bool { didSet { store.set(audio,forKey:"audio"); if !audio { stopAudio() } } }
    @Published var library:PresetLibrary {
        didSet { library.persist(store) }
    }
    var wheelStyle:SignalStyle {
        get { style(for:library.current) }
        set { library.current.styleID=newValue.rawValue }
    }
    func style(for preset:WorkPreset)->SignalStyle {
        guard let style=packs[preset.styleID]?.style,
              preset.profiles[preset.styleID]?.isValid(for:style) != false else { return .native }
        return style
    }
    // Keep the user's choice while disconnected. Only an explicit selection changes it.
    @Published private var audioID:String
    var audioStyle:SignalStyle {
        get { audioPack?.style ?? .native }
        set {
            audioID=newValue.rawValue
            store.set(audioID,forKey:"audioStyle")
            stopAudio()
        }
    }
    var missingAudioID:String? { unavailablePacks[audioID] == nil ? nil : audioID }
    @Published private(set) var packs:[String:SignalPack]=[:]
    private var locations:[String:PackLocation]=[:]
    private let migration:URL
    var pack:SignalPack? { packs[wheelStyle.rawValue] }
    var audioPack:SignalPack? { packs[audioID] }
    var styles:[SignalStyle] { [.native]+packs.values.map(\.style).sorted { $0.rawValue<$1.rawValue } }
    @Published private(set) var templates=[IntentTemplate]()
    var profile:WheelProfile { library.current.profile(wheelStyle) }

    // The wheel and the intent manager edit the same signal, including spare tiles.
    @Published private var editedSignals=[String:String]()
    var editingSignal:String {
        get {
            if let id=editedSignals[wheelStyle.rawValue],profile.catalog.contains(id) { return id }
            return profile.firstSignal ?? wheelStyle.question
        }
        set {
            if profile.catalog.contains(newValue) { editedSignals[wheelStyle.rawValue]=newValue }
        }
    }

    func saveTemplates(_ next:[IntentTemplate]) {
        guard next.allSatisfy({ $0.value.valid }),let data=try? JSONEncoder().encode(next) else { return }
        store.set(data,forKey:"intent.templates")
        templates=next
        library.resolve(next)
    }
    func bind(_ template:IntentTemplate?,to signal:String) {
        var next=profile
        next.set(template?.bound ?? next.standard(signal),for:signal)
        updateProfile(next)
    }
    var wheelActive: Bool { wheel && profile.firstSignal != nil }
    func updateProfile(_ next:WheelProfile) {
        guard next.isValid(for:wheelStyle) else { return }
        library.current.profiles[wheelStyle.rawValue]=next
    }
    @Published private(set) var unavailablePacks=[String:String]()
    @Published var packError = ""
    @Published var shortcut: Shortcut
    @Published var recording=false
    @Published var status=""
    @Published var granted=false
    @Published var issue=""
    private var monitor: Any?
    private let signalAudio=SignalAudio()
    init(defaults:UserDefaults = .standard,resources:URL=Bundle.main.resourceURL ?? Bundle.main.bundleURL,
         legacyAssets:String?=ProcessInfo.processInfo.environment["HUH_LOL_ASSETS"]) {
        store = defaults
        audioID=defaults.string(forKey:"audioStyle") ?? SignalStyle.native.rawValue
        migration=resources.appendingPathComponent("HuhLeague.json")
        appIcon=AppIcon(rawValue:defaults.string(forKey:"appIcon") ?? "") ?? .initial
        library=PresetLibrary.load(defaults,styles:[.native])
        defaults.register(defaults:["effects":true,"wheel":true,"audio":true,"volume":0.4,"pins":true])
        effects=defaults.bool(forKey:"effects")
        quiet=defaults.bool(forKey:"quiet"); pins=defaults.bool(forKey:"pins")
        volume=defaults.double(forKey:"volume")
        finishKeys=Shortcut.finishKeys(in:defaults)
        wheelAppearance=WheelAppearance(rawValue:defaults.string(forKey:"wheelAppearance") ?? "") ?? .floating
        storedWheelSizeStep=Self.loadWheelSizeStep(defaults)
        nativeGlyph = .stored(defaults)
        wheelMotion=WheelMotion(rawValue:defaults.string(forKey:"wheelMotion") ?? "") ?? .standard
        wheel = defaults.bool(forKey:"wheel")
        audio = defaults.bool(forKey:"audio")
        shortcut = (try? JSONDecoder().decode(Shortcut.self,from:defaults.data(forKey:"shortcut") ?? Data())) ?? .initial
        granted = CGPreflightScreenCaptureAccess()
        change(shortcut)
        let saved=defaults.data(forKey:"packLocations")
        locations=(try? JSONDecoder().decode([String:PackLocation].self,from:saved ?? Data())) ?? [:]
        // Resolve only our bundled migration manifest relative to this build. User manifests stay external.
        if saved == nil,let path=legacyAssets ?? defaults.string(forKey:"leagueDirectory") {
            locations["league"]=PackLocation(manifest:migration,directory:URL(fileURLWithPath:path))
        } else if let old=locations["league"],old.manifest.path.hasSuffix(".app/Contents/Resources/HuhLeague.json") {
            locations["league"]=PackLocation(manifest:migration,directory:old.directory)
        }
        for (id,location) in locations {
            do {
                let next=try SignalPack(location)
                guard next.style.rawValue==id else { throw BridgeError(L("清单 ID 已变化，请重新添加。","Manifest ID changed. Add the pack again.")) }
                packs[id]=next
            } catch { unavailablePacks[id]=error.localizedDescription }
        }
        if packs["league"]?.location.manifest == migration,legacyAssets==nil {
            persistLocations()
        }
        let templateData=defaults.data(forKey:"intent.templates")
        templates=(try? JSONDecoder().decode([IntentTemplate].self,from:templateData ?? Data())) ?? IntentTemplate.examples
        if templateData == nil { defaults.set(try? JSONEncoder().encode(templates),forKey:"intent.templates") }
        var initial=library
        if defaults.data(forKey:PresetLibrary.key)==nil {
            for style in packs.values.map(\.style) {
                initial.current.profiles[style.rawValue]=WheelProfile.load(style,from:defaults)
            }
        }
        initial.resolve(templates)
        library=initial
        if defaults.data(forKey:PresetLibrary.key)==nil {
            defaults.set(try? JSONEncoder().encode(initial),forKey:PresetLibrary.key)
        }
    }
    func change(_ key: Shortcut) {
        stopRecording()
        guard !finishKeys.contains(where:{$0.matches(key)}) else { status=L("与定格操作重复","Already assigned to another freeze action"); return }
        if let message=hotkey.bind(key) {
            status=message
            return
        }
        shortcut=key
        store.set(try? JSONEncoder().encode(key),forKey:"shortcut")
        status=L("未发现注册冲突 · 无法检测所有应用内快捷键","No registration conflict found. Some in-app shortcuts cannot be detected.")
    }
    func setFinish(_ key:Shortcut, index:Int) {
        guard finishKeys.indices.contains(index), !key.reserved, !shortcut.matches(key),
              !finishKeys.indices.contains(where:{$0 != index && key.matches(finishKeys[$0])}) else {
            status=L("与系统、编辑或其他操作冲突","Conflicts with a system, editing or app shortcut"); return
        }
        stopRecording()
        finishKeys[index]=key
        status=L("已更新定格快捷键，仅在定格中生效","Updated. This shortcut only works when the screen is frozen.")
    }
    func resetKeys() {
        stopRecording()
        if let message=hotkey.bind(.initial) { status=message; return }
        finishKeys=Shortcut.finishDefaults
        change(.initial)
    }
    func record(_ index:Int=0) {
        if recording && keyIndex != index { stopRecording() }
        keyIndex=index
        status=""
        guard !recording else { stopRecording(); return }
        recording=true
        monitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] e in
            guard let self else { return e }
            if e.keyCode==53 { self.stopRecording() }
            else if let key=Shortcut.read(e,allowReturn:index>0) {
                if index==0 { self.change(key) } else { self.setFinish(key,index:index-1) }
            }
            else { self.status=L("请用 ⌃、⌘ 或 ⌥ 加字母、数字或空格。","Use ⌃, ⌘ or ⌥ with a letter, number or Space.") }
            return nil
        }
    }
    func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor=nil
        recording=false
    }
    private func persistLocations() {
        store.set(try? JSONEncoder().encode(locations),forKey:"packLocations")
    }
    func reload(_ pack:SignalPack)throws {
        try connect(pack.location,replacing:pack.style.rawValue)
    }
    func connect(_ location:PackLocation,forAudio:Bool=false,replacing:String?=nil,requiredBy target:WorkPreset?=nil)throws {
        try connect(SignalPack(location),forAudio:forAudio,replacing:replacing,requiredBy:target)
    }
    func connect(_ next:SignalPack,forAudio:Bool=false,replacing:String?=nil,requiredBy target:WorkPreset?=nil)throws {
        let location=next.location
        let id=next.style.rawValue
        if let replacing,id != replacing { throw BridgeError(L("选择的清单与原来的素材包 ID 不一致。","The manifest ID does not match the original pack.")) }
        let existing=packs[id]
        let repairing=replacing==id && existing.flatMap { target?.packIssue($0) } != nil
        if let existing,existing.location != location,!repairing {
            throw BridgeError(L("已有同 ID 素材包。请先移除旧连接，或为新包使用独立 ID。","This pack ID is already in use. Disconnect the old pack or use a unique ID."))
        }
        // Check before changing the live pack, audio selection or persisted location.
        let users=library.items.filter { $0.activePackIDs.contains(id) }
        let restoresNone=replacing==id && target==nil && existing==nil && users.allSatisfy { $0.packIssue(next) != nil }
        for preset in users {
            guard let issue=preset.packIssue(next) else { continue }
            let wouldBreak=existing.map { preset.packIssue($0)==nil } ?? false
            if target?.id==preset.id || wouldBreak || restoresNone {
                throw BridgeError(L("「","“")+next.style.displayName+L("」与预设「","” is incompatible with preset “")+preset.displayName+L("」不兼容，","”. ")+issue+L("。请检查素材包版本。",". Check the pack version."))
            }
        }
        stopAudio()
        locations[id]=location
        packs[id]=next
        if forAudio { audioStyle=next.style }
        unavailablePacks[id]=nil
        persistLocations()
        packError=""
    }
    func disconnect(_ id:String) {
        if library.current.styleID==id { wheelStyle = .native }
        if audioID==id { audioStyle = .native }
        unavailablePacks[id]=nil
        stopAudio()
        packs.removeValue(forKey:id)
        locations.removeValue(forKey:id)
        persistLocations()
        packError=""
    }
    func reconnectLeague(at directory:URL,requiredBy target:WorkPreset?=nil)throws {
        try connect(PackLocation(manifest:migration,directory:directory),replacing:"league",requiredBy:target)
    }
    func chooseAssets(reconnecting id:String?=nil,requiredBy target:WorkPreset?=nil,preview:((SignalPack)->Void)?=nil) {
        stopRecording()
        let panel=NSOpenPanel()
        panel.canChooseDirectories=true; panel.canChooseFiles=true
        if let id,let location=locations[id] {
            panel.directoryURL=location.manifest.deletingLastPathComponent()
        }
        panel.prompt=L("选择清单","Choose manifest"); panel.message=L("选择 pack.json 或包含它的文件夹。若素材单独存放，下一步再选素材目录。","Choose pack.json or its folder. If media is stored separately, choose its folder next.")
        if let id,id=="league",let location=locations[id],location.manifest==migration {
            panel.canChooseFiles=false
            panel.prompt=L("重新连接","Reconnect")
            panel.directoryURL=location.directory.deletingLastPathComponent()
            panel.message=L("选择八向素材目录，内含 textures 和 sounds。","Select the eight-way pack folder containing textures and sounds.")
            guard panel.runModal() == .OK,let folder=panel.url else { return }
            do { try reconnectLeague(at:folder,requiredBy:target) }
            catch { packError=error.localizedDescription }
            return
        }
        if id=="league",locations["league"]==nil {
            panel.prompt=L("重新连接","Reconnect")
            panel.message=L("选择含 textures 和 sounds 的八向素材目录，或选择对应的 pack.json。","Choose the eight-way pack folder containing textures and sounds, or its pack.json.")
        }
        guard panel.runModal() == .OK,let url=panel.url else { return }
        let file=url.hasDirectoryPath ? url.appendingPathComponent("pack.json") : url
        do {
            if id=="league",locations["league"]==nil,url.hasDirectoryPath,!FileManager.default.fileExists(atPath:file.path) {
                try reconnectLeague(at:url,requiredBy:target)
                return
            }
            let manifest=try SignalPack.read(file)
            var root=file.deletingLastPathComponent()
            if !["textures","sounds"].contains(where:{ FileManager.default.fileExists(atPath:root.appendingPathComponent($0).path) }) {
                let media=NSOpenPanel()
                media.canChooseDirectories=true; media.canChooseFiles=false
                media.prompt=L("连接素材","Connect assets"); media.message=L("选择「","Select the folder for “")+manifest.name+L("」对应的素材目录，内含 textures 或 sounds。","” containing textures or sounds.")
                guard media.runModal() == .OK,let folder=media.url else { return }
                root=folder
            }
            let location=PackLocation(manifest:file,directory:root)
            if let preview { preview(try SignalPack(location)) }
            else { try connect(location,replacing:id,requiredBy:target) }
        } catch { packError=error.localizedDescription }
    }
    private func stopAudio() {
        signalAudio.stop(packs:packs)
    }
    func missingPackIDs(for preset:WorkPreset)->[String] {
        preset.activePackIDs.filter { id in
            guard let pack=packs[id] else { return true }
            return preset.packIssue(pack) != nil
        }.sorted()
    }
    func soundChoice(_ signal:String,profile:WheelProfile,bank:String?)->SignalAsset? {
        guard audio,bank != WorkPreset.mute else { return nil }
        return SignalAudio.choice(signal,profile:profile,bank:bank ?? audioID,packs:packs)
    }
    func playSignal(_ signal:String) { preview(signal,profile:profile,bank:library.current.soundBank) }
    func preview(_ signal:String,profile:WheelProfile,bank:String?) {
        guard let asset=soundChoice(signal,profile:profile,bank:bank) else { signalAudio.stopSignal(); return }
        play(asset.signal,bank:packs[asset.packID])
    }
    static var tones:[String:String] { SignalAudio.tones }
    func play(_ signal:String,bank:SignalPack?) {
        guard audio else { return }
        signalAudio.play(signal,bank:bank,volume:volume)
    }
    func tick() {
        guard audio,library.current.soundBank != WorkPreset.mute else { return }
        signalAudio.tick(bank:packs[library.current.soundBank ?? audioID],volume:volume)
    }
    func saved() {
        guard audio,library.current.soundBank != WorkPreset.mute else { return }
        signalAudio.saved(bank:packs[library.current.soundBank ?? audioID],volume:volume)
    }
    func permissions() {
        // A previous build's request flag can outlive its signing identity.
        // Only ask on an explicit button press. macOS decides whether to prompt.
        if !CGPreflightScreenCaptureAccess() {
            _ = CGRequestScreenCaptureAccess()
        }
        granted=CGPreflightScreenCaptureAccess()
        if !granted, let url=URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
