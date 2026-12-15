import AppKit
import Carbon

struct Shortcut: Equatable, Codable {
    let code: UInt32
    let modifiers: UInt32
    let key: String
    static let initial = Shortcut(code: UInt32(kVK_ANSI_H), modifiers: UInt32(controlKey | shiftKey), key: "H")
    var name:String { storedName.replacingOccurrences(of:"空格",with:L("空格","Space")) }
    private var storedName: String {
        [(controlKey,"⌃"),(optionKey,"⌥"),(shiftKey,"⇧"),(cmdKey,"⌘")]
            .filter { modifiers & UInt32($0.0) != 0 }.map { $0.1 }.joined() + key
    }
    static let finishDefaults=[cmdKey,0].map { Shortcut(code:36,modifiers:UInt32($0),key:"↵") }
    static let finishKeyPreference="finishKeys.v2"
    static func finishKeys(in defaults:UserDefaults) -> [Shortcut] {
        func read(_ name:String) -> [Shortcut]? {
            guard let data=defaults.data(forKey:name) else { return nil }
            return try? JSONDecoder().decode([Shortcut].self,from:data)
        }
        if let keys=read(finishKeyPreference),keys.count==finishDefaults.count,
           !keys[0].matches(keys[1]), !keys.contains(where:\.reserved) {
            return keys
        }
        guard let legacy=read("finishKeys"),legacy.count==3 else { return finishDefaults }
        // The two former defaults were reversed. Preserve explicitly changed bindings.
        let save=legacy[0].matches(finishDefaults[1]) || legacy[0].reserved ? finishDefaults[0] : legacy[0]
        let copy=legacy[1].matches(finishDefaults[0]) || legacy[1].reserved ? finishDefaults[1] : legacy[1]
        return save.matches(copy) ? finishDefaults : [save,copy]
    }
    func matches(_ other:Shortcut)->Bool { code==other.code && modifiers==other.modifiers }
    static func read(_ e: NSEvent, allowReturn:Bool=false) -> Shortcut? {
        var mods: UInt32 = 0
        for (flag,mask) in [(NSEvent.ModifierFlags.command,cmdKey),(.control,controlKey),(.option,optionKey),(.shift,shiftKey)] {
            if e.modifierFlags.contains(flag) { mods |= UInt32(mask) }
        }
        if allowReturn && (e.keyCode==36 || e.keyCode==76) { return Shortcut(code:36,modifiers:mods,key:"↵") }
        guard mods & UInt32(controlKey | cmdKey | optionKey) != 0,
              let value = e.characters(byApplyingModifiers: [])?.uppercased(), value.count == 1,
              "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 ".contains(value) else { return nil }
        return Shortcut(code:UInt32(e.keyCode), modifiers:mods, key:value == " " ? "空格" : value)
    }
    var reserved: Bool {
        ["⌘空格","⌃空格","⌥⌘空格","⌘Q","⌘W","⌘C","⌘V","⌘X","⌘A","⌘S","⌘Z","⌘H","⌘M",
         "⇧⌘3","⇧⌘4","⇧⌘5","⇧⌘6","⌃⌘Q"].contains(storedName)
    }
}

final class HotKey {
    private var handler: EventHandlerRef?
    private var registration: EventHotKeyRef?
    private var serial: UInt32 = 0
    var onChange: (Bool) -> Void = { _ in }
    private(set) var current: Shortcut?
    init() {
        var events = [kEventHotKeyPressed,kEventHotKeyReleased].map {
            EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32($0))
        }
        InstallEventHandler(GetApplicationEventTarget(), { _,event,context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            var id = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard result == noErr, id.id == owner.serial, id.signature == 0x48554847 else { return OSStatus(eventNotHandledErr) }
            owner.onChange(GetEventKind(event) == UInt32(kEventHotKeyPressed))
            return noErr
        }, events.count, &events, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    func bind(_ proposed: Shortcut) -> String? {
        guard handler != nil else { return L("系统快捷键服务不可用","System shortcut service unavailable") }
        if proposed == current { return nil }
        guard !proposed.reserved else { return L("与常用系统或编辑快捷键冲突，请换一个组合。","Choose a shortcut that does not conflict with system or editing shortcuts.") }
        var next: EventHotKeyRef?
        let status = RegisterEventHotKey(proposed.code, proposed.modifiers, EventHotKeyID(signature:0x48554847,id:serial+1),
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &next)
        guard status == noErr, let next else {
            return status == eventHotKeyExistsErr ? L("快捷键已被占用，请换一个组合。","Shortcut already in use. Choose another.") : L("系统无法注册这个快捷键（\(status)）。","Cannot register this shortcut (\(status)).")
        }
        if let registration { UnregisterEventHotKey(registration) }
        registration = next
        current = proposed
        serial += 1
        return nil
    }
    deinit {
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
    }
}
