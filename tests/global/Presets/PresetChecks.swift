import AppKit
import SwiftUI

func checkPresets(_ mark:Mark,folder:URL)throws {
    checkPresetClipboardDefaults(mark,folder:folder)
    try checkWheelMix(mark)
    let suite="huh.presets."+UUID().uuidString
    let store=UserDefaults(suiteName:suite)!
    defer { store.removePersistentDomain(forName:suite) }
    var original=WheelProfile(.native)
    original.move("?",to:2)
    original.set(SignalIntent("校对","保留全部数字。",role:.check),for:"?")
    original.save(.native,to:store)
    store.set("精简",forKey:"context.mode")
    let p=Preferences(defaults:store)
    let daily=p.library.current
    precondition(p.library.items.count==4 && p.profile==original && daily.policy.mode == .compact)
    let bridge=Bridge(store:store,prefs:p)
    let ui=p.library.items.first { $0.name=="UI 设计" }!
    p.library.select(ui.id)
    precondition(p.profile.intent("?").role == .target)
    var custom=ui.duplicate()
    precondition(!p.library.valid(custom))
    custom.policy.name=" 日常使用 "
    precondition(!p.library.valid(custom))
    custom.policy.name=" 我的界面 "
    custom.policy.guide="只讨论，不修改。"
    p.library.save(custom,activate:false)
    precondition(p.library.current==ui && Preferences(defaults:store).library.items.last?.name=="我的界面")
    p.library.save(custom)
    precondition(p.library.current.name=="我的界面")
    p.bind(p.templates[3],to:"?")
    precondition(p.profile.intent("?").role == .check && ui.profile(.native).intent("?").role == .target)
    let restored=Preferences(defaults:store)
    precondition(restored.library.active==custom.id && restored.profile==p.profile)
    let editor=NSHostingController(rootView:PresetEditor(prefs:p,value:custom))
    precondition(editor.view.fittingSize.width<=668 && editor.view.fittingSize.height<590)
    var m=mark
    m.preset=p.library.current.policy
    m.intent=p.profile.intent("?")
    let saved=try JSONDecoder().decode(Mark.self,from:JSONEncoder().encode(m))
    let group=HistoryGroup(id:folder,marks:[saved])
    p.library.remove(custom.id)
    precondition(p.library.active==daily.id && p.profile==original)
    bridge.scope = .text
    bridge.prepare(group:group)
    var draft=bridge.outgoing!
    precondition(draft.scope == .text && draft.text.contains("只讨论，不修改。"))
    precondition(draft.context.blocks[0].role == .check && saved.preset?.name=="我的界面")
    draft.context.blocks[0].mark.note="不要改 3.8%"
    precondition(draft.text.contains("不要改 3.8%") && group.first.note==mark.note)
    draft.context.changeIntent(ui.profile(.native).intent("?"),at:0)
    precondition(draft.context.blocks[0].role == .target && group.first.intent?.role == .check)
    draft.context.changeIntent(saved.intent!,at:0)
    draft.apply(ui.policy)
    precondition(draft.scope == .text && !draft.text.contains("只讨论，不修改。") && draft.context.blocks[0].role == .check)
    bridge.outgoing=nil
    bridge.prepare(groups:[group,HistoryGroup(id:folder,marks:[mark])])
    precondition(bridge.outgoing?.policy.name=="混合预设")
    var repeated=TaskContext([HistoryGroup(id:folder,marks:[saved,saved,saved])],mode:.balanced)
    let short=repeated.render(.text)
    repeated.expanded=true
    let full=repeated.render(.text)
    precondition(short.contains("共同意图") && short.contains("R3") && full.contains("R3 核查"))
    precondition(TaskContext.estimate(short)<TaskContext.estimate(full))
    print("Presets: migration, clone, independent wheel, restart, snapshots, mixed groups, per-review edits OK")
    print("Three checks, estimated text tokens \(TaskContext.estimate(full)) -> \(TaskContext.estimate(short))")

}

