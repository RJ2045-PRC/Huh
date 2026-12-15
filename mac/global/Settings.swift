import AppKit
import CoreFoundation
import SwiftUI
import ServiceManagement

enum Pane:String,CaseIterable {
    case presets="我的轮盘", intents="意图库", packs="素材库"
    case general="通用", keys="快捷键", sound="外观与反馈", copying="复制与插件", privacy="隐私与存储", about="关于"
    static let settings:[Pane]=[.general,.keys,.copying,.privacy,.about]
    var title:String {
        switch self {
        case .presets: return L("我的轮盘","My wheels")
        case .intents: return L("意图库","Intents")
        case .packs: return L("素材库","Assets")
        case .general: return L("通用","General")
        case .keys: return L("快捷键","Shortcuts")
        case .sound: return L("外观与反馈","Appearance")
        case .copying: return L("复制与插件","Copy & Plugin")
        case .privacy: return L("隐私与存储","Privacy")
        case .about: return L("关于","About")
        }
    }
    var isSetting:Bool { Self.settings.contains(self) }
}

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
    private var sound: NSSound?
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
        sound?.stop()
        for bank in packs.values { bank.tick?.stop() }
    }
    func missingPackIDs(for preset:WorkPreset)->[String] {
        preset.activePackIDs.filter { id in
            guard let pack=packs[id] else { return true }
            return preset.packIssue(pack) != nil
        }.sorted()
    }
    func soundChoice(_ signal:String,profile:WheelProfile,bank:String?)->SignalAsset? {
        guard audio,bank != WorkPreset.mute else { return nil }
        switch profile.mix.sounds[signal] {
        case .muted: return nil
        case .asset(let asset): return asset
        case .original:
            let icon=profile.icon(signal,packs:packs)
            return SignalAsset(packID:icon.pack?.style.rawValue ?? "native",signal:icon.signal)
        case nil:
            return SignalAsset(packID:bank ?? audioID,signal:profile.defaultAsset(signal).signal)
        }
    }
    func playSignal(_ signal:String) { preview(signal,profile:profile,bank:library.current.soundBank) }
    func preview(_ signal:String,profile:WheelProfile,bank:String?) {
        guard let asset=soundChoice(signal,profile:profile,bank:bank) else { sound?.stop(); return }
        play(asset.signal,bank:packs[asset.packID])
    }
    static var tones:[String:String] { ["Pop":L("轻响","Pop"),"Glass":L("清脆","Glass"),"Tink":L("轻敲","Tink")] }
    func play(_ signal:String,bank:SignalPack?) {
        guard audio else { return }
        let cue=bank?.sound(for:signal)
        sound?.stop()
        let tone=bank==nil && Self.tones[signal] != nil ? signal : "Pop"
        sound = cue ?? NSSound(named:NSSound.Name(tone))
        sound?.volume=Float(volume)
        sound?.play()
    }
    func tick() {
        guard audio,library.current.soundBank != WorkPreset.mute else { return }
        let cue = packs[library.current.soundBank ?? audioID]?.tick ?? NSSound(named:"Tink")
        cue?.stop(); cue?.volume=Float(volume*0.45); cue?.play()
    }
    func saved() {
        guard audio,library.current.soundBank != WorkPreset.mute else { return }
        if packs[library.current.soundBank ?? audioID] != nil { tick(); return }
        sound=NSSound(named:"Glass")
        sound?.volume=Float(volume); sound?.play()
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

private struct WheelSizeControl:NSViewRepresentable {
    @Binding var step:Int

    func makeNSView(context:Context)->WheelSizeSlider { WheelSizeSlider() }
    func updateNSView(_ view:WheelSizeSlider,context:Context) {
        view.step=step
        view.onChange={ step=$0 }
    }
}

final class WheelSizeSlider:NSView {
    private let slider=StepSlider(value:Double(Preferences.defaultWheelSizeStep),
        minValue:Double(Preferences.wheelSizeSteps.lowerBound),maxValue:Double(Preferences.wheelSizeSteps.upperBound),
        target:nil,action:nil)
    private let labels:[NSButton]
    var onChange:(Int)->Void={ _ in }
    var step:Int {
        get { slider.integerValue }
        set { if slider.integerValue != newValue { slider.integerValue=newValue } }
    }

    init() {
        labels=[(Preferences.wheelSizeSteps.lowerBound,L("较小","Small")),
                (Preferences.defaultWheelSizeStep,L("适中（默认）","Medium (default)")),
                (Preferences.wheelSizeSteps.upperBound,L("较大","Large"))].map { step,title in
            let button=NSButton(title:title,target:nil,action:nil)
            button.tag=step
            button.isBordered=false
            button.font = .systemFont(ofSize:NSFont.smallSystemFontSize)
            return button
        }
        super.init(frame:.zero)
        slider.numberOfTickMarks=Preferences.wheelSizeSteps.count
        slider.allowsTickMarkValuesOnly=true
        slider.setAccessibilityLabel(L("轮盘大小","Wheel size"))
        slider.setAccessibilityIdentifier("wheel-size-slider")
        slider.target=self
        slider.action=#selector(sliderChanged(_:))
        addSubview(slider)
        for label in labels {
            label.target=self
            label.action=#selector(labelClicked(_:))
            addSubview(label)
        }
    }

    required init?(coder:NSCoder) { nil }

    override func layout() {
        super.layout()
        let inset=max(labels[0].fittingSize.width,labels[2].fittingSize.width)/2+2
        slider.frame=NSRect(x:inset,y:24,width:max(1,bounds.width-2*inset),height:24)
        for label in labels {
            let tick=slider.rectOfTickMark(at:label.tag-Preferences.wheelSizeSteps.lowerBound)
            let width=label.fittingSize.width
            label.frame=NSRect(x:slider.frame.minX+tick.midX-width/2,y:0,width:width,height:24)
        }
    }

    @objc private func sliderChanged(_ sender:NSSlider) { onChange(sender.integerValue) }
    @objc private func labelClicked(_ sender:NSButton) {
        step=sender.tag
        onChange(step)
    }

    private final class StepSlider:NSSlider {
        override func keyDown(with event:NSEvent) {
            let direction:Double
            switch event.charactersIgnoringModifiers?.unicodeScalars.first?.value {
            case UInt32(NSLeftArrowFunctionKey),UInt32(NSDownArrowFunctionKey): direction = -1
            case UInt32(NSRightArrowFunctionKey),UInt32(NSUpArrowFunctionKey): direction = 1
            default: return super.keyDown(with:event)
            }
            doubleValue=min(maxValue,max(minValue,doubleValue+direction))
            sendAction(action,to:target)
        }
    }
}


struct SettingsView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var bridge: Bridge
    let practice: ()->Void
    let records: ()->Void
    @ViewState private var login=false
    let page:Pane
    @ViewState private var removing:SignalStyle?
    @ViewState private var addedPack:String?
    @ViewState private var importing=false
    @ViewState private var pluginStatus=""
    private func block<Rows:View>(_ title:String,@ViewBuilder rows:()->Rows)->some View {
        VStack(alignment:.leading,spacing:9) {
            Text(title).font(.headline).padding(.leading,4)
            VStack(spacing:0) { rows() }.padding(.horizontal,15)
                .background(Color.secondary.opacity(0.055),in:RoundedRectangle(cornerRadius:12))
                .overlay(RoundedRectangle(cornerRadius:12).stroke(.secondary.opacity(0.14)))
        }
    }
    private func row<Control:View>(_ title:String,_ detail:String="",@ViewBuilder control:()->Control)->some View {
        HStack(spacing:12) {
            VStack(alignment:.leading,spacing:4) {
                Text(title)
                if !detail.isEmpty { Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true) }
            }
            Spacer()
            control().labelsHidden()
        }.padding(.vertical,12).frame(minHeight:52)
    }
    private func stylePicker(_ title:String,_ selection:Binding<SignalStyle>)->some View {
        Picker(title,selection:selection) {
            ForEach(prefs.styles,id:\.rawValue) { style in Text(style.displayName).tag(style) }
        }.labelsHidden().frame(width:185)
    }
    private var iconPicker:some View {
        block(L("程序坞图标","Dock icon")) {
            HStack(spacing:5) {
                ForEach(AppIcon.allCases,id:\.self) { icon in
                    let selected=prefs.appIcon==icon
                    Button { prefs.appIcon=icon } label:{
                        VStack(spacing:5) {
                            Image(nsImage:icon.image).resizable().frame(width:56,height:56)
                            Text(icon.title).font(.callout).lineLimit(1)
                            Text(icon == .classic ? L("原版","Original") : icon.rawValue).font(.caption).foregroundStyle(.secondary)
                        }.padding(.vertical,9).frame(maxWidth:.infinity)
                            .background(Color.accentColor.opacity(selected ? 0.09 : 0),in:RoundedRectangle(cornerRadius:10))
                            .overlay(RoundedRectangle(cornerRadius:10).stroke(Color.accentColor.opacity(selected ? 1 : 0),lineWidth:1.5))
                            .overlay(alignment:.topTrailing) {
                                if selected {
                                    Image(systemName:"checkmark.circle.fill").font(.system(size:14,weight:.semibold))
                                        .symbolRenderingMode(.palette).foregroundStyle(.white,Color.accentColor)
                                        .padding(5).accessibilityHidden(true)
                                }
                            }
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.padding(.vertical,12)
            Text(prefs.quiet ? L("已开启「仅保留菜单栏」，关闭后程序坞会显示所选图标。","Turn off Menu bar only to see the selected icon in the Dock.") : L("同步更改应用内图标。Finder 中的应用文件始终显示 F4 蓝莓。","Also changes the in-app icon. Finder always shows F4 Blueberry."))
                .font(.callout).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading).padding(.bottom,12)
        }
    }
    private var general:some View {
        Group {
            iconPicker
            block(L("语言","Language")) {
                row(L("界面语言","Interface language")) {
                    Picker(L("界面语言","Interface language"),selection:$prefs.interfaceLanguage) {
                        ForEach(Language.Interface.allCases,id:\.self) { Text($0.title).tag($0) }
                    }.frame(width:170)
                }
                Divider()
                row(L("AI 输出语言","AI output language"),
                    L("控制复制给 AI 的说明语言。保留原文、批注和自定义内容。","Choose the language of instructions copied for AI. Source text, notes and custom content stay unchanged.")) {
                    Picker(L("AI 输出语言","AI output language"),selection:$prefs.outputLanguage) {
                        ForEach(Language.Output.allCases,id:\.self) { Text($0.title).tag($0) }
                    }.frame(width:170)
                }
            }
            block(L("启动与窗口","Startup & windows")) {
                row(L("登录时启动 Huh?","Open Huh? at login")) {
                    Toggle(L("登录启动","Open at login"),isOn:Binding(get:{ login },set:{ value in
                        do {
                            if value { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            login=SMAppService.mainApp.status == .enabled
                            if value && !login { SMAppService.openSystemSettingsLoginItems() }
                        } catch { prefs.issue=error.localizedDescription }
                    })).onAppear { login=SMAppService.mainApp.status == .enabled }
                }
                Divider()
                row(L("仅保留菜单栏","Menu bar only"),L("隐藏程序坞图标，启动时不打开标注库。","Hide the Dock icon and keep the library closed at launch.")) { Toggle(L("仅菜单栏","Menu bar only"),isOn:$prefs.quiet) }
            }
            block(L("定格与标注","Freeze & mark")) {
                row(L("使用轮盘","Use wheel"),L("关闭后仍可选区和写文字。","You can still select areas and add notes when the wheel is off.")) { Toggle(L("使用轮盘","Use wheel"),isOn:$prefs.wheel) }
                Divider()
                row(L("短暂显示落点","Show pins briefly"),L("退出后显示标注图标 3 秒，滚动时收起。","Show marks for 3 seconds after saving. Scroll to hide them.")) { Toggle(L("显示落点","Show pins"),isOn:$prefs.pins) }
            }
        }
    }
    private func record(_ i:Int)->some View {
        Button(prefs.recording && prefs.keyIndex==i ? L("请按组合键…","Press keys…") : i==0 ? prefs.shortcut.name : prefs.finishKeys[i-1].name) {
            prefs.record(i)
        }.frame(minWidth:90).accessibilityLabel(i==0 ? L("录制定格快捷键","Record freeze shortcut") : L("录制","Record ")+Finish.allCases[i-1].title)
    }
    private var keys:some View {
        Group {
            block(L("全局","Global")) { row(L("定格屏幕","Freeze screen"),L("在其他应用中也可以使用。","Works across apps.")) { record(0) } }
            block(L("定格时","While frozen")) {
                ForEach([Finish.copy,.save],id:\.self) { action in
                    if action != .copy { Divider() }
                    row(action.title,action == .copy ? L("完成后复制到剪贴板。编辑框中的回车只确认这一条。","Finish and copy to the clipboard. Return in an editor confirms just that note.") : L("把整组保存在标注库。","Save the entire record to the library.")) {
                        record(action.rawValue+1)
                    }
                }
            }
            HStack {
                Text(prefs.recording ? L("按下新组合，Esc 取消。","Press a new shortcut. Esc cancels. ")+prefs.status : prefs.status).foregroundStyle(.secondary)
                Spacer()
                Button(L("恢复默认","Reset"),action:prefs.resetKeys)
            }
        }
    }
    private var audio:some View {
        Group {
            block(L("轮盘外观","Wheel appearance")) {
                row(L("定格外观","Wheel style"),L("对所有预设生效。练习时可按 C 或 D 临时切换。","Applies to all presets. Press C or D in practice to try both.")) {
                    Picker(L("定格外观","Wheel style"),selection:$prefs.wheelAppearance) {
                        ForEach(WheelAppearance.allCases,id:\.self) { look in Text(look.title).tag(look) }
                    }.pickerStyle(.segmented).frame(width:202)
                }
                Divider()
                row(L("轮盘大小","Wheel size"),L("适用于所有预设，定格时会根据屏幕大小自动适配。","Scales to your screen for all presets.")) {
                    WheelSizeControl(step:$prefs.wheelSizeStep).frame(width:248,height:48)
                }
                Divider()
                row(L("落点动效","Ping effects"),L("打 Ping 后显示涟漪、浮升或脉冲。关闭后仍保留编号与选框。","Show a ripple, rise or pulse. Numbers and outlines stay visible when off.")) {
                    Toggle(L("落点动效","Ping effects"),isOn:$prefs.effects)
                }
                Divider()
                row(L("动效方案","Effects"),L("动效跟随轮盘标签。可在素材包中逐个试看。","Effects follow each signal. Preview them in Assets.")) {
                    Button(L("打开素材库","Open Assets")) { prefs.pane = .packs }
                }
            }
            block(L("轮盘与原生图标","Wheel & native icons")) {
                row(L("原生图标","Native icons"),L("原生方案中符号的画法。素材包使用自带图标，不受影响。","Choose how native symbols are drawn. Packs use their own icons.")) {
                    Picker(L("原生图标","Native icons"),selection:$prefs.nativeGlyph) {
                        ForEach(NativeGlyph.allCases,id:\.self) { glyph in Text(glyph.title).tag(glyph) }
                    }.labelsHidden().pickerStyle(.segmented).frame(width:230)
                }
                Divider()
                row(L("轮盘动效","Wheel motion"),L("灵动时悬浮按钮依次弹出，玻璃圆盘回弹展开，选中的图标重新画出。","Lively animates each floating button, adds a bounce to the glass wheel and redraws the selected icon.")) {
                    Picker(L("轮盘动效","Wheel motion"),selection:$prefs.wheelMotion) {
                        ForEach(WheelMotion.allCases,id:\.self) { motion in Text(motion.title).tag(motion) }
                    }.labelsHidden().pickerStyle(.segmented).frame(width:150)
                }
            }
            block(L("提示音","Sounds")) {
                row(L("开启声音","Enable sound")) { Toggle(L("声音","Sound"),isOn:$prefs.audio) }
                Divider()
                row(L("默认音效","Default sound"),L("仅用于跟随全局声音的预设和标签。","For presets and signals that follow the global sound.")) { stylePicker(L("音效","Sound"),$prefs.audioStyle) }
                Divider()
                row(L("音量","Volume")) {
                    Slider(value:$prefs.volume,in:0...1).frame(width:190)
                    Text(prefs.volume,format:.percent.precision(.fractionLength(0))).monospacedDigit().frame(width:45)
                }
            }
            block(L("声音反馈","Sound feedback")) {
                row(L("切换方向","Switch direction")) { Button(L("试听","Play")) { prefs.tick() }.disabled(!prefs.audio) }
                Divider()
                row(L("打出信号","Ping")) { Button(L("试听","Play")) { prefs.playSignal(prefs.profile.firstSignal ?? "?") }.disabled(!prefs.audio) }
                Divider()
                row(L("外部素材","External assets"),prefs.audioPack?.location.directory.path ?? L("在素材库预览和导入声音，再选为默认音效。","Preview and import sounds in Assets before choosing a default.")) {
                    Button(L("打开素材库","Open Assets")) { prefs.pane = .packs }
                }
            }
        }
    }
    private var scope:some View {
        row(L("自动配图上限","Automatic image limit"),L("两种模式共用。应用窗口可包含被遮住的内容。若单窗截图不可用，只保留可见部分。无法确认归属时仅显示标注区域。","Applies to both modes. App window can include hidden content. If window capture fails, only visible areas are included. Unknown windows use marked areas only.")) {
            Picker(L("范围","Scope"),selection:$bridge.scope) { ForEach(Scope.allCases,id:\.self){ Text($0.title) } }.frame(width:148)
        }
    }
    private var copying:some View {
        Group {
            block(L("剪贴板","Clipboard")) {
                row(L("复制模式","Copy mode"),bridge.copyMode == .standard
                    ? L("复制结构化批注和所选标注图的本机路径。在目标软件中自行粘贴。","Copy structured notes and local paths to selected images. Paste them into another app.")
                    : L("复制本机引用。在已安装 Huh? 插件的 Codex 中自行粘贴。","Copy a local reference. Paste into Codex with the Huh? plugin installed.")) {
                    Picker(L("复制模式","Copy mode"),selection:$bridge.copyMode) {
                        Text(CopyMode.standard.title).tag(CopyMode.standard)
                        Text(CopyMode.plugin.title).tag(CopyMode.plugin)
                    }.frame(width:148)
                }
                Divider()
                scope
            }
            block(L("Codex 插件","Codex plugin")) {
                row(L("本机插件","Local plugin"),L("安装后可粘贴引用码，让 Codex 读取这次标注。引用码 10 分钟后失效。","Install the plugin and paste a reference code to let Codex read this share. Codes expire in 10 minutes.")) {
                    Button(L("撤销引用","Revoke")) {
                        do { try PluginShare.local.revoke(); pluginStatus=L("当前没有可读取的引用。","No active reference.") }
                        catch { pluginStatus=error.localizedDescription }
                    }
                    Button(L("导出插件…","Export plugin…")) {
                        let panel=NSOpenPanel()
                        panel.canChooseDirectories=true; panel.canChooseFiles=false
                        panel.message=L("新建 Huh-Codex 文件夹，绑定当前应用位置。不会自动安装插件。","Create a Huh-Codex folder linked to the current app location. Install the plugin separately.")
                        guard panel.runModal() == .OK,let folder=panel.url,let exe=Bundle.main.executableURL else { return }
                        do {
                            let root=try PluginShare.exportPlugin(to:folder,executable:exe)
                            NSWorkspace.shared.activateFileViewerSelecting([root])
                            pluginStatus=L("已导出。请在终端进入 Huh-Codex，依次运行 codex plugin marketplace add . 和 codex plugin add huh@huh-local，然后重启 Codex。","Exported. In Terminal, enter the Huh-Codex folder, run “codex plugin marketplace add .” and then “codex plugin add huh@huh-local”. Restart Codex.")
                        } catch { pluginStatus=error.localizedDescription }
                    }
                }
                if !pluginStatus.isEmpty { Text(pluginStatus).textSelection(.enabled).foregroundStyle(.secondary) }
            }
        }
    }
    private var privacy:some View {
        Group {
            block(L("屏幕录制","Screen Recording")) {
                row(L("录屏权限","Capture access"),L("定格时截取当前屏幕。按窗口配图时，可能补截目标窗口被遮住或移出屏幕的部分。","Freezing captures the current display. Window images may include hidden or offscreen parts of the target window.")) {
                    if prefs.granted { Label(L("已授权","Allowed"),systemImage:"checkmark.circle.fill").foregroundStyle(.green) }
                    else { Button(L("申请授权","Request access"),action:prefs.permissions) }
                }
            }
            block(L("本机归档","Local storage")) {
                row(L("保存内容","Saved content")) { Text(L("整屏原图、标注及可选的窗口图","Full screenshots, notes and optional window images")).foregroundStyle(.secondary) }
                Divider()
                row(L("记录位置","Record folder")) { Button(L("在 Finder 显示","Show in Finder"),action:records) }
            }
        }
    }
    private var packages:some View {
        VStack(alignment:.leading,spacing:20) {
            Text(L("轮盘仅用于当前预设「","The wheel applies to “")+prefs.library.current.displayName+L("」。默认音效供未单独指定声音的预设和标签使用。","” only. Default sounds apply to presets and signals without a custom sound.")).foregroundStyle(.secondary)
            if let id=addedPack,let pack=prefs.packs[id] {
                Label(L("已加入「","Added “")+pack.style.displayName+L("」。可在下方试听、试看或应用。","”. Preview or apply below."),systemImage:"checkmark.circle").foregroundStyle(.secondary)
            }
            ForEach(prefs.unavailablePacks.keys.sorted(),id:\.self) { id in
                row((id=="league" ? L("八向素材包","Eight-way pack") : id)+L(" · 连接已断开"," · Disconnected"),prefs.unavailablePacks[id] ?? "") {
                    Button(L("重新连接…","Reconnect…")) { prefs.chooseAssets(reconnecting:id) }
                }
                Divider()
            }
            ForEach(prefs.styles.sorted { $0.rawValue == addedPack && $1.rawValue != addedPack },id:\.rawValue) { style in
                PackagePanel(prefs:prefs,style:style,pack:prefs.packs[style.rawValue],remove:{ removing=style })
                    .id(prefs.packs[style.rawValue].map(ObjectIdentifier.init))
            }
        }.alert(L("移除素材包连接？","Disconnect this pack?"),isPresented:Binding(get:{ removing != nil },set:{ if !$0 { removing=nil } }),presenting:removing) { style in
            Button(L("移除连接","Disconnect"),role:.destructive) { prefs.disconnect(style.rawValue) }
            Button(L("取消","Cancel"),role:.cancel) {}
        } message:{ style in
            Text(L("保留「\(style.displayName)」的文件和自定义布局。正在使用的轮盘或声音将回到原生方案。","Files and layouts for “\(style.displayName)” are kept. Active wheels and sounds revert to native defaults."))
        }
    }
    @ViewBuilder private var content:some View {
        switch page {
        case .general: general
        case .keys: keys
        case .presets: PresetGallery(prefs:prefs)
        case .intents: IntentManager(prefs:prefs).id(prefs.wheelStyle.rawValue)
        case .packs: packages
        case .sound: audio
        case .copying: copying
        case .privacy: privacy
        case .about:
            VStack(spacing:12) {
                Image(nsImage:prefs.appIcon.image).resizable().frame(width:92,height:92)
                Text("Huh? for macOS").font(.title.bold())
                Text("Point. Ping. Ask.").font(.system(size:18,weight:.semibold,design:.rounded))
                Text(L("指到哪里，问到哪里。","Point anywhere. Ask anything."))
                Text(["CFBundleShortVersionString","HuhBuildUTC"].compactMap { Bundle.main.infoDictionary?[$0] as? String }.joined(separator:L(" · 构建 "," · Build "))).foregroundStyle(.secondary)
                Button(L("练习定格","Practice"),action:practice)
            }.frame(maxWidth:.infinity).padding(.top,70)
        }
    }
    var body:some View {
        let columnWidth:CGFloat = page == .presets ? 800 : 760
        VStack(spacing:0) {
            HStack {
                Text(page.isSetting ? L("设置","Settings") : page.title).font(.system(size:23,weight:.bold))
                Spacer()
                if page.isSetting {
                    Picker(L("设置","Settings"),selection:Binding(get:{ page },set:{ prefs.pane=$0 })) {
                        ForEach(Pane.settings,id:\.self) { tab in Text(tab.title).tag(tab) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width:446)
                } else if page == .packs {
                    PackLibraryActions(prefs:prefs) { addedPack=$0 }
                } else if page == .presets {
                    Button(L("导入…","Import…")) { importing=true }.controlSize(.large)
                        .accessibilityIdentifier("preset-import")
                    Button(L("试用当前预设","Try preset"),action:practice).controlSize(.large)
                        .help(L("用示例画面练习当前预设，包括纯文字标注","Practice the active preset on a sample screen, including text-only notes"))
                    Button { prefs.editingPreset=prefs.library.current.duplicate() } label:{
                        Label(L("新建预设…","New preset…"),systemImage:"plus")
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                }
            }.frame(maxWidth:columnWidth).padding(.horizontal,22).frame(height:70)
            ScrollView {
                VStack(alignment:.leading,spacing:22) {
                    if !prefs.issue.isEmpty {
                        HStack { Text(prefs.issue).foregroundStyle(.orange); Spacer(); Button(L("关闭","Close")){ prefs.issue="" } }
                    }
                    if page == .packs || page == .sound,!prefs.packError.isEmpty {
                        HStack {
                            Text(prefs.packError).foregroundStyle(.orange)
                            Spacer()
                            Button(L("关闭","Close")) { prefs.packError="" }
                        }
                    }
                    if page == .sound,let id=prefs.missingAudioID {
                        row(L("音效素材已断开，暂用系统提示音。","Sound pack disconnected. Using system sounds.")) {
                            Button(L("重新连接…","Reconnect…")) { prefs.chooseAssets(reconnecting:id) }
                        }
                    }
                    content
                }.frame(maxWidth:columnWidth,alignment:.leading).frame(maxWidth:.infinity)
                    .padding(.horizontal,22).padding(.top,10).padding(.bottom,24)
            }.id(page)
        }.frame(maxWidth:.infinity,maxHeight:.infinity).toggleStyle(.switch)
        .sheet(isPresented:$importing) { PresetImportSheet(prefs:prefs) }
    }
}

private struct PackagePanel:View {
    @ObservedObject var prefs:Preferences
    let style:SignalStyle
    let pack:SignalPack?
    let remove:()->Void
    @ViewState private var choice:String?
    @ViewState private var sequence=0
    private var selected:String { choice ?? style.question }

    private func use(_ label:String,selection:Binding<SignalStyle>)->some View {
        let active=selection.wrappedValue==style
        return Button { selection.wrappedValue=style } label:{
            HStack(spacing:5) {
                Image(systemName:active ? "checkmark.circle.fill" : "circle").foregroundStyle(active ? Color.accentColor : .secondary)
                Text(label)
            }.frame(width:Language.ui == .english ? 122 : 84)
        }.help(active ? L("已选为","Selected for ")+label+L("方案","") : L("设为","Use for ")+label+L("方案",""))
            .accessibilityAddTraits(active ? .isSelected : [])
    }
    private var header:some View {
        HStack(spacing:10) {
            VStack(alignment:.leading,spacing:5) {
                Text(style.displayName).font(.system(size:16,weight:.semibold)).lineLimit(1)
                Text(L("\(style.slots.count) 向  ·  \(style.catalog.count) 个标签  ·  ","\(style.slots.count) directions  ·  \(style.catalog.count) signals  ·  ")+(pack==nil ? L("内置","Built in") : L("本机目录","Local folder")))
                    .font(.callout).foregroundStyle(.secondary)
            }.help(pack?.manifest.source ?? L("Huh? 原生","Huh? Native"))
            Spacer()
            use(L("轮盘","Wheel"),selection:$prefs.wheelStyle)
            use(L("默认音效","Default sound"),selection:$prefs.audioStyle)
            if let pack {
                Menu {
                    Button(L("在 Finder 显示清单","Show manifest in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([pack.location.manifest]) }
                    Button(L("重新加载","Reload")) {
                        do { try prefs.reload(pack) } catch { prefs.packError=error.localizedDescription }
                    }
                    Divider()
                    Button(L("移除连接…","Disconnect…"),role:.destructive,action:remove)
                } label:{ Image(systemName:"ellipsis.circle") }.menuIndicator(.hidden).fixedSize().frame(width:40).help(L("管理此包","Manage pack"))
            } else { Color.clear.frame(width:40,height:24) }
        }
    }
    private var tiles:some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:8),spacing:6) {
            ForEach(style.catalog,id:\.self) { id in
                Button { choice=id; sequence=0 } label:{
                    VStack(spacing:2) {
                        SignalIcon(signal:id,pack:pack,side:27)
                        Text(style.standard(id).displayName).font(.system(size:11,weight:.medium)).lineLimit(1)
                    }.frame(maxWidth:.infinity).frame(height:56).foregroundStyle(.white)
                        .background(.white.opacity(selected==id ? 0.16 : 0.045),in:RoundedRectangle(cornerRadius:8))
                        .overlay(RoundedRectangle(cornerRadius:8).stroke(selected==id ? Color.yellow : .clear,lineWidth:1.5))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).help(style.standard(id).displayName)
            }
        }.padding(10).background(Color(red:0.07,green:0.13,blue:0.22),in:RoundedRectangle(cornerRadius:12))
    }
    var body:some View {
        VStack(spacing:14) {
            header
            tiles
            HStack(spacing:10) {
                Text(style.standard(selected).displayName).font(.headline).lineLimit(1)
                Text(pack?.sound(for:selected)==nil ? L("系统提示音","System sound") : L("包内音效","Pack sound")).font(.callout).foregroundStyle(.secondary)
                Spacer(minLength:65)
                Button { prefs.play(selected,bank:pack) } label:{ Label(L("试听音效","Play sound"),systemImage:"speaker.wave.2") }
                    .disabled(!prefs.audio).help(prefs.audio ? L("试听此标签","Play this signal") : L("请先开启声音","Enable sound first"))
                Button { sequence += 1 } label:{ Label(L("试看动效","Preview effect"),systemImage:"play.circle") }
            }.frame(height:33).overlay {
                PingPreview(signal:selected,pack:pack,sequence:sequence).id(selected)
                    .frame(width:120,height:120).scaleEffect(0.72).allowsHitTesting(false)
            }
        }.padding(16).background(Color.secondary.opacity(0.05),in:RoundedRectangle(cornerRadius:15))
            .overlay(RoundedRectangle(cornerRadius:15).stroke(.secondary.opacity(0.15)))
    }
}
