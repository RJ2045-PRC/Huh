import AppKit

// The canvas accepts dictation before a field is visible. Once input starts,
// keep forwarding callbacks from the original client to the same field editor.
class NoteCanvas:NSView,NSTextInputClient {
    var noteTarget:(text:String,point:CGPoint)? { nil }
    var activeText:NSTextView? { nil }
    var canReceiveNote:Bool { noteTarget != nil }
    func beginNote() {}

    // A release can land inside another mark. Ignore pointer jitter and the
    // new mark until the pointer leaves it. A deliberate click always wins.
    private var release:(index:Int,point:CGPoint)?
    var suppressingPreview:Bool { release != nil }
    func suppressPreview(after index:Int?,at point:CGPoint) {
        release=index.map { ($0,point) }
    }
    func resumePreviews() { release=nil }
    func allowsPreview(at point:CGPoint,index:Int?)->Bool {
        guard let release else { return true }
        if index==release.index || hypot(point.x-release.point.x,point.y-release.point.y)<=3 { return false }
        resumePreviews()
        return true
    }

    private func noteEditor()->NSTextView? {
        if activeText==nil,canReceiveNote { beginNote() }
        return activeText
    }
    @discardableResult func handleNoteKey(_ event:NSEvent)->Bool {
        guard canReceiveNote,event.modifierFlags.intersection([.command,.control,.function]).isEmpty,
              let chars=event.charactersIgnoringModifiers,!chars.isEmpty,
              !chars.unicodeScalars.contains(where:{ CharacterSet.controlCharacters.contains($0) ||
                  (0xF700...0xF8FF).contains($0.value) }),let editor=noteEditor() else { return false }
        // Let the input method interpret the first physical key exactly once.
        editor.keyDown(with:event)
        return true
    }
    override func insertText(_ string:Any) {
        insertText(string,replacementRange:NSRange(location:NSNotFound,length:0))
    }
    private func containsText(_ value:Any)->Bool {
        if let text=value as? NSAttributedString { return text.length>0 }
        return (value as? String)?.isEmpty == false
    }
    func insertText(_ string:Any,replacementRange:NSRange) {
        guard containsText(string) || activeText != nil else { return }
        noteEditor()?.insertText(string,replacementRange:replacementRange)
    }
    func setMarkedText(_ string:Any,selectedRange:NSRange,replacementRange:NSRange) {
        guard containsText(string) || activeText != nil else { return }
        noteEditor()?.setMarkedText(string,selectedRange:selectedRange,replacementRange:replacementRange)
    }
    func unmarkText() { activeText?.unmarkText() }
    func hasMarkedText()->Bool { activeText?.hasMarkedText() ?? false }
    func markedRange()->NSRange { activeText?.markedRange() ?? NSRange(location:NSNotFound,length:0) }
    func selectedRange()->NSRange {
        if let activeText { return activeText.selectedRange() }
        guard let target=noteTarget else { return NSRange(location:NSNotFound,length:0) }
        return NSRange(location:target.text.utf16.count,length:0)
    }
    func validAttributesForMarkedText()->[NSAttributedString.Key] { activeText?.validAttributesForMarkedText() ?? [] }
    func attributedSubstring(forProposedRange range:NSRange,actualRange:NSRangePointer?)->NSAttributedString? {
        activeText?.attributedSubstring(forProposedRange:range,actualRange:actualRange)
    }
    func firstRect(forCharacterRange range:NSRange,actualRange:NSRangePointer?)->NSRect {
        if let activeText { return activeText.firstRect(forCharacterRange:range,actualRange:actualRange) }
        guard let window,let target=noteTarget else { return .zero }
        return window.convertToScreen(convert(CGRect(origin:target.point,size:CGSize(width:1,height:18)),to:nil))
    }
    func characterIndex(for point:NSPoint)->Int { activeText?.characterIndex(for:point) ?? NSNotFound }
}
