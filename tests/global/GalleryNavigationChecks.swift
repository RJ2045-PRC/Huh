import AppKit
import SwiftUI

extension LibraryWindowDriver {
    func checkGallery(navigation: HistoryList, archive: Archive, profile: WheelProfile, manifestURL: URL, league: SignalStyle) throws {
        try renderPage("Home")
        click(252)
        precondition(navigation.filter == .favorites)
        click(347)
        try renderPage("Gallery")
        precondition(prefs.pane == .presets)
        prefs.audio=false
        settle()
        do {
            let before=prefs.library
            var paper=before.items[2]
            var layout=paper.profile(.native)
            layout.mix.sounds["?"] = .asset(SignalAsset(packID:"study",signal:"ask"))
            paper.profiles["native"]=layout
            prefs.library.save(paper,activate:false)
            precondition(prefs.missingPackIDs(for:paper)==["study"] && prefs.missingPackIDs(for:before.current).isEmpty)
            prefs.wheelStyle = .native
            settle()
            try renderPage("PackMismatch")
            prefs.library=before
            settle()
            layout.mix.sounds["?"] = .asset(SignalAsset(packID:"league",signal:"ask"))
            paper.profiles["native"]=layout
            let url=archive.directory.appendingPathComponent("preview.json")
            defer { try? FileManager.default.removeItem(at:url) }
            try prefs.exportPreset(paper,to:url)
            func openImport()->NSWindow {
                click(35,x:790,nativeTracking:true)
                settle()
                return window.attachedSheet!
            }
            func dropArea(in view:NSView)->PresetDropView? {
                if let target=view as? PresetDropView { return target }
                return view.subviews.lazy.compactMap { dropArea(in:$0) }.first
            }
            let first=openImport()
            let size=first.contentView!.bounds.size
            click(size.height-30,x:size.width-151,in:first,nativeTracking:true)
            settle()
            precondition(window.attachedSheet==nil && prefs.library.items==before.items)
            let board=NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            for confirm in [false,true] {
                let request=try prefs.prepareImport(from:url)
                let sheet=openImport()
                sheet.appearance=NSAppearance(named:confirm ? .aqua : .darkAqua)
                settle()
                try renderPage(confirm ? "ImportFilesLight" : "ImportFiles",sheet)
                let target=dropArea(in:sheet.contentView!)!
                precondition(target.bounds.width>400 && target.bounds.height>150 && target.registeredDraggedTypes.contains(.fileURL))
                let center=target.convert(NSPoint(x:target.bounds.midX,y:target.bounds.midY),to:sheet.contentView!.superview)
                precondition(sheet.contentView!.hitTest(center) === target)
                var choseFile=false
                let choose=target.choose
                target.choose={ choseFile=true }
                click(size.height/2,x:size.width/2,in:sheet,nativeTracking:true)
                precondition(choseFile)
                target.choose=choose
                func drop(_ urls:[URL])->Bool {
                    board.clearContents()
                    precondition(board.writeObjects(urls.map { $0 as NSURL }))
                    let accepted=target.accept(board)
                    settle()
                    return accepted
                }
                if !confirm {
                    target.highlight(true)
                    settle()
                    try renderPage("ImportTarget",sheet)
                    target.highlight(false)
                    let bad=url.deletingLastPathComponent().appendingPathComponent("invalid.json")
                    try Data("{}".utf8).write(to:bad)
                    defer { try? FileManager.default.removeItem(at:bad) }
                    precondition(!drop([url,bad]) && !drop([bad.deletingPathExtension()]) && !drop([bad]))
                    try renderPage("ImportRetry",sheet)
                    precondition(sheet.contentView!.bounds.size==size)
                    precondition(prefs.library.items==before.items && dropArea(in:sheet.contentView!) != nil)
                }
                precondition(drop([url]))
                settle()
                precondition(sheet.contentView!.bounds.width==624 && prefs.library.items==before.items)
                try renderPage(confirm ? "ImportPreviewLight" : "ImportPreview",sheet)
                let bounds=sheet.contentView!.bounds
                click(bounds.height-30,x:bounds.width-(confirm ? 58 : 136),in:sheet,nativeTracking:true)
                settle()
                precondition(window.attachedSheet==nil)
                precondition(prefs.library.active==before.active && prefs.library.items.starts(with:before.items))
                precondition(prefs.library.items.count==before.items.count+(confirm ? 1 : 0))
                if confirm {
                    let added=prefs.library.items.last!
                    precondition(added.name==request.suggestedName && added.profile(.native)==layout)
                    precondition(prefs.missingPackIDs(for:added)==["league"])
                }
            }
            prefs.library=before
            settle()
            print("Import sheet: gallery click, file URL pasteboard, multi-file and invalid rejection, retry, preview, cancel, confirm, duplicate name, missing pack and unchanged active preset OK")
        }
        if let external=ProcessInfo.processInfo.environment["HUH_LOL_ASSETS"] {
            let savedLibrary=prefs.library
            try prefs.connect(externalPack(external, manifestURL: manifestURL).location)
            prefs.wheelStyle = .native
            var game=WorkPreset(policy:HandoffPolicy(name:"八向"),styleID:"league")
            game.profiles["league"]=WheelProfile(league)
            prefs.library.save(game)
            settle()
            click(308,x:623)
            let sheet=window.attachedSheet!
            let paper=prefs.library.items[2]
            precondition(prefs.editingPreset?.id==paper.id && prefs.library.active==game.id)
            click(238,x:247,in:sheet) // Right direction
            click(455,x:445,in:sheet) // External "alert" in the common shelf
            settle()
            click(148,x:155,in:sheet)
            click(224,x:389,in:sheet) // Independent sound
            try renderPage("Sounds",sheet)
            click(455,x:522,in:sheet) // External "ask"
            click(305,x:389,in:sheet) // Effect
            try renderPage("Effects",sheet)
            click(455,x:148,in:sheet) // Ripple
            click(264,x:389,in:sheet)
            try renderPage("Templates",sheet)
            click(182,x:389,in:sheet)
            settle()
            RunLoop.main.run(until:Date().addingTimeInterval(0.6))
            try renderPage("MixedEditor",sheet)
            click(543,x:527,in:sheet)
            settle()
            let mixed=prefs.library.items[2].profile(.native)
            precondition(window.attachedSheet==nil && prefs.library.active==game.id)
            precondition(mixed.mix.icons["?"]==nil && mixed.mix.icons["!"]==SignalAsset(packID:"league",signal:"alert"),"Unexpected icon: \(mixed.mix.icons)")
            precondition(mixed.mix.sounds["?"] == .asset(SignalAsset(packID:"league",signal:"ask")),"Unexpected sound: \(mixed.mix.sounds)")
            precondition(mixed.mix.effects["?"] == .ripple && mixed.intent("?")==paper.profile(.native).intent("?"))
            try renderPage("MixedGallery")
            window.setContentSize(CGSize(width:865,height:590))
            settle()
            try renderPage("MixedNarrow")
            window.setContentSize(CGSize(width:1120,height:740))
            window.appearance=NSAppearance(named:.aqua)
            settle()
            try renderPage("MixedGalleryLight")
            click(308,x:623)
            let light=window.attachedSheet!
            try renderPage("MixedEditorLight",light)
            click(86,x:103,in:light,nativeTracking:true)
            try renderPage("EightEditor",light)
            click(543,x:450,in:light)
            settle()
            precondition(window.attachedSheet==nil && prefs.library.items[2].profile(.native)==mixed)
            window.appearance=nil
            prefs.library=savedLibrary
            prefs.disconnect("league")
            settle()
            print("Editor: real independent icon, sound, effect clicks, intent preserved, inactive save and dark/light previews OK")
        }
        let before=prefs.library.current
        click(166,x:743) // preview area
        precondition(prefs.library.active==prefs.library.items[1].id)
        click(251,x:338) // lower edge of the compact card
        precondition(prefs.library.current==before)
        click(104,x:706) // name
        precondition(prefs.library.active==prefs.library.items[1].id)
        click(192,x:611) // unused card space
        precondition(prefs.library.current==before)
        click(104,x:623)
        settle()
        let cancelled=window.attachedSheet!
        try renderPage("CancelEditor",cancelled)
        click(139,x:596,in:cancelled) // Remove the selected signal, then discard the edit.
        click(543,x:529,in:cancelled)
        settle()
        precondition(window.attachedSheet==nil && prefs.library.current==before)
        let inactive=prefs.library.items[1]
        click(104,x:1031)
        settle()
        let inactiveSheet=window.attachedSheet!
        precondition(prefs.library.current==before && prefs.editingPreset?.id==inactive.id)
        try renderPage("NativeEditor",inactiveSheet)
        click(139,x:596,in:inactiveSheet)
        try renderPage("NativeRemoved",inactiveSheet)
        click(544,x:527,in:inactiveSheet) // Save without activating.
        settle()
        precondition(window.attachedSheet==nil && prefs.library.current==before)
        precondition(prefs.library.items[1].profile(.native).active.count==inactive.profile(.native).active.count-1)
        prefs.library.save(inactive,activate:false)
        click(104,x:623)
        settle()
        let editorSheet=window.attachedSheet!
        try renderPage("Editor",editorSheet)
        click(240,x:246,in:editorSheet)
        click(543,x:588,in:editorSheet)
        settle()
        precondition(prefs.editingSignal=="alert")
        click(390)
        try renderPage("Intents")
        precondition(prefs.pane == .intents && prefs.editingSignal=="alert")
        checkPageTitle()
        let bindLeft=firstEdge(840..<910,y:238)
        click(238,x:900)
        precondition(prefs.profile.intent("alert").role == .target && prefs.profile.intent("ask").templateID==nil)
        precondition(abs(firstEdge(840..<910,y:238)-bindLeft)<=1,"Binding changed the button width")
        click(462)
        precondition(prefs.pane == .sound)
        checkPageTitle()
        try renderPage("Appearance")
        click(134,x:972)
        precondition(prefs.wheelAppearance == .radial && prefs.editingSignal=="alert" && prefs.backgroundMenuItem().state == .on)
        prefs.wheelStyle = .native
        precondition(prefs.editingSignal=="?")
        settle()
        click(354)
        try renderPage("轮盘预设")
        if ProcessInfo.processInfo.environment["HUH_TEST_PREVIEWS"] != nil {
            window.appearance=NSAppearance(named:.aqua)
            settle()
            try renderPage("浅色轮盘")
            window.appearance=nil
            settle()
        }
        click(426)
        precondition(prefs.pane == .packs)
        checkPageTitle()
        print("Personalization: aligned page titles and stable intent binding button OK")
        click(354)
        precondition(prefs.pane == .presets)
        prefs.wheelStyle=prefs.packs["study"]!.style
        precondition(prefs.editingSignal=="alert")
        prefs.updateProfile(profile)
        prefs.wheelAppearance = .floating
        prefs.audio=true
        print("Gallery: whole card hits, edit isolation, cancel, save only, activate, intent binding, C/D switching and pack navigation OK")
    }
}
