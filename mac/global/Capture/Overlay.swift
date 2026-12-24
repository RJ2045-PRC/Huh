import Combine
import AppKit
import SwiftUI

class EditingWindow: NSWindow {
    // The menu-bar-only mode also needs the standard window and editing shortcuts.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if styleMask.contains(.closable), attachedSheet == nil,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers?.lowercased() == "w" {
            performClose(nil)
            return true
        }
        if let field=firstResponder as? NSTextView,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == [.command,.shift],
           event.charactersIgnoringModifiers?.lowercased()=="z" {
            field.undoManager?.redo()
            return true
        }
        if let field = firstResponder as? NSTextView,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "v": field.pasteAsPlainText(nil)
            case "c": field.copy(nil)
            case "x": field.cut(nil)
            case "a": field.selectAll(nil)
            case "z": field.undoManager?.undo()
            default: return super.performKeyEquivalent(with:event)
            }
            return true
        }
        return super.performKeyEquivalent(with:event)
    }
}

final class FreezeWindow: EditingWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func cancelOperation(_ sender: Any?) { (contentView as? FreezeView)?.cancelLayer() }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if !(firstResponder is NSTextView), event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.keyCode == 6, let view = contentView as? FreezeView { view.undoLast(); return true }
        if let view=firstResponder as? FreezeView,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers?.lowercased()=="v",
           view.canReceiveNote, let text=NSPasteboard.general.string(forType:.string), !text.isEmpty {
            view.insertText(text)
            return true
        }
        if !(firstResponder is NSTextView),let view=contentView as? FreezeView,
           view.handleShortcut(event) { return true }
        return super.performKeyEquivalent(with:event)
    }
}

private let navy = NSColor(srgbRed:0.055,green:0.135,blue:0.225,alpha:0.96)
private let blue = NSColor(srgbRed:0.12,green:0.47,blue:0.98,alpha:1)
private let red = NSColor(srgbRed:0.88,green:0.14,blue:0.27,alpha:1)

func paintText(_ s:String, at p:CGPoint, size:CGFloat, color:NSColor, weight:NSFont.Weight = .regular) {
    (s as NSString).draw(at:p, withAttributes:[.font:NSFont.systemFont(ofSize:size, weight:weight),.foregroundColor:color])
}

func sampleScreen(_ size: CGSize, wheel:Bool = true) -> CGImage {
    let image = NSImage(size:size, flipped:true) { rect in
        NSColor(srgbRed:0.93,green:0.95,blue:0.98,alpha:1).setFill()
        rect.fill()
        let width = min(size.width-60,850), x = (size.width-width)/2, y = max(36,(size.height-430)/2)
        paintText(L("Huh?    /    定格练习","Huh?    /    Practice"), at:CGPoint(x:x,y:y), size:18, color:blue, weight:.semibold)
        paintText(L("把鼠标移到退款率上","Point to the refund rate"), at:CGPoint(x:x,y:y+48), size:31, color:navy, weight:.bold)
        paintText(L("指向文字可选完整字段，滚轮可以切换范围。","Hover to select a field. Scroll to change the selection."), at:CGPoint(x:x,y:y+101), size:18, color:navy)
        for (i,item) in [[L("成交金额","Sales"),"¥ 86,400",L("+12%  较上期","+12%  vs. last period")],[L("退款率","Refund rate"),"3.8%",L("+1.7%  较上期","+1.7%  vs. last period")]].enumerated() {
            let start = x + CGFloat(i)*(width+20)/2
            NSColor.white.setFill()
            NSBezierPath(roundedRect:NSRect(x:start,y:y+160,width:(width-20)/2,height:186),xRadius:15,yRadius:15).fill()
            paintText(item[0],at:CGPoint(x:start+30,y:y+185),size:20,color:navy,weight:.medium)
            paintText(item[1],at:CGPoint(x:start+30,y:y+225),size:40,color:navy,weight:.bold)
            paintText(item[2],at:CGPoint(x:start+30,y:y+295),size:18,color:i==0 ? .systemGreen : red)
        }
        let hint = wheel ? L("拖动打 Ping，松手后直接打字","Drag to ping, release and type") : L("单击标注，按住空格拖动框选","Click to mark. Hold Space and drag to select.")
        paintText(L("练习画面  ·  ","Practice  ·  ")+hint,at:CGPoint(x:x,y:y+381),size:16,color:navy)
        return true
    }
    return image.cgImage(forProposedRect:nil, context:nil, hints:nil)!
}

struct Pick {
    var target: Target
    let context: String
    let point: CGPoint
    var signal: String

}

