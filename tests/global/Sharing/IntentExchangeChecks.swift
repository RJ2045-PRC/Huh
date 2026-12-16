import AppKit

func checkIntentExchange(_ directory:URL)throws {
    let suite="huh.intent-exchange."+UUID().uuidString
    let store=UserDefaults(suiteName:suite)!
    let language=Language.interface
    let output=Language.outputChoice
    defer {
        store.removePersistentDomain(forName:suite)
        Language.setInterface(language)
        Language.setOutput(output)
    }
    store.set(Language.Interface.chinese.rawValue,forKey:Language.interfaceKey)
    store.set(try JSONEncoder().encode(Shortcut.finishDefaults[0]),forKey:"shortcut")
    let prefs=Preferences(defaults:store,legacyAssets:nil)
    let root=directory.appendingPathComponent("intent-exchange",isDirectory:true)
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:root) }
    let file=root.appendingPathComponent("intents.json")

    let name=String(repeating:"长",count:24)
    var value=SignalIntent(name,"核对数值与单位。",role:.check,link:true)
    value.surrounding=true
    value.image = .text
    let existing=IntentTemplate(value:value)
    let saved=prefs.templates+[existing]
    prefs.saveTemplates(saved)
    prefs.bind(existing,to:"?")
    let before=prefs.library.items
    let active=prefs.library.active
    let templateData=store.data(forKey:"intent.templates")

    try prefs.exportIntents([existing],to:file)
    let document=try JSONSerialization.jsonObject(with:Data(contentsOf:file)) as! [String:Any]
    precondition(Set(document.keys)==["format","version","intents"])
    precondition(document["format"] as? String=="huh.intents" && document["version"] as? Int==1)
    let exported=document["intents"] as! [[String:Any]]
    precondition(exported.count==1 && Set(exported[0].keys)==["name","instruction","role","link","surrounding","image"])
    precondition(exported[0]["role"] as? String=="check" && exported[0]["image"] as? String=="text")
    precondition(exported[0]["link"] as? Bool==true && exported[0]["surrounding"] as? Bool==true)
    try prefs.exportIntents(saved,to:file)
    let all=try prefs.prepareIntentImport(from:file)
    precondition(all.addedCount==0 && all.skippedCount==saved.count)
    try prefs.addImportedIntents(all)
    precondition(store.data(forKey:"intent.templates")==templateData)

    var collision=value
    collision.instruction="另一条要求。"
    let repeated=IntentTemplate(value:collision)
    let accent=IntentTemplate(value:SignalIntent("\u{20}Résumé\u{20}","Keep the punctuation.",role:.keep))
    let sameAccent=IntentTemplate(value:SignalIntent("RÉSUMÉ","Keep the punctuation.",role:.keep))
    try prefs.exportIntents([existing,repeated,repeated,accent,sameAccent],to:file)
    let preview=try prefs.prepareIntentImport(from:file)
    precondition(preview.addedCount==2 && preview.renamedCount==1 && preview.skippedCount==3)
    precondition(preview.rows.map(\.action)==[.skip,.rename,.skip,.add,.skip])
    precondition(preview.rows[1].value.name==String(name.prefix(20))+" (2)")
    precondition(preview.rows[3].value.name=="Résumé")
    precondition(prefs.templates==saved && store.data(forKey:"intent.templates")==templateData)
    // The user confirms the validated snapshot even if Finder replaces the source.
    try Data("changed".utf8).write(to:file)
    try prefs.addImportedIntents(preview)
    let unchanged=Array(prefs.templates.prefix(saved.count))
    let additions=Array(prefs.templates.dropFirst(saved.count))
    precondition(unchanged==saved && additions.map(\.value)==[preview.rows[1].value,preview.rows[3].value])
    precondition(additions[0].id != repeated.id && additions[0].value.templateID==nil)
    precondition(prefs.library.items==before && prefs.library.active==active && prefs.profile.intent("?")==existing.bound)
    precondition(Preferences(defaults:store,legacyAssets:nil).templates==prefs.templates)

    try prefs.exportIntents([repeated],to:file)
    let importedAgain=try prefs.prepareIntentImport(from:file)
    precondition(importedAgain.addedCount==0 && importedAgain.skippedCount==1)

    let later=IntentTemplate(value:SignalIntent("Later","A different instruction."))
    let another=IntentTemplate(value:SignalIntent("Later","First instruction."))
    try prefs.exportIntents([later],to:file)
    let stale=try prefs.prepareIntentImport(from:file)
    prefs.saveTemplates(prefs.templates+[another])
    let updatedData=store.data(forKey:"intent.templates")
    do {
        try prefs.addImportedIntents(stale)
        preconditionFailure("A stale import preview was accepted")
    } catch { precondition(store.data(forKey:"intent.templates")==updatedData) }
    let refreshed=prefs.refreshedIntentImport(stale)
    precondition(refreshed.rows[0].value.name=="Later (2)")

    func invalid(_ bytes:Data)throws {
        try bytes.write(to:file)
        do {
            _=try prefs.prepareIntentImport(from:file)
            preconditionFailure("An invalid intent document was accepted")
        } catch { precondition(store.data(forKey:"intent.templates")==updatedData) }
    }
    let versionOne="""
    {"format":"huh.intents","version":1,"intents":[{"name":"Valid","instruction":"","role":"note","link":false,"surrounding":false,"image":"automatic"}]}
    """
    try invalid(Data(versionOne.replacingOccurrences(of:"\"version\":1",with:"\"version\":2").utf8))
    try invalid(Data(versionOne.replacingOccurrences(of:"huh.intents",with:"huh.preset").utf8))
    try invalid(Data(versionOne.replacingOccurrences(of:"\"role\":\"note\"",with:"\"role\":\"unsupported\"").utf8))
    try invalid(Data(versionOne.replacingOccurrences(of:"\"link\":false",with:"\"link\":\"false\"").utf8))
    try invalid(Data(versionOne.replacingOccurrences(of:"\"link\":false,",with:"").utf8))
    try invalid(Data(versionOne.replacingOccurrences(of:"Valid",with:"  ").utf8))
    try invalid(Data(versionOne.replacingOccurrences(of:"Valid",with:String(repeating:"字",count:25)).utf8))
    try invalid(Data(versionOne.replacingOccurrences(of:"\"\"",with:"\""+String(repeating:"字",count:501)+"\"").utf8))
    try invalid(Data(repeating:32,count:1_048_577))

    try prefs.exportIntents([],to:file)
    let empty=try prefs.prepareIntentImport(from:file)
    precondition(empty.rows.isEmpty)
    for locale in ["en","zh-CN"] {
        for name in ["everyday","ui-design","coding","research","writing"] {
            let example=URL(fileURLWithPath:"examples/intents/\(locale)/\(name).json")
            let sample=try prefs.prepareIntentImport(from:example)
            precondition(sample.addedCount==4 && sample.skippedCount==0)
        }
    }

    Language.setOutput(.english)
    let english=IntentCreator.instructions(workflow:"Fixture workflow")
    precondition(english.contains("Create a JSON file") && english.contains("Fixture workflow") && english.contains("huh.intents"))

    // Use the exported template as an Agent's starting point. A user reviewing a
    // dashboard wants to distinguish percentage points from relative change.
    let auditName="Audit Rate Change"
    let auditInstruction="Calculate the percentage-point difference and the relative change. Use the earlier rate as the denominator."
    var customized=document
    var customizedRow=exported[0]
    customizedRow["name"]=auditName
    customizedRow["instruction"]=auditInstruction
    customizedRow["link"]=false
    customized["intents"]=[customizedRow]
    try JSONSerialization.data(withJSONObject:customized).write(to:file)
    let request=try prefs.prepareIntentImport(from:file)
    precondition(request.addedCount==1 && request.rows[0].value.name==auditName)
    try prefs.addImportedIntents(request)
    let audit=prefs.templates.last!
    prefs.bind(audit,to:"!")
    precondition(prefs.profile.intent("?")==existing.bound)

    let size=CGSize(width:600,height:400)
    let screen=sampleScreen(size)
    let window=FreezeWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
    let view=FreezeView(image:screen,size:size,wheel:true,practice:true,pack:nil,profile:prefs.profile)
    window.contentView=view
    let selected=Target(rect:CGRect(x:200,y:165,width:250,height:80),text:"Refund rate 3.8%, previous 3.3%")
    view.applyRecognition([Cluster(target:selected,lines:[])],history:[],fingerprint:"agent-test")
    func mouse(_ type:NSEvent.EventType,_ point:CGPoint)->NSEvent {
        NSEvent.mouseEvent(with:type,location:view.convert(point,to:nil),modifierFlags:[],timestamp:0,
                           windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
    }
    view.mouseDown(with:mouse(.leftMouseDown,CGPoint(x:270,y:200)))
    view.mouseUp(with:mouse(.leftMouseUp,CGPoint(x:345,y:200)))
    precondition(view.draft.marks.count==1 && view.draft.marks[0].intent==audit.bound)
    let archive=Archive(directory:root.appendingPathComponent("records"))
    let folder=try archive.save(view.draft.marks,image:screen)
    let marks=archive.read(folder,first:archive.recent()[0].1)
    precondition(marks.first?.intent==audit.bound)

    let board=NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let bridge=Bridge(store:store,prefs:prefs)
    bridge.includeOCR=true
    bridge.scope = .text
    precondition(bridge.copy(groups:[HistoryGroup(id:folder,marks:marks)],board:board))
    let copy=board.string(forType:.string)!
    precondition(copy.contains("[R1 Check·\"\(auditName)\"] \"\(auditInstruction)\""))
    precondition(copy.contains("Refund rate 3.8%, previous 3.3%"))
    print("Intent customization: exported JSON edited, previewed, imported, bound to !, captured in a Ping, archived and copied to an isolated pasteboard")

    Language.setOutput(.chinese)
    let chinese=IntentCreator.instructions(workflow:"核查文档")
    precondition(chinese.contains("意图库") && chinese.contains("核查文档") && chinese.contains("huh.intents"))
    print("Intent exchange: single and library JSON, validation, batch conflicts, untouched bindings, examples and bilingual Agent instructions OK")
}
