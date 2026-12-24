import Foundation

// Merge geometry only at the pointer. Preserve OCR's field/word hierarchy and
// keep a geometry-only target distinct from text that actually appeared in OCR.
struct PointSelection {
    let levels:[Target]
    let preferred:Int
    let context:String
    var target:Target? { levels.indices.contains(preferred) ? levels[preferred] : nil }

    init(at point:CGPoint,groups:[Cluster],controls:[CGRect],native:[CGRect]=[]) {
        let matches=groups.filter { $0.target.rect.insetBy(dx:-2,dy:-2).contains(point) }
        let text=matches.first { !$0.lines.isEmpty && !$0.levels(at:point).isEmpty }
        var choices=text?.levels(at:point) ?? []
        let primary=text.map { choices[$0.defaultIndex(in:choices)] }
        context=text?.target.text ?? ""
        func area(_ r:CGRect)->CGFloat { r.width*r.height }
        let visual=controls.filter { $0.contains(point) }.sorted { area($0)<area($1) }
        var checkboxRow=false
        let rows=VisualLayout.rows(at:point,groups:groups,controls:controls,checkboxRow:&checkboxRow)
        let icons=visual.filter { $0.width<=26 && $0.height<=26 }
        let buttons=icons.map { box -> CGRect in
            let side=max(18,max(box.width,box.height)+4)
            return CGRect(x:box.midX-side/2,y:box.midY-side/2,width:side,height:side)
        }
        let frames=native.filter { $0.contains(point) } + visual.filter { $0.width>26 || $0.height>26 } + rows + buttons + icons
        var pick=primary
        for rect in frames {
            let box=Target(rect:rect,text:"画面区域",kind:"区域")
            if !choices.contains(where:{ControlBoxes.near($0.rect,rect)}) { choices.append(box) }
        }
        for group in matches where group.lines.isEmpty && group.target.rect.contains(point) {
            if !choices.contains(where:{ControlBoxes.near($0.rect,group.target.rect)}) { choices.append(group.target) }
        }
        let child=buttons.first { box in
            let aligned=icons.contains { icon in
                abs(icon.width-icon.height)<=3 && controls.contains { other in
                    abs(other.midX-icon.midX)<2 && abs(other.width-icon.width)<2 &&
                    abs(other.height-icon.height)<2 && (20...42).contains(abs(other.midY-icon.midY))
                }
            }
            return aligned || box.height<=20 && icons.contains(where:{ $0.height<=6 }) || !visual.contains { $0.width>28 && $0.width<200 && $0.height<=64 && $0.insetBy(dx:-2,dy:-2).contains(box) && abs($0.midX-box.midX)<50 }
        }
        let segments=visual.filter { part in
            part.height>=18 && part.height<=34 && part.width>=32 &&
            visual.contains { $0.width>part.width*1.6 && abs($0.height-part.height)<2 && $0.insetBy(dx:-1,dy:-1).contains(part) }
        }
        let card=visual.first { r in
            r.width>=200 && r.width<=520 && r.height>=95 && r.height<=210 &&
            controls.contains { other in
                abs(other.width-r.width)<9 && abs(other.height-r.height)<9 &&
                abs(other.minY-r.minY)<5 && abs(abs(other.midX-r.midX)-r.width)<30
            }
        }
        // A numbered list label may parse as a field. Only widen it when
        // the entire OCR line is the field, retaining the exact ink as a level.
        if checkboxRow,let row=rows.first,let primary,primary.kind==FieldSelection.kind,
           native.isEmpty,text?.lines.contains(where:{ $0.target.rect==primary.rect })==true,
           row.insetBy(dx:-2,dy:-2).contains(primary.rect) {
            let label=Target(rect:row,text:primary.text,kind:"文字行")
            choices.removeAll { ControlBoxes.near($0.rect,row) }
            choices.append(label)
            pick=label
        } else if let segment=segments.first,primary?.kind != FieldSelection.kind,native.isEmpty {
            pick=choices.first { ControlBoxes.near($0.rect,segment) }
        } else if let child,native.isEmpty,primary.map({ $0.kind != FieldSelection.kind && $0.rect.width>child.width*1.6 && (child.midX<$0.rect.minX+12 || (child.midX>$0.rect.maxX-13 && icons.contains(where:{ $0.height<=6 && $0.width>=10 }))) }) ?? true {
            pick=choices.first { ControlBoxes.near($0.rect,child) }
        } else if let card,native.isEmpty,primary?.kind != FieldSelection.kind,
                  !visual.contains(where:{ $0.height<82 && $0.width>26 }) {
            pick=choices.first { ControlBoxes.near($0.rect,card) }
        } else if let primary {
            if primary.kind != FieldSelection.kind,
               let control=frames.first(where:{
                   $0.height<=max(64,primary.rect.height*2.6) && $0.width<=max(260,primary.rect.width*3) &&
                   $0.insetBy(dx:-3,dy:-3).contains(primary.rect)
               }) {
                // Keep the reading and the exact ink bounds as a finer scroll level.
                let enriched=Target(rect:control,text:primary.text,kind:primary.kind)
                choices.removeAll { ControlBoxes.near($0.rect,control) }
                choices.append(enriched)
                pick=enriched
            }
        } else if let first=frames.first(where:{ $0.height<=88 && $0.width<=580 || ($0.height<=44 && $0.width<=900) }) {
            pick=choices.first { ControlBoxes.near($0.rect,first) }
        }
        choices.sort { area($0.rect)>area($1.rect) }
        if pick==nil {
            pick=choices.filter { $0.rect.height<=88 && $0.rect.width<=580 || ($0.rect.height<=44 && $0.rect.width<=900) }.min { area($0.rect)<area($1.rect) }
        }
        if let pick {
            var chain=[pick]
            for t in choices.reversed() where area(t.rect)>area(pick.rect) && t.rect.insetBy(dx:-3,dy:-3).contains(chain[0].rect) {
                chain.insert(t,at:0)
            }
            for t in choices where area(t.rect)<area(pick.rect) && chain.last!.rect.insetBy(dx:-3,dy:-3).contains(t.rect) {
                chain.append(t)
            }
            choices=chain
        } else { choices=[] }
        levels=choices
        preferred=pick.flatMap { chosen in choices.firstIndex { $0.rect==chosen.rect } } ?? max(0,choices.count-1)
    }
}

extension SourceTarget {
    func localized(_ boxes:[CGRect],at local:CGPoint,screen:CGSize,blockers:[CGRect])->[CGRect] {
        let display=CGRect(origin:.zero,size:screen)
        return boxes.compactMap { global in
            guard frame.contains(global),global.contains(point),global.width>=8,global.height>=8 else { return nil }
            let rect=global.offsetBy(dx:local.x-point.x,dy:local.y-point.y)
            guard display.contains(rect),!blockers.contains(where:{ $0.intersects(rect) }) else { return nil }
            return rect
        }
    }
}
