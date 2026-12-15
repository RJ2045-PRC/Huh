import AppKit

func checkPluginShare(_ group:HistoryGroup,root:URL)throws {
    let share=PluginShare(file:root.appendingPathComponent(".test-snapshot"))
    var item=Outgoing(groups:[group],limit:.regions,context:TaskContext([group],mode:.balanced))
    item.context.task="A+B & 你好 #1?=3.8%"
    item.override = .regions
    precondition(item.text.contains("regions.png"))
    let original=item.context.task
    item.copyMode = .plugin
    precondition(!item.text.contains(group.id.path) && !item.text.contains("1.7%"))
    precondition(item.context.blocks.first?.hasContext == true)
    let code=try item.share(using:share)
    let bytes=try Data(contentsOf:share.file)
    precondition(bytes.range(of:Data(original.utf8)) == nil)
    let snapshot=try share.read(code)
    precondition(snapshot.text == item.text && snapshot.images.count==1)
    let png=NSBitmapImageRep(data:snapshot.images[0])!
    precondition(png.pixelsWide < Int(group.first.screen.width))
    func call(_ code:String)->[String:Any] {
        let result=share.response(to:["jsonrpc":"2.0","id":1,"method":"tools/call",
                                     "params":["name":"read_huh","arguments":["code":code]]])!
        return result["result"] as! [String:Any]
    }
    let result=call(code)["content"] as! [[String:Any]]
    precondition(result.count==2 && result[0]["text"] as? String==item.text)
    precondition(result[1]["data"] as? String == snapshot.images.first?.base64EncodedString())
    precondition(call(UUID().uuidString)["isError"] as? Bool==true)
    precondition((try? share.read(code,now:Date().addingTimeInterval(601))) == nil)
    item.override = .text
    let next=try item.share(using:share)
    precondition(call(code)["isError"] as? Bool==true)
    let textOnly=try share.read(next)
    precondition(textOnly.images.isEmpty && textOnly.text==item.text)
    try share.revoke()
    precondition(call(next)["isError"] as? Bool==true)
    // Failed local export keeps the editor open without touching the clipboard or opening another app.
    let suite="huh.test."+UUID().uuidString
    let store=UserDefaults(suiteName:suite)!
    defer { store.removePersistentDomain(forName:suite) }
    let bridge=Bridge(store:store,share:share)
    let board=NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.setString("unrelated",forType:.string)
    let missing=HistoryGroup(id:root.appendingPathComponent("missing-"+UUID().uuidString),marks:group.marks)
    for mode in CopyMode.allCases {
        bridge.copyMode=mode
        bridge.prepare(group:missing)
        var failed=bridge.outgoing!
        failed.context.task=original
        failed.override = .regions
        precondition(!failed.illustrated.isEmpty)
        bridge.submit(failed,board:board)
        precondition(bridge.outgoing?.id == failed.id && bridge.outgoing?.context.task == original)
        precondition(board.string(forType:.string)=="unrelated")
        precondition(!bridge.notice.isEmpty && !bridge.queued(missing))
        bridge.outgoing=nil
    }

    bridge.copyMode = .standard
    bridge.prepare(group:group)
    var test=bridge.outgoing!
    test.context.task=original
    test.override = .regions
    bridge.submit(test,board:board)
    precondition(bridge.outgoing==nil && !bridge.queued(group))
    let regionURL=group.id.appendingPathComponent("regions.png")
    precondition(board.string(forType:.string)==test.text && test.text.contains(regionURL.path))
    precondition(NSImage(contentsOf:regionURL) != nil)
    var marks=group.marks
    marks[0].preset=HandoffPolicy(name:"日常使用",pictures:.regions)
    let source=HistoryGroup(id:group.id,marks:marks)
    precondition(bridge.copy(groups:[source],board:board))
    let direct=board.string(forType:.string)!
    precondition(direct.contains(regionURL.path) && !direct.contains("1.7%"))
    bridge.copyMode = .plugin
    for scope in [Scope.regions,.text] {
        bridge.scope=scope
        precondition(bridge.copy(groups:[source],board:board))
        let content=board.string(forType:.string)!
        precondition(content.contains("read_huh") && !content.contains(group.id.path) && !content.contains("退款率"))
        let token=content.components(separatedBy:" ").first { UUID(uuidString:$0) != nil }!
        let snapshot=try share.read(token)
        precondition(snapshot.images.count==(scope == .text ? 0 : 1))
        precondition(!snapshot.text.contains(group.id.path) && !snapshot.text.contains("1.7%"))
    }
    try share.revoke()
    print("Clipboard: direct paths, editable preview, failure preserves clipboard and edits OK")
    print("Plugin: isolated pasteboard, scoped snapshot, expiry, replacement, revocation and wrong-code rejection OK")
}