final class FreezeView: NSView, NSTextFieldDelegate {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }
    let original: CGImage
    private let picture: NSImage
    private let wheel: Bool
    private let pack: SignalPack?
    private let packs: [String:SignalPack]
    private let profile: WheelProfile
    private let geometry: SignalStyle
    private let practice: Bool
    private var groups = [Cluster]()
    private var history = [Mark]()
    private(set) var draft = Draft()
    private var anchors = [WindowAnchor]()
    private var editIndex: Int?
    private var readingHistory = false
    private var repeatSignal = false
    private var wheelOpened = false
    private var wheelSizing:WheelSizing?
    private var liveWheel:GlassWheel?
    private var practiceLook:WheelAppearance?
    var appearanceChoice:WheelAppearance { practiceLook ?? prefs?.wheelAppearance ?? .floating }
    private var filing:AnyCancellable?
    private var lookup=UUID()
    var taskHistory:HistoryList?
    var prefs:Preferences?
    private var toolbar=NSView()
    private let bar=BarState()
    private var atTop = false
    var locked:Bool { picked != nil || saving }
    var hasDraft: Bool { !draft.marks.isEmpty || editor != nil || saving }
    var isPractice: Bool { practice }
    var inspectControls=false
    private var controls=[CGRect]()
    private var native=[CGRect]()
    private var hover=PointSelection(at:.zero,groups:[],controls:[])
    private var inspection:Task<Void,Never>?
    private var probePoint:CGPoint?
    private var depth: Int?
    private var cursor = CGPoint.zero
    private var parentHint: DispatchWorkItem?
    private var showsParent = false
    private var draggingBox = false
    private var boxKey = false
    private var editor: MarkCard?
    private var preview:MarkCard?
    private var input: NSTextField?
    private var saving = false
    private var errorText: String?
    private var reveal: CGFloat = 1
    private var lastScroll = -1.0
    private(set) var picked: Pick?
    private(set) var fingerprint = ""
    var onClose: () -> Void = {}
    var capturesWindows=false
    var onWindowTarget: (CGPoint) -> Void = { _ in }
    var onSave: ([Mark],Finish) -> Void = { _,_ in }
    var onSignal: (String) -> Void = { _ in }
    var onTick: () -> Void = {}

    init(image: CGImage, size: CGSize, wheel: Bool, practice: Bool, pack:SignalPack?, profile:WheelProfile,
         packs:[String:SignalPack]=[:]) {
        original = image
        picture = NSImage(cgImage:image, size:size)
        self.wheel = wheel
        self.pack = pack
        var sources=packs
        if let pack { sources[pack.style.rawValue]=pack }
        self.packs=sources
        let style=pack?.style ?? .native
        let profile=profile.restored(for:style) ?? WheelProfile(style)
        self.profile = profile
        geometry = profile.geometry
        self.practice = practice
        super.init(frame:CGRect(origin:.zero,size:size))
    }
    required init?(coder:NSCoder) { fatalError() }

    func start(archive: Archive, windows: [WindowAnchor]) {
        anchors = windows
        setupBar()
        let image = original, size = bounds.size
        // Start visual hit testing without waiting for OCR or history lookup.
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let boxes=ControlBoxes.detect(image,size:size)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.controls=boxes
                if self.picked==nil && self.depth==nil {
                    self.updateHover(self.cursor)
                    self.needsDisplay=true
                }
            }
        }
        cursor = convert(window?.mouseLocationOutsideOfEventStream ?? .zero, from:nil)
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            guard self != nil else { return }
            let hash = Archive.fingerprint(image)
            let candidates = (try? Recognition.recognize(image, size:size)) ?? []
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.applyRecognition(candidates,history:[],fingerprint:hash)
                self.reloadMarks(archive)
                self.filing=self.taskHistory?.$destination.dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in
                    self?.reloadMarks(archive)
                }
            }
        }
    }
    private func reloadMarks(_ archive:Archive) {
        guard !practice else { return }
        let scope=taskHistory?.captureScope(),windows=anchors,size=bounds.size,hash=fingerprint,candidates=groups
        let folders=taskHistory?.captureFolders()
        let request=UUID()
        lookup=request
        history=[]; badgeCache=nil; needsDisplay=true
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            var restored=[Mark]()
            for (folder,first) in archive.recent(inScope:folders) {
                guard self != nil else { return }
                guard let group=try? archive.record(folder,first:first) else { continue }
                for i in group.marks.indices where scope?(group,i) != false {
                    let mark=group.marks[i]
                    if mark.screen==size && !hash.isEmpty && hash==mark.fingerprint {
                        restored.append(mark)
                    } else if let id=mark.windowID,windows.contains(where:{ $0.id==id }),
                              let found=mark.located(hash:hash,size:size,window:id,clusters:candidates),
                              WindowAnchor.at(found.point,in:windows)==id {
                        restored.append(found)
                    }
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self,self.lookup==request else { return }
                self.history=restored; self.badgeCache=nil; self.needsDisplay=true
            }
        }
    }
    func applyRecognition(_ candidates:[Cluster], history:[Mark], fingerprint:String) {
        self.fingerprint = fingerprint
        self.history = history
        badgeCache=nil
        groups = candidates
        if depth==nil && picked==nil { updateHover(cursor) }
        if picked == nil && !candidates.isEmpty { animateReveal() }
        needsDisplay = true
    }

    private func animateReveal() {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            reveal = 0.4
            DispatchQueue.main.asyncAfter(deadline:.now()+0.25) { [weak self] in
                self?.reveal = 1
                self?.needsDisplay = true
            }
            return
        }
        let start = ProcessInfo.processInfo.systemUptime
        reveal = 0
        let timer = Timer(timeInterval: 1.0/60, repeats: true) { [weak self] timer in
            guard let self, self.window != nil else { timer.invalidate(); return }
            let t = min(1, (ProcessInfo.processInfo.systemUptime-start)/0.55)
            self.reveal = t
            self.needsDisplay = true
            if t == 1 { timer.invalidate() }
        }
        RunLoop.main.add(timer, forMode:.common)
    }

    private func levels() -> [Target] { hover.levels }
    private func selectedIndex(in choices:[Target]) -> Int? {
        guard !choices.isEmpty else { return nil }
        return min(depth ?? hover.preferred,choices.count-1)
    }
    private func selected() -> Target? {
        let choices = levels()
        return selectedIndex(in:choices).map { choices[$0] }
    }
    private func scheduleParentHint() {
        parentHint?.cancel()
        showsParent = false
        guard !hover.levels.isEmpty, picked == nil else { return }
        let hint = DispatchWorkItem { [weak self] in
            guard let self, self.picked == nil else { return }
            self.showsParent = true
            self.needsDisplay = true
        }
        parentHint = hint
        DispatchQueue.main.asyncAfter(deadline:.now()+0.4, execute:hint)
    }
    private func updateHover(_ point: CGPoint) {
        // Never let late OCR or an AX reply replace a level the user scrolled to.
        if depth != nil,hypot(point.x-cursor.x,point.y-cursor.y)<=3 { return }
        if point != cursor || probePoint == nil {
            inspection?.cancel()
            probePoint=point
            native=[]
            if inspectControls,!practice,
               let target=WindowAnchor.probe(at:point,in:anchors,screen:bounds.size),
               let source=WindowAnchor.source(at:point,in:anchors,screen:bounds.size) {
                let size=bounds.size,blockers=source.fragment?.blockers ?? []
                inspection=Task { [weak self] in
                    do { try await Task.sleep(for:.milliseconds(65)) } catch { return }
                    let read=Task.detached(priority:.userInitiated) { SourceProbe.controlFrames(target) }
                    let frames=await withTaskCancellationHandler(operation:{ await read.value },onCancel:{ read.cancel() })
                    guard !Task.isCancelled,let self,self.window != nil,self.cursor==point,
                          self.depth==nil,self.picked==nil,!frames.isEmpty else { return }
                    self.native=target.localized(frames,at:point,screen:size,blockers:blockers)
                    self.updateHover(point)
                    self.needsDisplay=true
                }
            }
        }
        let previous=hover.levels.map(\.rect)
        cursor=point
        hover=PointSelection(at:point,groups:groups,controls:controls,native:native)
        if previous != hover.levels.map(\.rect) {
            depth=nil
            scheduleParentHint()
        }
    }
    override func mouseMoved(with e:NSEvent) {
        guard picked == nil else { return }
        let point=convert(e.locationInWindow,from:nil)
        if preview?.containsApproach(point)==true { return }
        updateHover(point)
        if let b=hitBadge(at:point),!b.saved {
            showPreview(b.index)
            preview?.approach(from:point)
        } else if preview?.index != draft.selection { hidePreview() }
        needsDisplay = true
    }
    override func scrollWheel(with e:NSEvent) {
        guard picked == nil, abs(e.scrollingDeltaY)>0, e.timestamp-lastScroll>0.13 else { return }
        let list = levels()
        guard let i = selectedIndex(in:list) else { return }
        depth = min(list.count-1,max(0,i+(e.scrollingDeltaY>0 ? 1 : -1)))
        scheduleParentHint()
        lastScroll = e.timestamp
        needsDisplay = true
    }

    private func outline(_ rect:CGRect, _ color:NSColor, _ width:CGFloat, fill:Bool=false) {
        let path = NSBezierPath(roundedRect:rect.insetBy(dx:-2,dy:-2), xRadius:4, yRadius:4)
        if fill { color.withAlphaComponent(0.12).setFill(); path.fill() }
        color.setStroke(); path.lineWidth = width; path.stroke()
    }
    private func pill(_ s:String, at p:CGPoint, color:NSColor=navy) {
        let a=NSAttributedString(string:s,attributes:[.font:NSFont.systemFont(ofSize:13,weight:.medium),.foregroundColor:NSColor.white])
        let width=a.size().width+24
        let box=CGRect(x:max(5,min(bounds.width-width-5,p.x-width/2)),y:max(5,min(bounds.height-35,p.y)),width:width,height:30)
        color.setFill()
        NSBezierPath(roundedRect:box,xRadius:15,yRadius:15).fill()
        a.draw(at:CGPoint(x:box.minX+12,y:box.midY-a.size().height/2))
    }
    override func draw(_ dirtyRect: NSRect) {
        picture.draw(in:bounds,from:.zero,operation:.copy,fraction:1,respectFlipped:true,hints:nil)
        if let pick = picked {
            drawMarks()
            outline(pick.target.rect,blue,2,fill:true)
            let dot = NSBezierPath(ovalIn:CGRect(x:pick.point.x-5,y:pick.point.y-5,width:10,height:10))
            navy.setFill(); dot.fill(); NSColor.white.setStroke(); dot.lineWidth=2; dot.stroke()
            if let errorText { pill(errorText, at:CGPoint(x:bounds.midX,y:bounds.height-70),color:red) }
            return
        }
        if reveal < 1 {
            let inset = 0.15 * pow(max(0,1-reveal/0.32),2)
            let alpha = 0.45 * min(1,(1-reveal)/0.6)
            for group in groups {
                let r = group.target.rect
                outline(r.insetBy(dx:r.width*inset,dy:r.height*inset),
                        blue.withAlphaComponent(alpha),1)
            }
        }
        if showsParent {
            let choices = levels()
            if let i = selectedIndex(in:choices), i > 0 {
                outline(choices[i-1].rect,blue.withAlphaComponent(0.25),1)
            }
        }
        if let target = selected() { outline(target.rect,blue,2,fill:true) }
        drawMarks()
        if let errorText { pill(errorText,at:CGPoint(x:bounds.midX,y:bounds.midY),color:red) }
        if preview==nil,let badge = hitBadge(at:cursor) {
            let item = badge.mark
            let instruction = item.intent?.displayInstruction ?? ""
            let note = item.note.isEmpty ? (instruction.isEmpty ? item.selected.displayText : instruction) : item.note
            let text = String(note.replacingOccurrences(of:"\n",with:" ").prefix(48))
            pill((badge.saved ? L("已保存  ·  ","Saved  ·  ") : L("单击选中 · 双击编辑  ·  ","Click to select · Double-click to edit  ·  ")) + text,
                 at:CGPoint(x:cursor.x,y:cursor.y > 64 ? cursor.y-54 : cursor.y+28))
        }
    }
    private struct Badge {
        let mark: Mark
        let index: Int
        let saved: Bool
        let artwork:RecordMark
        var frame:CGRect { artwork.badge }
    }
    private var badgeCache:[Badge]?
    private func badges() -> [Badge] {
        if let badgeCache { return badgeCache }
        var badges=[Badge](),layouts=[RecordMark]()
        for saved in [true,false] {
            for (i,mark) in (saved ? history : draft.marks).enumerated() {
                let artwork=RecordMark.placed(mark,index:i,within:bounds,previous:layouts,historical:saved)
                layouts.append(artwork)
                badges.append(Badge(mark:mark,index:i,saved:saved,artwork:artwork))
            }
        }
        badgeCache=badges
        return badges
    }
    private func hitBadge(at point:CGPoint)->Badge? {
        let all=badges()
        if let selected=draft.selection,let active=all.last(where:{
            !$0.saved && $0.index==selected && $0.frame.contains(point)
        }) { return active }
        if let badge=all.last(where:{ $0.frame.contains(point) }) { return badge }
        return all.last { !$0.saved && $0.mark.selected.rect.contains(point) }
    }
    private func drawMarks() {
        let all=badges()
        for badge in all where badge.saved || badge.index != draft.selection {
            badge.artwork.draw(badge.index,selected:nil)
        }
        if let index=draft.selection,let active=all.last(where:{ !$0.saved && $0.index==index }) {
            active.artwork.draw(index,selected:index)
        }
    }
    func setupBar() {
        guard let prefs else { return }
        let barView=FreezeBar(state:bar,prefs:prefs,history:taskHistory,practice:practice,capturesWindows:capturesWindows,
            close:{ [weak self] in self?.dismiss() },undo:{ [weak self] in self?.undoLast() },
            move:{ [weak self] in self?.moveBar() },finish:{ [weak self] in self?.save($0) })
        let width=min(taskHistory==nil ? 740 : 900,bounds.width-20)
        toolbar=NSHostingView(rootView:barView)
        toolbar.frame=CGRect(x:bounds.midX-width/2,y:bounds.height-86,width:width,height:64)
        addSubview(toolbar); refresh()
    }
    private func moveBar() {
        atTop.toggle()
        toolbar.setFrameOrigin(CGPoint(x:toolbar.frame.minX,y:atTop ? 36 : bounds.height-86))
        window?.makeFirstResponder(self)
    }
    private func refresh() {
        hidePreview()
        badgeCache=nil
        toolbar.isHidden = picked != nil
        bar.enabled = !draft.marks.isEmpty && !saving
        bar.canUndo = draft.canUndo && !saving
        let count = draft.marks.reduce(0) { $0+$1.count }
        if saving { bar.message=L("正在保存…","Saving…") }
        else if draft.marks.isEmpty {
            bar.message=wheel ? L("拖动打 Ping · 单击标注","Drag to ping · Click to mark") : L("单击标注 · 空格拖动框选","Click to mark · Space-drag to select")
        } else if let i = draft.selection {
            bar.message=L("直接打字批注 · #\(i+1) 已选","Type a note · #\(i+1) selected")
        } else {
            bar.message=L("\(draft.marks.count) 处 · \(count) 次","Marks \(draft.marks.count) · Pings \(count)")
        }
        needsDisplay = true
    }
    @objc func undoLast() {
        guard !saving, picked == nil else { return }
        draft.undo(); errorText=nil; refresh()
    }
    private func showWheel(_ pick:Pick,sizing:WheelSizing) {
        // A second gesture supersedes any wheel still fading out. Leave the Ping itself alone.
        for view in subviews where view is GlassWheel { view.removeFromSuperview() }
        let view=GlassWheel(pack:pack,profile:profile,look:appearanceChoice,
                            point:pick.point,screen:bounds.size,image:original,
                            glyph:prefs?.nativeGlyph ?? .classic,motion:prefs?.wheelMotion ?? .standard,
                            packs:packs,sizing:sizing)
        addSubview(view)
        liveWheel=view
        view.present()
    }
    override func mouseDown(with e:NSEvent) {
        guard !saving, picked == nil else { return }
        let point = convert(e.locationInWindow,from:nil)
        // Unhandled clicks in the hosting view can bubble up to the canvas.
        guard toolbar.isHidden || !toolbar.frame.contains(point) else { return }
        window?.makeFirstResponder(self)
        updateHover(point)
        errorText=nil
        let hit=selected()
        draggingBox=boxKey
        repeatSignal=wheel && !boxKey && e.modifierFlags.contains(.shift)
        wheelOpened=false
        wheelSizing=wheel && !draggingBox ? WheelSizing(style:geometry,screen:bounds.size,step:prefs?.wheelSizeStep) : nil
        let fallback = Target(rect:CGRect(x:point.x-10,y:point.y-10,width:20,height:20).intersection(bounds),text:"画面位置",kind:"位置")
        picked = Pick(target:boxKey ? fallback : (hit ?? fallback),context:boxKey ? "" : hover.context,
                      point:point,signal:"标注")
        refresh()
    }
    override func mouseDragged(with e:NSEvent) {
        guard var pick=picked, editor == nil else { return }
        let p = convert(e.locationInWindow,from:nil)
        let dx=p.x-pick.point.x, dy=p.y-pick.point.y
        if draggingBox {
            let r = CGRect(x:pick.point.x,y:pick.point.y,width:dx,height:dy).standardized.intersection(bounds)
            if r.width>3 && r.height>3 { pick.target = Target(rect:r,text:"手动框选",kind:"区域") }
        } else if let wheelSizing {
            if hypot(dx,dy) >= wheelSizing.openingDistance { wheelOpened = true }
            if wheelOpened {
                let next = wheelSizing.direction(from:pick.point,to:p).map { profile.order[$0] } ?? ""
                if !next.isEmpty && next != pick.signal { onTick() }
                pick.signal = next
                if liveWheel == nil && e.type != .leftMouseUp && e.type != .rightMouseUp {
                    showWheel(pick,sizing:wheelSizing)
                }
                liveWheel?.select(next)
                picked=pick
                return
            }
        }
        picked=pick
        needsDisplay=true
    }
    private func mark(_ pick:Pick,note:String = "") -> Mark {
        var value=Mark(date:Date(),screen:bounds.size,point:pick.point,selected:pick.target,
             context:pick.context,signal:pick.signal,note:note,fingerprint:fingerprint,
             windowID:WindowAnchor.at(pick.point,in:anchors),
             intent:pick.signal == "标注" ? nil : profile.intent(pick.signal))
        value.iconPNG=MarkIcon.snapshot(value,profile:profile,packs:packs,glyph:prefs?.nativeGlyph ?? .classic)
        return value
    }
    override func mouseUp(with e:NSEvent) {
        guard picked != nil, editor == nil else { return }
        mouseDragged(with:e)
        guard var pick=picked else { return }
        if wheelOpened || repeatSignal {
            if !wheelOpened { pick.signal=draft.lastSignal ?? profile.firstSignal ?? "" }
            if !pick.signal.isEmpty {
                onWindowTarget(pick.point)
                draft.add(mark(pick)); onSignal(pick.signal)
                pulse(pick)
            }
            resetSelection()
        } else if !draggingBox, let b=hitBadge(at:pick.point) {
            draft.select(b.saved ? nil : b.index)
            if b.saved || e.clickCount >= 2 {
                editMark(b.mark, index:b.saved ? nil : b.index)
            } else { resetSelection(); showPreview(b.index) }
        } else {
            onWindowTarget(pick.point)
            draft.add(mark(pick))
            resetSelection()
        }
    }
    private func pulse(_ pick:Pick) {
        guard prefs?.effects != false,let effect=profile.effect(pick.signal,packs:packs) else { return }
        let source=profile.icon(pick.signal,packs:packs)
        let view=PingFeedback(frame:CGRect(x:pick.point.x-60,y:pick.point.y-60,width:120,height:120))
        addSubview(view)
        view.play(source.signal,pack:source.pack,remove:true,glyph:prefs?.nativeGlyph ?? .classic,effect:effect)
    }
    // Control-click can arrive as a secondary click while the shortcut is held.
    override func rightMouseDown(with e:NSEvent) { if e.modifierFlags.contains(.control) { mouseDown(with:e) } }
    override func rightMouseDragged(with e:NSEvent) { mouseDragged(with:e) }
    override func rightMouseUp(with e:NSEvent) { mouseUp(with:e) }

    private func editMark(_ mark:Mark, index:Int?) {
        editIndex = index
        readingHistory = index == nil
        let pick = Pick(target:mark.selected, context:mark.context, point:mark.point, signal:mark.signal)
        picked = pick
        refresh()
        showEditor(pick, note:mark.note, summary:mark.summary)
    }
    private func hidePreview() {
        preview?.removeFromSuperview()
        preview=nil
    }
    private func showPreview(_ index:Int) {
        guard preview?.index != index,draft.marks.indices.contains(index),picked==nil,!saving else { return }
        hidePreview()
        let mark=draft.marks[index]
        let card=MarkCard(title:"#\(index+1)   "+mark.summary+"   "+mark.selected.displayText,
                          note:mark.note,index:index,edit:{ [weak self] in
            guard let self else { return }
            draft.select(index)
            editMark(mark,index:index)
        },remove:{ [weak self] in self?.deleteMark(index) },done:{ [weak self] in
            self?.draft.select(nil)
            self?.refresh()
        })
        let badge=badges().first { !$0.saved && $0.index==index }
        card.place(near:mark.point,avoiding:badge?.frame ?? mark.selected.rect,in:bounds)
        addSubview(card)
        preview=card
    }
    private func deleteMark(_ index:Int) {
        guard !saving else { return }
        draft.select(index)
        draft.removeSelected()
        resetSelection()
    }
    private func showEditor(_ pick:Pick,note:String = "",summary:String?=nil) {
        let index=editIndex
        let title=(index.map { "#\($0+1)   " } ?? "")+(summary ?? L("标注","Note"))+"   "+pick.target.displayText
        let field=readingHistory ? nil : NSTextField()
        let box=MarkCard(title:title,note:note,index:index,input:field,
                         remove:index.map { i in { [weak self] in self?.deleteMark(i) } },
                         cancel:readingHistory ? nil : { [weak self] in self?.dismiss() },
                         done:{ [weak self] in self?.applyNote() })
        let obstacle=badges().first { !$0.saved && $0.index==index }?.frame
        let fallback=CGRect(x:pick.point.x-14,y:pick.point.y<48 ? pick.point.y+18 : pick.point.y-46,width:36,height:26)
        box.place(near:pick.point,avoiding:obstacle ?? fallback,in:bounds)
        addSubview(box); editor=box; input=box.field
        if let field {
            field.delegate=self
            window?.makeFirstResponder(field)
            (field.currentEditor() as? NSTextView)?.setSelectedRange(NSRange(location:(note as NSString).length,length:0))
        }
        needsDisplay=true
    }
    func control(_ control:NSControl, textView:NSTextView, doCommandBy selector:Selector) -> Bool {
        guard !textView.hasMarkedText() else { return false }
        if selector == #selector(NSResponder.cancelOperation(_:)) { cancelLayer(); return true }
        if selector == #selector(NSResponder.insertNewline(_:)) { applyNote(); return true }
        return false
    }
    private func resetSelection() {
        window?.makeFirstResponder(self)
        editor?.removeFromSuperview(); editor=nil; input=nil
        editIndex=nil; readingHistory=false
        liveWheel?.dismiss(); liveWheel=nil
        wheelSizing=nil
        picked=nil; draggingBox=false; wheelOpened=false; repeatSignal=false; boxKey=false
        refresh()
    }
    @objc private func applyNote() {
        guard picked != nil, let input else { return }
        let note=String((input.currentEditor()?.string ?? input.stringValue).prefix(2000))
        if let i=editIndex { draft.edit(i,note:note) }
        resetSelection()
    }
    func handleShortcut(_ e:NSEvent)->Bool {
        guard picked==nil,let key=Shortcut.read(e,allowReturn:true),
              let i=prefs?.finishKeys.firstIndex(where:{$0.matches(key)}),
              let action=Finish(rawValue:i) else { return false }
        if !e.isARepeat { save(action) }
        return true
    }
    private func save(_ action:Finish) {
        guard !saving, picked == nil, !draft.marks.isEmpty else { return }
        saving=true; errorText=nil; refresh()
        onSave(draft.marks,action)
    }
    func failed(_ text:String) {
        saving=false; errorText=text; refresh()
    }
    @objc func dismiss() {
        if saving { return }
        if picked != nil { resetSelection() } else { onClose() }
    }
    func cancelLayer() {
        if !saving, picked == nil, preview != nil || draft.selection != nil { draft.select(nil); refresh() }
        else { dismiss() }
    }
    fileprivate var canReceiveNote:Bool { !locked && draft.selection != nil }
    private func noteEditor() -> NSTextView? {
        if canReceiveNote, let index=preview?.index ?? draft.selection {
            draft.select(index)
            editMark(draft.marks[index],index:index)
        }
        return input?.currentEditor() as? NSTextView
    }
    override func insertText(_ string:Any) {
        insertText(string,replacementRange:NSRange(location:NSNotFound,length:0))
    }
    override func keyDown(with e:NSEvent) {
        guard !e.isARepeat,!handleShortcut(e) else { return }
        if practice,wheel,!saving,editor==nil,!draggingBox,(picked != nil || draft.selection == nil),
           e.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty,
           let look=WheelAppearance(rawValue:e.charactersIgnoringModifiers?.uppercased() ?? "") {
            practiceLook=look
            liveWheel?.changeLook(look)
            refresh()
            return
        }
        switch e.keyCode {
        case 53: cancelLayer()
        case 49: boxKey=true
        case 36,76: if editor != nil { applyNote() }
        case 48: moveBar()
        case 51,117:
            if !saving, picked == nil, let index = preview?.index ?? draft.selection {
                deleteMark(index)
            }
        default:
            guard canReceiveNote,
                  e.modifierFlags.intersection([.command,.control,.function]).isEmpty,
                  let chars = e.charactersIgnoringModifiers, !chars.isEmpty,
                  !chars.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) ||
                      (0xF700...0xF8FF).contains($0.value) }) else { return }
            // Replay the physical event into AppKit's text input context, including dead keys and IME.
            noteEditor()?.keyDown(with:e)
        }
    }
    override func keyUp(with e:NSEvent) { if e.keyCode == 49 { boxKey = false } }
}

