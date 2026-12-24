import AppKit

// Both the live freeze and saved screenshots use view points for controls.
// Only the anchor follows the image transform.
final class MarkCard:NSView {
    let field:NSTextField
    let index:Int?
    private var entry:CGPoint?
    private var leftButton:NSButton?
    private var secondary:NSButton?
    private var primary:NSButton?
    private var actions=[()->Void]()

    init(title:String,note:String,index:Int?,input:NSTextField?=nil,
         edit:(()->Void)?=nil,remove:(()->Void)?=nil,cancel:(()->Void)?=nil,
         done:@escaping ()->Void) {
        self.index=index
        field=input ?? NSTextField(wrappingLabelWithString:"")
        super.init(frame:CGRect(x:0,y:0,width:344,height:150))
        wantsLayer=true
        layer?.cornerRadius=13
        layer?.masksToBounds=true
        let heading=NSTextField(labelWithString:title.replacingOccurrences(of:"\n",with:" "))
        heading.frame=CGRect(x:14,y:114,width:316,height:22)
        heading.font = .systemFont(ofSize:13,weight:.semibold)
        heading.lineBreakMode = .byTruncatingTail
        heading.toolTip=title
        addSubview(heading)
        field.frame=CGRect(x:14,y:49,width:316,height:60)
        field.font = .systemFont(ofSize:15)
        field.isEditable=input != nil
        field.isSelectable=true
        field.usesSingleLineMode=false
        field.cell?.wraps=true
        field.cell?.isScrollable=false
        field.placeholderString=L("写下批注，回车完成","Write a note. Return to finish.")
        if input==nil {
            field.maximumNumberOfLines=3
            field.lineBreakMode = .byTruncatingTail
            field.toolTip=note
            field.textColor=note.isEmpty ? .secondaryLabelColor : .labelColor
        }
        field.stringValue=input==nil && note.isEmpty ? L("未填写批注","No note yet") : note
        addSubview(field)
        func button(_ title:String,_ x:CGFloat,_ action:@escaping ()->Void)->NSButton {
            let button=NSButton(title:title,target:self,action:#selector(invoke(_:)))
            button.frame=CGRect(x:x,y:9,width:84,height:30)
            button.tag=actions.count
            actions.append(action)
            addSubview(button)
            return button
        }
        if let remove { leftButton=button(L("删除","Delete"),9,remove); leftButton?.contentTintColor = .systemRed }
        if let edit {
            secondary=button(L("关闭","Close"),162,done)
            primary=button(L("编辑","Edit"),249,edit); primary?.bezelColor = .controlAccentColor
        } else if let cancel {
            secondary=button(L("取消","Cancel"),162,cancel)
            primary=button(L("完成","Done"),249,done); primary?.bezelColor = .controlAccentColor
        } else { secondary=button(L("关闭","Close"),249,done) }
    }
    required init?(coder:NSCoder) { nil }
    override func draw(_ dirtyRect:NSRect) {
        // The screenshot can contain text directly behind the note.
        NSColor.windowBackgroundColor.withAlphaComponent(1).setFill()
        bounds.fill()
        NSColor.separatorColor.setStroke()
        NSBezierPath(roundedRect:bounds.insetBy(dx:0.5,dy:0.5),xRadius:13,yRadius:13).stroke()
    }
    @objc private func invoke(_ sender:NSButton) { actions[sender.tag]() }

    func place(near anchor:CGPoint,avoiding badge:CGRect,in bounds:CGRect) {
        let inset:CGFloat=8
        let x=min(max(inset,anchor.x-36),bounds.width-frame.width-inset)
        let below=max(anchor.y+20,badge.maxY+inset)
        let above=min(anchor.y-20,badge.minY-inset)-frame.height
        let bottom=bounds.height-frame.height-inset
        let y=below<=bottom ? below : above
        var origin=CGPoint(x:max(0,x),y:max(0,min(max(inset,y),bottom)))
        if above<inset && below>bottom {
            // A short viewport may only have room beside the point.
            let right=max(badge.maxX,anchor.x)+inset
            let left=min(badge.minX,anchor.x)-frame.width-inset
            if right+frame.width+inset<=bounds.width { origin.x=right }
            else if left>=inset { origin.x=left }
            else if anchor.x<bounds.midX { origin.x=max(0,bounds.width-frame.width-inset) }
            else { origin.x=inset }
        }
        setFrameOrigin(origin)
    }
    // Let the pointer cross the gap between the badge and the card without
    // dismissing it or activating a neighbouring mark underneath the card.
    func approach(from point:CGPoint) { entry=point }
    func containsApproach(_ point:CGPoint)->Bool {
        let box=frame.insetBy(dx:-5,dy:-5)
        if box.contains(point) { return true }
        guard let entry else { return false }
        let edge=entry.y<box.midY ? box.minY : box.maxY
        guard edge != entry.y else { return false }
        let t=(point.y-entry.y)/(edge-entry.y)
        guard (0...1).contains(t) else { return false }
        return point.x >= entry.x+(box.minX-entry.x)*t-6 && point.x <= entry.x+(box.maxX-entry.x)*t+6
    }
}
