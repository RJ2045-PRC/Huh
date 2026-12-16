import AppKit

enum AppIcon:String,CaseIterable {
    case midnight="F1", cream="F2", mint="F3", blueberry="F4", macintosh="F5", glacier="F6", classic="Classic"

    static let initial:AppIcon = .blueberry
    var resource:String { self == .initial ? "Huh" : rawValue }
    var image:NSImage {
        NSImage(named:resource) ?? NSApp.applicationIconImage
    }
}
