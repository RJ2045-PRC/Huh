import SwiftUI

// Route record commands only inside the library. Editors, dialogs and the freeze window
// keep their own responder chains, including Command-A and both delete keys.
final class LibraryWindow:EditingWindow {
    private(set) var pictureWindow:RecordPictureWindow?
    private var home:HomeView? { (contentViewController as? NSHostingController<HomeView>)?.rootView }
    private var library:HomeView? {
        guard attachedSheet==nil,!(firstResponder is NSTextView),
              let home,
              home.prefs.pane==nil,!home.prefs.recording,home.history.removal==nil,
              home.bridge.outgoing==nil else { return nil }
        return home
    }
    private func handle(_ event:NSEvent)->Bool {
        guard let home=library else { return false }
        let history=home.history
        let flags=event.modifierFlags.intersection([.command,.shift,.option,.control])
        if flags == .command || flags == [.command,.shift] {
            switch (event.charactersIgnoringModifiers?.lowercased(),flags.contains(.shift)) {
            case ("a",false): selectAll(nil)
            case ("a",true): history.clearChecked(); history.selection=nil
            case ("c",false): copy(nil)
            case ("f",false): history.searchRequest += 1
            case ("o",false): previewRecord(nil)
            case ("z",false): undo(nil)
            case ("z",true): redo(nil)
            default: return handleNavigation(event,home:home,flags:flags)
            }
            return true
        }
        return handleNavigation(event,home:home,flags:flags)
    }
    private func handleNavigation(_ event:NSEvent,home:HomeView,flags:NSEvent.ModifierFlags)->Bool {
        let history=home.history
        guard flags.isSubset(of:[.command,.shift]) else { return false }
        switch event.keyCode {
        case 51,117:
            guard !flags.contains(.shift) else { return false }
            if !event.isARepeat { trashRecords(nil) }
        case 126,125,115,119:
            let up=event.keyCode==126 || event.keyCode==115
            let modifiers=event.keyCode==115 || event.keyCode==119 ? flags.union(.command) : flags
            history.step(up ? -1 : 1,rows:history.visible(home.bridge),modifiers:modifiers)
        case 53 where flags.isEmpty:
            if !history.checked.isEmpty { history.clearChecked(); return true }
            if history.selected.count>1 { history.selection=history.cursor }
            else if !history.query.isEmpty { history.query="" }
            else { history.selection=nil }
        case 49,36,76:
            guard flags.isEmpty else { return false }
            if !event.isARepeat { previewRecord(nil) }
        default: return false
        }
        return true
    }
    override func performKeyEquivalent(with event:NSEvent)->Bool {
        if event.modifierFlags.contains(.command),handle(event) { return true }
        return super.performKeyEquivalent(with:event)
    }
    override func sendEvent(_ event:NSEvent) {
        if event.type == .keyDown,handle(event) { return }
        // Preserve the modifiers from mouse-down until the SwiftUI button completes.
        if event.type == .leftMouseDown { home?.history.clickModifiers=event.modifierFlags }
        super.sendEvent(event)
        if event.type == .leftMouseUp { home?.history.clickModifiers=[] }
    }
    override func selectAll(_ sender:Any?) {
        guard let home=library else { return }
        let rows=home.history.visible(home.bridge)
        home.history.selectAll(rows)
        home.history.checked=Set(rows.flatMap { group in home.history.indices(group).map(group.key) })
    }
    @objc func copy(_ sender:Any?) {
        guard let home=library,!home.bridge.busy else { return }
        let groups=home.history.batch(home.history.visible(home.bridge))
        if !groups.isEmpty { home.bridge.copy(groups:groups) }
    }
    @objc func undo(_ sender:Any?) {
        guard let home=library else { return }
        home.history.undoTrash(home.bridge)
    }
    @objc func redo(_ sender:Any?) {
        guard let home=library,!home.bridge.busy else { return }
        home.history.requestRedo()
    }
    @objc func previewRecord(_ sender:Any?) {
        guard let home=library,home.history.selected.count==1,
              let group=home.history.chosen(in:home.history.visible(home.bridge)).first else { return }
        showRecordPicture(group)
    }
    func showRecordPicture(_ group:HistoryGroup) {
        guard let home,attachedSheet==nil,home.prefs.pane==nil,
              home.history.removal==nil,home.bridge.outgoing==nil else { return }
        if let pictureWindow {
            if pictureWindow.recordID==group.id, pictureWindow.group.revision==group.revision,
               pictureWindow.reader?.task==home.history.activeTask?.id {
                pictureWindow.makeKeyAndOrderFront(nil)
                return
            }
            pictureWindow.close()
            guard self.pictureWindow==nil else { return }
        }
        let viewer=RecordPictureWindow(group:group,selected:-1,on:screen,prefs:home.prefs)
        viewer.attachLibrary(home.history)
        viewer.canChange={ [weak history=home.history,weak bridge=home.bridge] in
            history?.removal==nil && bridge?.outgoing==nil && bridge?.busy==false
        }
        if screen==nil {
            viewer.setFrameOrigin(CGPoint(x:frame.midX-viewer.frame.width/2,y:frame.midY-viewer.frame.height/2))
        }
        viewer.onSelection={ [weak history=home.history,weak viewer] index in
            if let history,let viewer,history.selection==viewer.recordID { history.selectPin(index,in:viewer.group) }
        }
        viewer.onClose={ [weak self] wasKey in
            guard let self else { return }
            pictureWindow=nil
            if wasKey,isVisible { makeKeyAndOrderFront(nil) }
        }
        pictureWindow=viewer
        viewer.makeKeyAndOrderFront(nil)
    }
    override func close() {
        pictureWindow?.close()
        super.close()
    }
    @objc func trashRecords(_ sender:Any?) {
        guard let home=library,!home.bridge.busy else { return }
        let batch=home.history.chosen(in:home.history.visible(home.bridge))
        let batchKeys=Set(batch.flatMap { group in group.marks.indices.map(group.key) })
        guard (home.history.checked.isEmpty || home.history.checked==batchKeys),
              home.history.batch(home.history.visible(home.bridge)).allSatisfy({ $0.numbers==nil }) else {
            home.bridge.notice=L("仅整组可移到废纸篓。要删除单条，请使用批注卡片。","Trash is for whole frames. Delete a single mark on its card.")
            return
        }
        if !batch.isEmpty { home.history.removal=batch }
    }
    override func validateMenuItem(_ item:NSMenuItem)->Bool {
        switch item.action {
        case #selector(undo(_:)): return library.map { $0.history.canUndo && !$0.bridge.busy } ?? false
        case #selector(redo(_:)): return library.map { $0.history.canRedo && !$0.bridge.busy } ?? false
        case #selector(selectAll(_:)): return library.map { !$0.history.visible($0.bridge).isEmpty } ?? false
        case #selector(copy(_:)): return library.map { !$0.bridge.busy && (!$0.history.selected.isEmpty || !$0.history.checked.isEmpty) } ?? false
        case #selector(trashRecords(_:)): return library.map { !$0.bridge.busy && !$0.history.selected.isEmpty } ?? false
        case #selector(previewRecord(_:)): return library?.history.selected.count==1
        default: return super.validateMenuItem(item)
        }
    }
}