private func checkPresetClipboardDefaults(_ mark:Mark,folder:URL) {
    let suite="huh.fresh-clipboard."+UUID().uuidString
    let store=UserDefaults(suiteName:suite)!
    defer { store.removePersistentDomain(forName:suite) }
    let prefs=Preferences(defaults:store,resources:folder,legacyAssets:nil)
    let bridge=Bridge(store:store,prefs:prefs)
    let policy=prefs.library.current.policy
    precondition(policy.name=="日常使用" && policy.pictures == .window && bridge.scope == .window)
    for role in IntentRole.allCases {
        var example=mark
        example.preset=policy
        example.windowID="demo"
        example.windowRect=CGRect(origin:.zero,size:mark.screen)
        example.intent=SignalIntent(role.rawValue,"保留批注原文。",role:role)
        bridge.prepare(group:HistoryGroup(id:folder,marks:[example]))
        precondition(bridge.outgoing?.scope == .window)
        precondition(bridge.outgoing?.text.contains(folder.appendingPathComponent("window-1.png").path)==true)
        bridge.outgoing=nil
    }
}

private struct LegacyPresetLibrary:Codable {
    struct Preset:Codable {
        struct Profile:Codable {
            var order:[String]
            var overrides:[String:SignalIntent]
        }
        var id:UUID
        var policy:HandoffPolicy
        var styleID:String
        var profiles:[String:Profile]
    }
    var items:[Preset]
    var active:UUID
}

