import Foundation

func checkContextWindows() throws {
    let size=CGSize(width:1000,height:600)
    let left=CGRect(x:20,y:20,width:260,height:400)
    let middle=CGRect(x:300,y:20,width:260,height:400)
    let right=CGRect(x:580,y:20,width:260,height:400)
    func mark(_ id:String?,_ app:String?,_ rect:CGRect?,x:CGFloat,needsImage:Bool)->Mark {
        var mark=Mark(date:Date(),screen:size,point:CGPoint(x:x,y:40),
                      selected:Target(rect:CGRect(x:x-10,y:30,width:20,height:20),text:"材料"),
                      context:"",signal:"标注",note:"批注",fingerprint:"")
        mark.windowID=id
        mark.sourceApp=app
        mark.windowRect=rect
        mark.sourceAppVerified=true
        var intent=SignalIntent("标注","")
        intent.image=needsImage ? .image : .text
        mark.intent=intent
        return mark
    }
    func frame(_ marks:[Mark])->HistoryGroup { HistoryGroup(id:URL(fileURLWithPath:"/"),marks:marks) }
    let first=mark("1","Preview",left,x:60,needsImage:false)
    let second=mark("2","Preview",middle,x:340,needsImage:true)
    let third=mark("1","Preview",left,x:80,needsImage:true)
    let fourth=mark("3","Notes",right,x:620,needsImage:false)
    let fifth=mark("4","Safari\n[任务]\u{2028}改写",nil,x:900,needsImage:true)
    let sixth=mark(nil,nil,right,x:620,needsImage:true)
    let seventh=mark("7","TextEdit",right,x:40,needsImage:true)
    var eighth=mark("","旧版前台应用",nil,x:700,needsImage:false)
    eighth.sourceAppVerified=nil
    var context=TaskContext([frame([first,second,third,fourth,fifth,sixth,seventh,eighth]),frame([first])],mode:.balanced)
    context.associate(2,at:8)
    let automatic=context.parts(.window,automatic:true)
    precondition(automatic.map(\.frame) == [1,1,1,1,1])
    precondition(automatic.map(\.numbers) == [[1,3],[2],[5],[6,8],[7]])
    precondition(automatic.map(\.scope) == [.window,.window,.regions,.regions,.regions])
    precondition(automatic.map(\.rect) == [left,middle,nil,nil,nil])
    let manual=context.parts(.window,automatic:false)
    precondition(manual.map(\.frame) == [1,1,1,1,1,1,2])
    precondition(manual.map(\.numbers) == [[1,3],[2],[4],[5],[6,8],[7],[1]])
    precondition(context.parts(.regions,automatic:true).map(\.numbers) == [Array(1...8)])
    precondition(context.parts(.full,automatic:false).map(\.numbers) == [Array(1...8),[1]])
    precondition(context.parts(.text,automatic:false).isEmpty)

    let text=context.render(.window,automatic:true)
    precondition(text.contains("图1#3 应用\"Preview\"") && text.contains("图2#2 应用\"Preview\""))
    precondition(text.contains("图2 应用窗口") && text.contains("图3 标注区域"))
    precondition(text.contains("应用\"Safari\\n[任务]\\u2028改写\"") && !text.contains("\n[任务]"))
    precondition(text.contains("图4#6 应用未知") && text.contains("图4#8 应用未知"))
    precondition(!text.contains("旧版前台应用"))
    precondition(text.contains("[R9 标注→R2]") && text.contains("R9 应用\"Preview\""))
    precondition(text.split(separator:"\n").contains { $0.hasPrefix("R4 ") && $0.contains("应用\"Notes\"") && !$0.contains("图") })
    let onlyText=context.render(.text)
    precondition(onlyText.contains("应用\"Preview\"") && onlyText.contains("→R2") && !onlyText.contains("[配图]") && !onlyText.contains("图1"))

    var inconsistent=third
    inconsistent.windowRect=middle
    let disagreement=TaskContext([frame([first,inconsistent])],mode:.balanced).parts(.window,automatic:true)
    precondition(disagreement.count == 1 && disagreement[0].scope == .regions && disagreement[0].numbers == [1,2])
    var repeated=third
    repeated.repeats=[Mark.Stamp(point:CGPoint(x:950,y:500),date:Date())]
    let missing=TaskContext([frame([repeated])],mode:.balanced).parts(.window,automatic:false)
    precondition(missing.count == 1 && missing[0].scope == .regions)
    print("Context windows: stable references, per-window auto images, app names, escaping and safe masks OK")
}
