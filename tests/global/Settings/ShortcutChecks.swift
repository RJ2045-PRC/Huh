import AppKit
import Carbon

func checkShortcutRegistration() -> (HotKey, HotKey) {
    let key = HotKey()
    let mods = UInt32(cmdKey | optionKey | controlKey | shiftKey)
    let binding = Shortcut(code:UInt32(kVK_ANSI_9),modifiers:mods,key:"9")
    let reserved = Shortcut(code:UInt32(kVK_ANSI_C),modifiers:UInt32(cmdKey),key:"C")
    precondition(Shortcut.initial.name == "⌃⇧H")
    precondition(key.bind(binding) == nil)
    precondition(key.bind(reserved) != nil && key.current == binding)
    let other = HotKey()
    precondition(other.bind(binding) != nil && other.current == nil)
    precondition(key.bind(Shortcut(code:UInt32(kVK_ANSI_8),modifiers:mods,key:"8")) == nil)
    precondition(other.bind(binding) == nil)
    print("Shortcuts: reserved and occupied rejected, old binding retained until replacement")
    return (key, other)
}
