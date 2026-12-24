import AppKit
import ScreenCaptureKit
import SwiftUI

final class GlobalApp: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
    private let menu=NSMenu()
    private let prefs:Preferences
    private let archive:Archive
    private let bridge:Bridge
    private let history:HistoryList

    override init() {
        let test=ProcessInfo.processInfo.environment["HUH_TEST_DATA"].map { URL(fileURLWithPath:$0) }
        let defaults=test.flatMap { UserDefaults(suiteName:"local.huh.practice."+$0.lastPathComponent) } ?? .standard
        Language.load(defaults)
        prefs=Preferences(defaults:defaults)
        bridge=Bridge(store:defaults,prefs:prefs)
        history=HistoryList(store:defaults)
        archive=Archive(directory:test ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Huh Global"))
        super.init()
    }
    func configureDock() {
        NSApp.setActivationPolicy(prefs.quiet ? .accessory : .regular)
        NSApp.applicationIconImage=prefs.appIcon.image
        if home?.isVisible == true {
            NSApp.activate(ignoringOtherApps:true)
            home?.makeKeyAndOrderFront(nil)
        }
    }
    private func installMenu() {
        let bar=NSMenu(), appMenu=NSMenu(), edit=NSMenu(title:L("编辑","Edit"))
        bar.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu=appMenu
        bar.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu=edit
        appMenu.addItem(withTitle:L("标注库","Library"),action:#selector(showHome),keyEquivalent:"1").target=self
        appMenu.addItem(withTitle:L("设置…","Settings…"),action:#selector(showSettings),keyEquivalent:",").target=self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle:L("隐藏 Huh?","Hide Huh?"),action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        appMenu.addItem(withTitle:L("退出 Huh?","Quit Huh?"),action:#selector(quit),keyEquivalent:"q").target=self
        for (label,action,key) in [(L("撤销","Undo"),"undo:","z"),(L("重做","Redo"),"redo:","Z"),(L("剪切","Cut"),"cut:","x"),(L("复制","Copy"),"copy:","c"),(L("粘贴","Paste"),"paste:","v"),(L("全选","Select All"),"selectAll:","a")] {
            edit.addItem(withTitle:label,action:NSSelectorFromString(action),keyEquivalent:key)
        }
        edit.addItem(.separator())
        edit.addItem(withTitle:L("放大标注图","Enlarge image"),action:#selector(LibraryWindow.previewRecord(_:)),keyEquivalent:"o")
        edit.addItem(withTitle:L("移到废纸篓…","Move to Trash…"),action:#selector(LibraryWindow.trashRecords(_:)),keyEquivalent:"\u{8}")
        let window=NSMenu(title:L("窗口","Window"))
        bar.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu=window
        window.addItem(withTitle:L("最小化","Minimize"),action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        window.addItem(withTitle:L("缩放","Zoom"),action:#selector(NSWindow.performZoom(_:)),keyEquivalent:"")
        NSApp.windowsMenu=window
        NSApp.mainMenu=bar
        item.button?.setAccessibilityLabel(L("Huh? 全屏定格","Huh? Freeze Screen"))
        item.button?.toolTip=L("Huh? · 全屏定格","Huh? · Freeze Screen")
    }
    private var home: NSWindow?
    private var overlay: FreezeWindow?
    private var previous: NSRunningApplication?
    private var token: UUID?
    private var capturedPreset:WorkPreset?
    private var capturedTask:UUID?
    private let pins = ExitPins()
    private var anchors: [WindowAnchor] = []
    private var samples = SourceSamples()
    private var frozenAt = Date()
    private var snapshots = [String:Task<WindowSnapshot?,Never>]()
    private var hiddenWindows: [NSWindow]=[]
    private var captureTask: Task<Void,Never>?
    private var active: FreezeView? { overlay?.contentView as? FreezeView }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        prefs.onDockChange = { [weak self] in self?.configureDock() }
        let mark=NSImage(named:"MenuMark") ?? NSImage(systemSymbolName:"viewfinder",accessibilityDescription:L("Huh? 全屏定格","Huh? Freeze Screen"))
        mark?.size=NSSize(width:19,height:19); mark?.isTemplate=true
        item.button?.image=mark
        prefs.onLanguageChange = { [weak self] in
            self?.installMenu()
            self?.bridge.notice=""
        }
        menu.delegate=self; item.menu=menu
        prefs.hotkey.onChange = { [weak self] down in
            guard let self else { return }
            if self.prefs.recording {
                if down { self.prefs.stopRecording() }
                return
            }
            guard down else { return }
            self.begin(shortcut:true,practice:false)
        }
        if !prefs.quiet && !CommandLine.arguments.contains("--quiet") { showHome() }
        else { history.refresh(archive) }
    }

    func applicationShouldHandleReopen(_ sender:NSApplication, hasVisibleWindows flag:Bool) -> Bool {
        if overlay == nil { showHome() } else { resume() }
        return true
    }
    func applicationDidBecomeActive(_ notification:Notification) {
        if overlay == nil { prefs.granted=CGPreflightScreenCaptureAccess() }
    }
    func applicationDidResignActive(_ notification:Notification) {
        prefs.stopRecording()
        if let active, !active.hasDraft { finish(restore:false) }
    }
    func applicationDidChangeScreenParameters(_ notification:Notification) {
        pins.clear()
        if token != nil { finish() }
    }
    func windowWillClose(_ notification:Notification) { prefs.stopRecording() }
    func menuWillOpen(_ menu:NSMenu) {
        menu.removeAllItems()
        func add(_ label:String, _ action:Selector?=nil, _ value:Any?=nil) {
            let row=NSMenuItem(title:label,action:action,keyEquivalent:"")
            row.target=self; row.representedObject=value; menu.addItem(row)
        }

        if token != nil {
            add(L("继续标注","Resume marking"),#selector(resume))
            add(L("取消本次标注","Discard freeze"),#selector(cancelDraft))
            return
        }
        add(L("立即定格     ","Freeze now     ")+(prefs.hotkey.current?.name ?? L("未绑定","Unassigned")),#selector(capture))
        menu.addItem(.separator())
        add(L("轮盘预设 · ","Wheel presets · ")+prefs.library.current.displayName)
        let presets=NSMenu()
        for entry in prefs.library.items {
            let option=NSMenuItem(title:entry.displayName,action:#selector(usePreset(_:)),keyEquivalent:"")
            option.target=self; option.representedObject=entry.id.uuidString
            option.state=entry.id==prefs.library.active ? .on : .off
            presets.addItem(option)
        }
        presets.addItem(.separator())
        presets.addItem(withTitle:L("新建预设…","New preset…"),action:#selector(newPreset),keyEquivalent:"").target=self
        presets.addItem(withTitle:L("我的轮盘…","My wheels…"),action:#selector(managePresets),keyEquivalent:"").target=self
        menu.items.last?.submenu=presets
        menu.addItem(prefs.backgroundMenuItem())
        add(L("稍后处理   \(history.groups.filter(bridge.queued).count) 组","Later   \(history.groups.filter(bridge.queued).count)"),#selector(showPending))
        add(L("标注库…","Library…"),#selector(showHome))
        menu.addItem(.separator())
        add(L("设置…","Settings…"),#selector(showSettings))
        menu.items.last?.keyEquivalent=","
        add(L("退出 Huh?","Quit Huh?"),#selector(quit))
    }
    @objc private func usePreset(_ sender:NSMenuItem) {
        guard token==nil,home?.attachedSheet==nil,let key=sender.representedObject as? String,let id=UUID(uuidString:key) else { NSSound.beep(); return }
        prefs.library.select(id)
    }
    @objc private func managePresets() {
        guard token==nil,home?.attachedSheet==nil else { NSSound.beep(); return }
        showHome()
        prefs.pane = .presets
    }
    @objc private func newPreset() {
        guard token==nil,home?.attachedSheet==nil else { NSSound.beep(); return }
        managePresets()
        prefs.editingPreset=prefs.library.current.duplicate()
    }
    @objc private func showPending() { showHome(); history.filter = .pending; history.query="" }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func resume() {
        NSApp.activate(ignoringOtherApps:true)
        overlay?.makeKeyAndOrderFront(nil)
    }
    @objc private func cancelDraft() { active?.dismiss() }
    @objc private func showHome() {
        if overlay != nil { resume(); return }
        if home?.attachedSheet == nil { prefs.pane=nil }
        if home?.isMiniaturized == true { home?.deminiaturize(nil) }
        if home == nil {
            let view=HomeView(prefs:prefs,history:history,bridge:bridge,capture:capture,practice:practice,records:records)
            let w=LibraryWindow(contentViewController:NSHostingController(rootView:view))
            w.initialFirstResponder=w.contentView
            w.title="Huh?"; w.titleVisibility = .hidden; w.titlebarAppearsTransparent=true
            w.styleMask=[.titled,.closable,.miniaturizable,.resizable]
            w.isReleasedWhenClosed=false; w.delegate=self
            let screen=NSScreen.main?.visibleFrame.size ?? CGSize(width:1120,height:800)
            w.setContentSize(NSSize(width:min(1120,screen.width-38),height:min(740,screen.height-66))); w.center()
            home=w
        }
        history.refresh(archive)
        prefs.granted=CGPreflightScreenCaptureAccess()
        NSApp.activate(ignoringOtherApps:true)
        home?.makeKeyAndOrderFront(nil)
    }
    @objc private func showSettings() {
        showHome()
        prefs.pane = prefs.issue.isEmpty ? .general : .privacy
    }
    @objc private func practice() { begin(shortcut:false,practice:true) }
    @objc private func capture() { begin(shortcut:false,practice:false) }

    private func begin(shortcut:Bool, practice:Bool) {
        if overlay != nil { resume(); return }
        if let sheet=home?.attachedSheet {
            NSApp.activate(ignoringOtherApps:true)
            sheet.makeKeyAndOrderFront(nil)
            return
        }
        guard token==nil, let screen=NSScreen.screens.first(where:{ $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        prefs.stopRecording(); prefs.issue=""
        guard practice || CGPreflightScreenCaptureAccess() else {
            prefs.issue=L("请先为 Huh? 开启屏幕录制权限。授权后若仍未生效，请退出并重新打开。","Allow Screen Recording for Huh?. If necessary, quit and reopen the app.")
            showSettings()
            return
        }
        let id=UUID()
        pins.clear(); anchors=[]
        token=id
        capturedPreset=prefs.library.current
        previous=NSWorkspace.shared.frontmostApplication
        if !shortcut {
            hiddenWindows=NSApp.orderedWindows.filter { w in
                w.isVisible && w === home
            }
            for window in hiddenWindows { window.orderOut(nil) }
        }
        if practice {
            present(sampleScreen(screen.frame.size,wheel:prefs.wheelActive), on:screen, practice:true)
            return
        }
        guard let number=screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            fail(L("无法定位当前显示器","Cannot locate the current display")); return
        }
        let rect=CGDisplayBounds(number.uint32Value)
        let delay = !shortcut
        captureTask=Task { @MainActor [weak self] in
            do {
                if delay { try await Task.sleep(nanoseconds:220_000_000) }
                guard self?.token==id else { return }
                let before=WindowAnchor.visible(on:screen)
                let image=try await SCScreenshotManager.captureImage(in:rect)
                guard self?.token==id else { return }
                self?.anchors=WindowAnchor.verified(before,WindowAnchor.visible(on:screen))
                self?.present(image,on:screen,practice:false)
            } catch {
                guard self?.token==id else { return }
                self?.fail(L("无法定格屏幕 · ","Cannot freeze screen · ")+error.localizedDescription)
            }
        }
    }

    private func fail(_ message:String) {
        finish(restore:false)
        prefs.issue=message
        showSettings()
    }
    private func present(_ image:CGImage, on screen:NSScreen, practice:Bool) {
        frozenAt=Date()
        let w=FreezeWindow(contentRect:screen.frame,styleMask:.borderless,backing:.buffered,defer:false)
        w.isReleasedWhenClosed=false
        w.level = .screenSaver; w.hasShadow=false; w.hidesOnDeactivate=true
        w.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        w.acceptsMouseMovedEvents=true
        w.title=practice ? L("Huh? · 练习定格","Huh? · Practice") : L("Huh? · 已定格","Huh? · Frozen")
        let view=FreezeView(image:image,size:screen.frame.size,wheel:prefs.wheelActive,practice:practice,
                            pack:prefs.pack,profile:prefs.profile,packs:prefs.packs)
        view.onClose = { [weak self] in self?.finish() }
        view.onSignal = { [weak self] signal in self?.prefs.playSignal(signal) }
        view.onTick = { [weak self] in self?.prefs.tick() }
        view.prefs=prefs
        if !practice {
            view.taskHistory=history
            view.inspectControls=bridge.recordSources && AXIsProcessTrusted()
        }
        if !practice, let number=screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            let display=CGDisplayBounds(number.uint32Value)
            let windowImages=(capturedPreset?.policy.pictures.choice(limit:bridge.scope) ?? bridge.scope) == .window
            view.capturesWindows=windowImages
            view.onWindowTarget = { [weak self] point in
                guard let self else { return }
                if self.bridge.recordSources,
                   let target=WindowAnchor.probe(at:point,in:self.anchors,screen:display.size) {
                    self.samples.request(point) { target.read() }
                }
                if windowImages { self.prepareWindow(at:point,display:display,frozen:image) }
            }
        }
        view.onSave = { [weak self] marks,action in
            guard let self else { return }
            capturedTask=history.captureDestination(practice:practice,pane:prefs.pane)
            save(marks,action:action)
        }
        w.contentView=view
        overlay=w
        NSApp.activate(ignoringOtherApps:true)
        w.makeKeyAndOrderFront(nil)
        w.makeFirstResponder(view)
        view.start(archive:archive,windows:anchors)
    }
    private func prepareWindow(at point:CGPoint,display:CGRect,frozen:CGImage) {
        // Only a window-scoped capture may read behind another application.
        guard let source=WindowAnchor.source(at:point,in:anchors,screen:display.size),
              let fragment=source.fragment, snapshots[source.id] == nil else { return }
        let frame=fragment.frame.offsetBy(dx:display.minX,dy:display.minY)
        let scale=CGFloat(frozen.width)/display.width
        snapshots[source.id]=Task.detached(priority:.userInitiated) {
            guard let image=await SingleWindowCapture.image(id:source.id,frame:frame,scale:scale),
                  !Task.isCancelled else { return nil }
            return WindowSnapshot(window:image,frozen:frozen,screen:display.size,fragment:fragment)
        }
    }
    private func save(_ marks:[Mark],action:Finish) {
        guard let view=active, let id=token else { return }
        let image=view.original, hash=view.fingerprint, store=archive
        let preset=capturedPreset
        let practice=view.isPractice
        let windows=anchors
        let screen = practice ? nil : overlay?.screen
        let pending=snapshots
        let probes=samples, capturedAt=frozenAt
        let work=Task.detached(priority:.userInitiated) {
            let fingerprint = hash.isEmpty ? Archive.fingerprint(image) : hash
            let observed=probes.ready()
            let batch = marks.map { item in
                var mark = item
                mark.fingerprint = fingerprint
                let source=WindowAnchor.source(at:item.point,in:windows,screen:item.screen)
                mark.windowID=practice ? "practice" : source?.id
                mark.sourceApp=practice ? "练习" : source?.app
                mark.sourceAppVerified=practice || source?.app != nil
                mark.captureID=id
                mark.markID=UUID()
                mark.capturedAt=capturedAt
                mark.source=source == nil || practice ? nil : observed[item.point]
                mark.windowRect=practice ? CGRect(origin:.zero,size:item.screen) : source?.rect
                mark.windowFragment=source?.fragment
                mark.preset=preset?.policy
                mark.presetID=preset?.id
                return mark
            }
            var sources=[Int:Data]()
            for (key,task) in pending {
                let members=batch.indices.filter { batch[$0].windowID==key && batch[$0].windowFragment != nil }
                guard let first=members.first,let shot=await task.value,
                      members.allSatisfy({ i in
                          shot.agrees(at:batch[i].point) && (batch[i].repeats ?? []).allSatisfy { shot.agrees(at:$0.point) }
                      }) else { continue }
                sources[first+1]=shot.png
            }
            let saved=Result { try store.save(batch,image:image,windows:sources) }
            return (batch,saved)
        }
        Task { @MainActor [weak self] in
            let (batch,saved)=await work.value
            guard let self,self.token==id else { return }
            switch saved {
            case .success(let folder):
                self.prefs.saved()
                self.history.didSave(folder,task:self.capturedTask)
                let group=HistoryGroup(id:folder,marks:batch,frozenImage:image)
                let copied=action == .save || self.bridge.copy(groups:[group])
                if action == .save { self.bridge.notice=L("已保存到标注库。","Saved to the library.") }
                self.finish(restore:copied)
                if practice || !copied {
                    self.history.query=""; self.history.filter = .all
                }
                if !copied {
                    self.bridge.notice=L("记录已保存，可在标注库重试。","Record saved. Retry in the library. ")+self.bridge.notice
                    self.showHome()
                } else {
                    self.history.refresh(store)
                    if let screen,self.prefs.pins { self.pins.show(batch,on:screen) }
                }
            case .failure(let error): self.active?.failed(L("保存失败 · ","Save failed · ")+error.localizedDescription)
            }
        }
    }
    private func finish(restore:Bool=true) {
        guard token != nil else { return }
        token=nil; capturedPreset=nil; capturedTask=nil; anchors=[]
        samples.cancel(); samples=SourceSamples()
        for task in snapshots.values { task.cancel() }
        snapshots.removeAll()
        captureTask?.cancel(); captureTask=nil
        overlay?.orderOut(nil); overlay=nil
        for window in hiddenWindows.reversed() { window.orderFront(nil) }
        if restore {
            if let first=hiddenWindows.first { first.makeKeyAndOrderFront(nil) }
            else if let previous, previous.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                previous.activate(options:[])
            }
        }
        previous=nil; hiddenWindows=[]
    }
    @objc private func records() {
        do {
            try FileManager.default.createDirectory(at:archive.directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            NSWorkspace.shared.open(archive.directory)
        } catch { prefs.issue=error.localizedDescription; showSettings() }
    }
}

Language.load(.standard)
// None of these entry points create windows, install shortcuts or request permissions.
if CommandLine.arguments.dropFirst().first == "--mcp" {
    PluginShare.local.serve()
    exit(0)
}
if CommandLine.arguments.dropFirst().first == "--export-codex-plugin" {
    guard CommandLine.arguments.count == 3,let exe=Bundle.main.executableURL else { exit(2) }
    do {
        print(try PluginShare.exportPlugin(to:URL(fileURLWithPath:CommandLine.arguments[2]),executable:exe).path)
        exit(0)
    } catch { print(error.localizedDescription); exit(1) }
}
// Read-only post-install verification. Do not trigger a TCC prompt or start a second UI.
if CommandLine.arguments.contains("--check-screen-access") {
    let granted=CGPreflightScreenCaptureAccess()
    print(granted ? "Screen capture: granted" : "Screen capture: unavailable")
    exit(granted ? 0 : 1)
}

let app=NSApplication.shared
let delegate=GlobalApp()
delegate.configureDock()
app.delegate=delegate
app.run()