private func checkWheelMix(_ mark:Mark)throws {
    let suite="huh.wheel-mix."+UUID().uuidString
    let store=UserDefaults(suiteName:suite)!
    defer { store.removePersistentDomain(forName:suite) }
    let native=SignalStyle.native
    let originalID=UUID(), otherID=UUID()
    let legacyProfile=LegacyPresetLibrary.Preset.Profile(order:native.slots,overrides:[:])
    let legacy=LegacyPresetLibrary(items:[
        .init(id:originalID,policy:HandoffPolicy(name:"旧预设"),styleID:native.rawValue,profiles:[native.rawValue:legacyProfile]),
        .init(id:otherID,policy:HandoffPolicy(name:"另一套"),styleID:native.rawValue,profiles:[native.rawValue:legacyProfile])
    ],active:originalID)
    let encoder=JSONEncoder(), decoder=JSONDecoder()
    store.set(try encoder.encode(legacy),forKey:PresetLibrary.key)
    let prefs=Preferences(defaults:store,legacyAssets:nil)
    var preset=prefs.library.current
    precondition(preset.policy.pictures == .auto)
    var wheel=prefs.profile
    precondition(wheel.order==native.slots && preset.soundBank==nil && wheel.mix.icons.isEmpty)

    let sharedIcon=SignalAsset(packID:native.rawValue,signal:"?")
    let missing=SignalAsset(packID:"fixture-missing",signal:"external")
    let template=prefs.templates[3]
    let independent=SignalIntent("解释图表","解释坐标轴与趋势。",role:.question)
    wheel.mix.icons["!"]=sharedIcon
    wheel.mix.icons["✓"]=missing
    wheel.mix.sounds["!"] = .muted
    wheel.mix.sounds["✓"] = .asset(missing)
    wheel.mix.effects["?"] = .off
    wheel.mix.effects["!"] = .rise
    wheel.set(template.bound,for:"?")
    wheel.set(independent,for:"!")
    let questionIcon=wheel.icon("?",packs:[:])
    let alertIcon=wheel.icon("!",packs:[:])
    precondition(questionIcon.signal==alertIcon.signal && questionIcon.pack==nil && alertIcon.pack==nil)
    precondition(wheel.intent("?")==template.bound && wheel.intent("!")==independent)
    precondition(wheel.effect("?",packs:[:])==nil && wheel.effect("!",packs:[:]) == .rise)
    wheel.move("!",to:0)
    precondition(wheel.order==["!","?","✓","⚑"] && wheel.intent(wheel.order[0])==independent)
    precondition(wheel.icon(wheel.order[0],packs:[:]).signal=="?" && wheel.effect(wheel.order[0],packs:[:]) == .rise)
    guard case .muted?=wheel.mix.sounds[wheel.order[0]] else { preconditionFailure("The muted sound must move with its signal") }

    let four=wheel.order
    wheel.resize(8)
    wheel.move("★",to:3)
    wheel.mix.icons["★"]=sharedIcon
    wheel.mix.sounds["★"] = .original
    wheel.mix.effects["★"] = .off
    let diagonal=SignalIntent("旁注","保留这一条旁注。",role:.bookmark)
    wheel.set(diagonal,for:"★")
    let eight=wheel.order
    precondition(eight.count==8 && eight[3]=="★" && [0,2,4,6].map { eight[$0] }==four)
    wheel.resize(4)
    precondition(wheel.order==four)
    wheel.resize(8)
    precondition(wheel.order==eight && wheel.intent("★")==diagonal && wheel.mix.icons["★"]==sharedIcon)
    precondition(wheel.effect("★",packs:[:])==nil)
    guard case .original?=wheel.mix.sounds["★"] else { preconditionFailure("The diagonal must retain its original sound") }
    preset.profiles[native.rawValue]=wheel
    preset.soundBank="native"
    prefs.library.save(preset)

    var snapshot=mark
    snapshot.intent=wheel.intent("?")
    snapshot.preset=preset.policy
    let savedMark=try decoder.decode(Mark.self,from:encoder.encode(snapshot))
    let restarted=Preferences(defaults:store,legacyAssets:nil)
    precondition(restarted.library.current.soundBank=="native" && restarted.profile==wheel)
    let fallback=restarted.profile.icon("✓",packs:restarted.packs)
    precondition(fallback.signal=="✓" && fallback.pack==nil)
    precondition(restarted.missingPackIDs(for:restarted.library.current)==[missing.packID])

    let data=store.data(forKey:PresetLibrary.key)!
    let raw=try JSONSerialization.jsonObject(with:data) as! [String:Any]
    let first=(raw["items"] as! [[String:Any]])[0]
    let nativeJSON=(first["profiles"] as! [String:[String:Any]])[native.rawValue]!
    precondition(Set(raw.keys)==["items","active"] && Set(first.keys)==["id","policy","styleID","profiles"])
    precondition(Set(nativeJSON.keys)==["order","overrides"] && nativeJSON["order"] as? [String]==four)
    var rolledBack=try decoder.decode(LegacyPresetLibrary.self,from:data)
    rolledBack.items[0].policy.name="旧版重命名"
    rolledBack.active=otherID
    store.set(try encoder.encode(rolledBack),forKey:PresetLibrary.key)

    let upgraded=Preferences(defaults:store,legacyAssets:nil)
    precondition(upgraded.library.active==otherID && upgraded.profile.order==native.slots && upgraded.profile.mix.icons.isEmpty)
    precondition(upgraded.library.current.soundBank==nil && upgraded.missingPackIDs(for:upgraded.library.current).isEmpty)
    upgraded.library.select(originalID)
    precondition(upgraded.library.current.name=="旧版重命名" && upgraded.library.current.soundBank=="native" && upgraded.profile==wheel)
    var editedTemplates=upgraded.templates
    editedTemplates[3].value.instruction="重新核对误差与单位。"
    upgraded.saveTemplates(editedTemplates)
    precondition(upgraded.profile.intent("?")==editedTemplates[3].bound && upgraded.profile.intent("!")==independent)
    precondition(savedMark.intent==template.bound && savedMark.preset?.name=="旧预设")

    var copy=upgraded.library.current.duplicate()
    copy.policy.name="副本"
    upgraded.library.save(copy)
    precondition(upgraded.library.current.soundBank=="native" && upgraded.profile==copy.profile(native))
    copy.soundBank=WorkPreset.mute
    copy.profiles[native.rawValue]?.mix.icons["!"]=nil
    upgraded.library.save(copy)
    let afterCopy=Preferences(defaults:store,legacyAssets:nil)
    precondition(afterCopy.library.current.soundBank==WorkPreset.mute && afterCopy.profile.mix.icons["!"]==nil)
    afterCopy.library.remove(copy.id)
    let afterDelete=Preferences(defaults:store,legacyAssets:nil)
    precondition(!afterDelete.library.items.contains { $0.id==copy.id })
    afterDelete.library.select(originalID)
    precondition(afterDelete.library.current.soundBank=="native" && afterDelete.profile.mix.icons["!"]==sharedIcon)
    print("Wheel mix: shared glyph, independent intents, slot changes, legacy round trip, templates, snapshots, copy and missing assets OK")
}
