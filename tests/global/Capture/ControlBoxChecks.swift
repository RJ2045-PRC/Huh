import AppKit

func checkControlBoxes() {
    let screen=CGSize(width:520,height:300)
    let button=CGRect(x:26,y:84,width:160,height:36)
    let second=CGRect(x:201,y:84,width:128,height:36)
    let panel=CGRect(x:12,y:18,width:347,height:151)
    let ink=Target(rect:CGRect(x:82,y:91,width:48,height:21),text:"Apply")
    let line=Cluster(target:ink,lines:[Line(target:ink,words:[])])
    let point=CGPoint(x:100,y:100)
    for scale in [1,2] {
        let context=CGContext(data:nil,width:520*scale,height:300*scale,bitsPerComponent:8,bytesPerRow:0,
                              space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.scaleBy(x:CGFloat(scale),y:CGFloat(scale))
        context.translateBy(x:0,y:screen.height)
        context.scaleBy(x:1,y:-1)
        for dark in [true,false] {
            func fill(_ rect:CGRect,_ tone:CGFloat,_ radius:CGFloat) {
                context.setFillColor(gray:dark ? tone : 1-tone,alpha:1)
                context.addPath(CGPath(roundedRect:rect,cornerWidth:radius,cornerHeight:radius,transform:nil))
                context.fillPath()
            }
            fill(CGRect(origin:.zero,size:screen),0.08,0)
            fill(panel,0.18,8)
            fill(button,0.35,6)
            fill(second,0.49,6)
            fill(CGRect(x:20,y:205,width:190,height:1),0.9,0)
            let boxes=ControlBoxes.detect(context.makeImage()!,size:screen)
            let hit=PointSelection(at:point,groups:[line],controls:boxes)
            precondition(hit.target.map { ControlBoxes.near($0.rect,button) }==true && hit.target?.text=="Apply")
            precondition(hit.levels.contains { $0.rect==ink.rect } && hit.levels.contains { ControlBoxes.near($0.rect,panel) })
            precondition(!hit.levels.contains { $0.rect.intersects(second) && $0.rect.width<panel.width-4 })
            precondition(PointSelection(at:CGPoint(x:65,y:205),groups:[],controls:boxes).target==nil)
        }
    }
    let large=CGRect(x:0,y:0,width:300,height:700)
    precondition(PointSelection(at:point,groups:[],controls:[large]).target==nil)
    let labels=[100,126,152].map { y -> Cluster in
        let t=Target(rect:CGRect(x:80,y:y,width:55,height:16),text:"Test")
        return Cluster(target:t,lines:[Line(target:t,words:[])])
    }
    let row=CGRect(x:44,y:147,width:190,height:26)
    let check=CGRect(x:50,y:102,width:12,height:12)
    for y in [108,134,160] {
        let hit=PointSelection(at:CGPoint(x:90,y:y),groups:labels,controls:[row,check,large])
        precondition(hit.target?.rect.width==190)
    }
    precondition(PointSelection(at:CGPoint(x:54,y:107),groups:labels,controls:[row,check,large]).target!.rect.width<24)
    let numbered=Target(rect:labels[0].target.rect,text:"测试1",kind:FieldSelection.kind)
    var list=labels
    list[0].fields=[numbered]
    let checkColumn=[check,check.offsetBy(dx:0,dy:26),check.offsetBy(dx:0,dy:52)]
    let label=PointSelection(at:CGPoint(x:90,y:108),groups:list,controls:checkColumn+[row])
    precondition(label.target?.rect.width==190 && label.levels.contains { $0.kind==FieldSelection.kind })
    let small=button.insetBy(dx:6,dy:3)
    precondition(PointSelection(at:point,groups:[line],controls:[button],native:[small]).target?.rect==small)
    let field=Target(rect:ink.rect,text:"Rate 3.8%",kind:FieldSelection.kind)
    let paired=Cluster(target:ink,lines:line.lines,fields:[field])
    precondition(PointSelection(at:point,groups:[paired],controls:[button],native:[small]).target?.kind==FieldSelection.kind)
    let source=SourceTarget(pid:10,windowID:3,frame:CGRect(x:-520,y:-300,width:520,height:300),
                            point:CGPoint(x:-420,y:-200),title:nil)
    let global=button.offsetBy(dx:-520,dy:-300)
    precondition(source.localized([global],at:point,screen:screen,blockers:[])==[button])
    precondition(source.localized([global],at:point,screen:screen,blockers:[ink.rect]).isEmpty)
    print("Control boundaries: dark/light at 1x and 2x, parent, neighbouring control, OCR, field, occlusion and display offset OK")
}