private final class BarState:ObservableObject {
    @Published var canUndo=false
    @Published var enabled=false
    @Published var message=""
}

private struct FreezeBar:View {
    @ObservedObject var state:BarState
    @ObservedObject var prefs:Preferences
    let history:HistoryList?
    let practice:Bool
    let capturesWindows:Bool
    let close:()->Void
    let undo:()->Void
    let move:()->Void
    let finish:(Finish)->Void
    var body:some View {
        HStack(spacing:12) {
            Button(action:close) { Image(systemName:"xmark").frame(width:26,height:30) }.help(L("退出定格  Esc","Exit freeze  Esc"))
            Divider().frame(height:20)
            VStack(alignment:.leading,spacing:2) {
                Text(state.message).font(.system(size:13,weight:.medium)).lineLimit(1)
                Text(practice ? L("练习画面 · ","Practice · ")+prefs.finishKeys[Finish.copy.rawValue].name+L(" 复制到剪贴板"," to copy") : (capturesWindows ? L("本机存整屏，窗口图可含被遮挡内容","Saved locally · Window images may include hidden areas.") : L("保存时在本机存整屏原图","The full screen is saved locally.")))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
                .help(L("选中编号后打字批注，⌫ 删除。Shift 单击重复上次信号。","Select a number and type to annotate. Press ⌫ to delete. Shift-click to repeat a ping. ")
                      + (practice ? L("练习中未选中编号时可按 C 或 D 比较外观。","In practice, deselect all marks and press C or D to compare styles.") : ""))
            Spacer(minLength:0)
            if let history { CaptureTaskPicker(history:history) }
            Button(action:undo) { Image(systemName:"arrow.uturn.backward").frame(width:24,height:30) }
                .help(L("撤销  ⌘Z","Undo  ⌘Z")).disabled(!state.canUndo)
            Button(action:move) { Image(systemName:"arrow.up.arrow.down").frame(width:24,height:30) }.help(L("移动工具栏  Tab","Move toolbar  Tab"))
            Divider().frame(height:20)
            HStack(spacing:0) {
                Button { finish(.copy) } label:{
                    Text(Finish.copy.title+"  "+prefs.finishKeys[Finish.copy.rawValue].name)
                        .font(.headline).padding(.horizontal,12).frame(height:32).contentShape(Rectangle())
                }
                Divider().frame(height:18)
                Menu {
                    Button(Finish.save.title+"     "+prefs.finishKeys[Finish.save.rawValue].name) { finish(.save) }
                } label:{ Image(systemName:"chevron.down") }.menuIndicator(.hidden).menuStyle(.borderlessButton).fixedSize().padding(.horizontal,9)
            }.background(Color.blue,in:RoundedRectangle(cornerRadius:10)).disabled(!state.enabled).opacity(state.enabled ? 1 : 0.55)
        }.buttonStyle(.plain).foregroundStyle(.white).padding(.horizontal,15).frame(height:52)
            .background(Color(red:0.055,green:0.105,blue:0.18).opacity(0.97),in:RoundedRectangle(cornerRadius:17))
            .overlay(RoundedRectangle(cornerRadius:17).stroke(.white.opacity(0.18))).shadow(radius:4,y:2)
            .padding(6).environment(\.colorScheme,.dark)
    }
}

// Accept text delivered by dictation and input methods before a field is visible.
// Once text arrives, AppKit's field editor owns the composition and selection.
extension FreezeView: NSTextInputClient {
    private var activeText: NSTextView? { input?.currentEditor() as? NSTextView }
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
        guard canReceiveNote,let i=preview?.index ?? draft.selection else { return NSRange(location:NSNotFound,length:0) }
        return NSRange(location:draft.marks[i].note.utf16.count,length:0)
    }
    func validAttributesForMarkedText()->[NSAttributedString.Key] { activeText?.validAttributesForMarkedText() ?? [] }
    func attributedSubstring(forProposedRange range:NSRange,actualRange:NSRangePointer?)->NSAttributedString? {
        activeText?.attributedSubstring(forProposedRange:range,actualRange:actualRange)
    }
    func firstRect(forCharacterRange range:NSRange,actualRange:NSRangePointer?)->NSRect {
        if let activeText { return activeText.firstRect(forCharacterRange:range,actualRange:actualRange) }
        guard let window,let i=preview?.index ?? draft.selection else { return .zero }
        return window.convertToScreen(convert(CGRect(origin:draft.marks[i].point,size:CGSize(width:1,height:18)),to:nil))
    }
    func characterIndex(for point:NSPoint)->Int { activeText?.characterIndex(for:point) ?? NSNotFound }
}
