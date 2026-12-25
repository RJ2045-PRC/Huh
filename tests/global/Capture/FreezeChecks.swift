import AppKit
import Carbon

func checkFreezeInteractions() {
    let size = CGSize(width:900,height:700)
    let window = FreezeWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:.borderless,
                              backing:.buffered,defer:false)
    let view = FreezeView(image:sampleScreen(size),size:size,wheel:true,practice:true,
                          pack:nil,profile:WheelProfile(.native))
    let suite="huh.freeze.tests."+UUID().uuidString
    let defaults=UserDefaults(suiteName:suite)!
    defer { defaults.removePersistentDomain(forName:suite) }
    let legacy=[Shortcut.finishDefaults[1],Shortcut.finishDefaults[0],
                Shortcut(code:36,modifiers:UInt32(cmdKey | shiftKey),key:"↵")]
    let original=try! JSONEncoder().encode(legacy)
    defaults.set(original,forKey:"finishKeys")
    let prefs=Preferences(defaults:defaults,legacyAssets:nil)
    precondition(prefs.finishKeys.map(\.name)==["⌘↵","↵"])
    view.prefs=prefs
    var actions=[Finish]()
    view.onSave={ marks,action in
        precondition(!marks.isEmpty)
        actions.append(action)
    }
    window.contentView = view
    window.makeFirstResponder(view)
    func key(_ code:UInt16, _ chars:String, _ modifiers:NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:modifiers,timestamp:0,
                         windowNumber:window.windowNumber,context:nil,characters:chars,
                         charactersIgnoringModifiers:chars,isARepeat:false,keyCode:code)!
    }
    func mouse(_ type:NSEvent.EventType, _ point:CGPoint, _ modifiers:NSEvent.ModifierFlags = [],
               clicks:Int = 1) -> NSEvent {
        NSEvent.mouseEvent(with:type,location:view.convert(point,to:nil),modifierFlags:modifiers,timestamp:0,
                           windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:clicks,pressure:1)!
    }
    func gesture(_ from:CGPoint, _ to:CGPoint, _ flags:NSEvent.ModifierFlags = [], clicks:Int = 1) {
        view.mouseDown(with:mouse(.leftMouseDown,from,flags,clicks:clicks))
        view.mouseUp(with:mouse(.leftMouseUp,to,flags,clicks:clicks))
    }
    func undo() {
        precondition(window.performKeyEquivalent(with:key(6,"z",.command)))
    }
    let a = CGPoint(x:180,y:280), b = CGPoint(x:440,y:280)
    view.setupBar()
    for y in [646,68] {
        for x in [90,320,810] {
            let p=CGPoint(x:x,y:y)
            gesture(p,p)
            gesture(p,a,.shift)
            precondition(view.picked==nil && view.draft.marks.isEmpty)
        }
        view.keyDown(with:key(48,"\t"))
    }
    gesture(a,a)
    precondition(view.draft.selection==0 && view.draft.marks.count==1 && !view.locked && window.firstResponder === view)
    view.insertText("")
    precondition(!view.locked)
    view.insertText(NSAttributedString(string:"语音转写"),replacementRange:NSRange(location:NSNotFound,length:0))
    let speech=window.firstResponder as! NSTextView
    precondition(speech.string=="语音转写")
    speech.doCommand(by:#selector(NSResponder.insertNewline(_:)))
    precondition(view.draft.marks.first?.note=="语音转写")
    undo()
    undo()
    gesture(a,a,.shift)
    gesture(b,b,.shift)
    gesture(a,a,.shift)
    precondition(view.draft.selection == 0 && view.draft.marks.map(\.count) == [2,1])
    precondition(view.picked == nil && window.firstResponder === view)
    view.mouseMoved(with:mouse(.mouseMoved,CGPoint(x:a.x+1,y:a.y)))
    precondition(!view.subviews.contains { $0 is MarkCard },"Post-Ping movement reopened the card")
    view.mouseMoved(with:mouse(.mouseMoved,CGPoint(x:300,y:220)))
    view.mouseMoved(with:mouse(.mouseMoved,a))
    precondition(view.subviews.contains { $0 is MarkCard },"Re-entering a Ping should preview it")
    checkNoteInput(view,window:window) { text in
        (window.firstResponder as! NSTextView).doCommand(by:#selector(NSResponder.insertNewline(_:)))
        precondition(view.draft.marks.map(\.note)==[text,""])
        undo()
    }
    view.mouseMoved(with:mouse(.mouseMoved,b))
    precondition(view.subviews.contains { $0 is MarkCard })
    view.keyDown(with:key(8,"c"))
    let editor = window.firstResponder as! NSTextView
    precondition(editor.string == "c")
    editor.unmarkText()
    editor.setMarkedText("ni",selectedRange:NSRange(location:2,length:0),
                         replacementRange:NSRange(location:1,length:0))
    precondition(editor.hasMarkedText())
    let inputField = view.subviews.compactMap { $0 as? MarkCard }.last!.subviews
        .compactMap { $0 as? NSTextField }.first { $0.currentEditor() === editor }!
    precondition(!view.control(inputField,textView:editor,doCommandBy:#selector(NSResponder.insertNewline(_:))))
    editor.insertText("你",replacementRange:editor.markedRange())
    editor.doCommand(by:#selector(NSResponder.insertNewline(_:)))
    precondition(view.draft.marks[0].note == "c你" && window.firstResponder === view && actions.isEmpty)
    let firstBadge = CGPoint(x:a.x,y:a.y-30), secondBadge = CGPoint(x:b.x,y:b.y-30)
    gesture(secondBadge,secondBadge)
    precondition(view.draft.selection == 1 && view.picked == nil)
    view.mouseMoved(with:mouse(.mouseMoved,firstBadge))
    let actionsByMark=view.subviews.flatMap(\.subviews).compactMap { $0 as? NSButton }
    precondition(actionsByMark.contains { $0.title=="编辑" && $0.isEnabled })
    precondition(actionsByMark.contains { $0.title=="删除" && $0.isEnabled })
    actionsByMark.first { $0.title=="编辑" }!.performClick(nil)
    precondition((window.firstResponder as? NSTextView)?.string=="c你")
    func localButton(_ name:String)->NSButton {
        view.subviews.flatMap(\.subviews).compactMap { $0 as? NSButton }.first { $0.title==name }!
    }
    localButton("取消").performClick(nil)
    gesture(firstBadge,firstBadge)
    localButton("删除").performClick(nil)
    precondition(view.draft.marks.map(\.point)==[b])
    undo()
    precondition(view.draft.marks.map(\.point)==[a,b])
    gesture(secondBadge,secondBadge)
    view.mouseMoved(with:mouse(.mouseMoved,firstBadge))
    view.keyDown(with:key(51,"\u{7f}"))
    precondition(view.draft.marks.map(\.point)==[b],"Delete must target the visible card")
    undo()
    gesture(firstBadge,firstBadge,clicks:2)
    let existing = window.firstResponder as! NSTextView
    precondition(existing.selectedRange() == NSRange(location:2,length:0))
    existing.insertText("!",replacementRange:existing.selectedRange())
    existing.doCommand(by:#selector(NSResponder.cancelOperation(_:)))
    precondition(view.draft.marks[0].note == "c你")
    view.keyDown(with:key(51,"\u{7f}"))
    precondition(view.draft.selection == nil && view.draft.marks.map(\.point) == [b])
    gesture(secondBadge,secondBadge,clicks:2)
    let shifted = window.firstResponder as! NSTextView
    shifted.insertText("B",replacementRange:shifted.selectedRange())
    shifted.doCommand(by:#selector(NSResponder.insertNewline(_:)))
    precondition(view.draft.marks[0].note == "B")
    undo()
    undo()
    precondition(view.draft.selection == 0 && view.draft.marks.map(\.note) == ["c你",""])
    undo()
    undo()
    precondition(view.draft.marks.map(\.count) == [1,1] && view.draft.selection == 1)
    undo()
    view.keyDown(with:key(117,"\u{f728}",.function))
    precondition(view.draft.marks.isEmpty && view.draft.canUndo)
    undo()
    precondition(view.draft.selection == 0 && view.draft.marks.map(\.point) == [a])
    let archived = view.draft.marks[0]
    undo()
    view.applyRecognition([],history:[archived],fingerprint:"synthetic")
    gesture(firstBadge,firstBadge)
    precondition(view.picked != nil && view.draft.selection == nil)
    let historyBox = view.subviews.compactMap { $0 as? MarkCard }.last!
    let historyInput = historyBox.subviews.compactMap { $0 as? NSTextField }.first { $0.isSelectable }!
    precondition(!historyInput.isEditable)
    view.dismiss()
    view.keyDown(with:key(51,"\u{7f}"))
    precondition(view.draft.marks.isEmpty && !view.draft.canUndo)
    gesture(b,b,.shift)
    var closed = false
    view.onClose = { closed = true }
    view.keyDown(with:key(53,"\u{1b}"))
    precondition(view.draft.selection == nil && !closed)
    view.mouseMoved(with:mouse(.mouseMoved,secondBadge))
    precondition(view.subviews.contains { $0 is MarkCard })
    view.keyDown(with:key(53,"\u{1b}"))
    precondition(!closed && !view.subviews.contains { $0 is MarkCard })
    view.keyDown(with:key(53,"\u{1b}"))
    precondition(closed)
    let card = Target(rect:CGRect(x:70,y:65,width:260,height:140),text:"退款率 3.8% 较上期",kind:"文字块")
    let field = Target(rect:CGRect(x:86,y:80,width:140,height:58),text:"退款率 3.8%",kind:"字段")
    let value = Target(rect:CGRect(x:86,y:115,width:50,height:23),text:"3.8%")
    let cluster = Cluster(target:card,lines:[Line(target:value,words:[])],fields:[field])
    let valuePoint = CGPoint(x:110,y:125)
    view.applyRecognition([cluster],history:[],fingerprint:"synthetic")
    view.mouseMoved(with:mouse(.mouseMoved,valuePoint))
    RunLoop.main.run(until:Date().addingTimeInterval(0.48))
    view.mouseDown(with:mouse(.leftMouseDown,valuePoint))
    precondition(view.picked?.target.text == field.text && view.picked?.target.kind == "字段")
    let scroll = NSEvent(cgEvent:CGEvent(scrollWheelEvent2Source:nil,units:.line,
                        wheelCount:1,wheel1:-1,wheel2:0,wheel3:0)!)!
    view.scrollWheel(with:scroll)
    view.mouseMoved(with:mouse(.mouseMoved,b))
    precondition(view.picked?.target.rect == field.rect)
    view.dismiss()
    view.scrollWheel(with:scroll)
    view.mouseDown(with:mouse(.leftMouseDown,valuePoint))
    precondition(view.picked?.target.rect == card.rect)
    view.dismiss()
    view.keyDown(with:key(49," "))
    gesture(a,CGPoint(x:b.x,y:b.y+30))
    precondition(view.draft.marks.last?.selected.kind == "区域" && !view.locked)
    undo()
    precondition(window.performKeyEquivalent(with:key(36,"\r")))
    precondition(actions==[.copy])
    view.failed("模拟复制失败")
    precondition(window.performKeyEquivalent(with:key(36,"\r",.command)))
    precondition(actions==[.copy,.save])

    let copyKey=Shortcut.read(key(36,"\r",.option),allowReturn:true)!
    prefs.setFinish(copyKey,index:Finish.copy.rawValue)
    precondition(defaults.data(forKey:"finishKeys")==original)
    precondition(Shortcut.finishKeys(in:defaults)==[Shortcut.finishDefaults[0],copyKey])
    defaults.removeObject(forKey:Shortcut.finishKeyPreference)
    let customLegacy=[legacy[0],copyKey,legacy[2]]
    defaults.set(try! JSONEncoder().encode(customLegacy),forKey:"finishKeys")
    precondition(Shortcut.finishKeys(in:defaults)==[Shortcut.finishDefaults[0],copyKey])
    print("Freeze: merge selection, native first key and marked text, badge editing, delete/undo, history, Esc, Return completion and shortcut migration OK")
}
