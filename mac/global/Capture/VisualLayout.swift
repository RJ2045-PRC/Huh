import Foundation

enum VisualLayout {
    // Merge nearby edge runs, including disconnected strokes such as an ellipsis.
    // Only the current scan band is live. The result contains no image data.
    static func symbols(_ pixels:UnsafePointer<UInt8>,width w:Int,height h:Int,size:CGSize)->[CGRect] {
        var live=[CGRect](),result=[CGRect]()
        let sx=size.width/CGFloat(w),sy=size.height/CGFloat(h)
        func flush(_ r:CGRect) {
            let box=CGRect(x:r.minX*sx,y:r.minY*sy,width:r.width*sx,height:r.height*sy)
            guard box.width>=5,box.width<=26,box.height>=2,box.height<=26,
                  box.height>=7 || box.width>=10,box.width>=box.height*0.36 else { return }
            result.append(box)
        }
        for y in 1..<h {
            live.removeAll { r in
                guard r.maxY+2<CGFloat(y) else { return false }
                flush(r); return true
            }
            var start=0,end=0
            for x in 1...w {
                let i=y*w+x
                if x<w && (abs(Int(pixels[i])-Int(pixels[i-1]))>=24 || abs(Int(pixels[i])-Int(pixels[i-w]))>=24) {
                    if start==0 { start=x }
                    end=x
                } else if start>0 && (x==w || x-end>3) {
                    var run=CGRect(x:start,y:y,width:end-start+1,height:1)
                    start=0
                    for j in live.indices.reversed() where live[j].insetBy(dx:-1,dy:-3).intersects(run) {
                        run=live.remove(at:j).union(run)
                    }
                    live.append(run)
                }
            }
            if result.count>1200 { break }
        }
        return result
    }

    static func rows(at point:CGPoint,groups:[Cluster],controls:[CGRect],checkboxRow:inout Bool)->[CGRect] {
        let lines=groups.flatMap(\.lines).map(\.target.rect).filter {
            abs($0.midY-point.y)<105 && $0.width<235 && $0.height<32 && abs($0.minX-point.x)<220
        }
        guard let line=lines.first(where:{ $0.insetBy(dx:-4,dy:-2).contains(point) }) else { return [] }
        // Anchor rows to a repeated checkbox column even when OCR includes
        // a checkbox in one label and omits it in the next.
        for icon in controls where icon.width>=9 && icon.width<=20 && abs(icon.width-icon.height)<=3 &&
            abs(icon.midY-point.y)<6 && (5...90).contains(point.x-icon.maxX) {
            let siblings=controls.filter { abs($0.midX-icon.midX)<2 && abs($0.width-icon.width)<3 &&
                abs($0.height-icon.height)<3 && abs($0.midY-icon.midY)<88 }
            guard siblings.count>=3 else { continue }
            for box in controls where box.width>80 && box.width<310 && (20...40).contains(box.height) &&
                (4...22).contains(icon.midX-box.minX) && box.maxX>line.maxX && box.maxX>point.x {
                guard siblings.contains(where:{ abs($0.midY-box.midY)<3 }),
                      siblings.contains(where:{ abs(abs($0.midY-icon.midY)-box.height)<4 }) else { continue }
                checkboxRow=true
                return [box.offsetBy(dx:0,dy:icon.midY-box.midY)]
            }
        }
        let aligned=lines.filter { abs($0.minX-line.minX)<23 && abs($0.height-line.height)<9 }
        let gaps=aligned.map { abs($0.midY-line.midY) }.filter { $0>=22 && $0<=46 }.sorted()
        guard let pitch=gaps.first else { return [] }
        let peers=aligned.filter { abs($0.midY-line.midY)<pitch*2+8 }
        // Reuse the outline of a selected sibling, never a whole panel.
        if let row=controls.first(where:{ box in
            box.width>line.width+20 && box.width<310 && abs(box.height-pitch)<6 &&
            peers.contains { abs($0.midY-box.midY)<5 && box.insetBy(dx:-3,dy:-4).contains($0) } &&
            box.minX<line.minX && box.maxX>line.maxX
        }) {
            return [row.offsetBy(dx:0,dy:line.midY-row.midY)]
        }
        // OCR can combine a leading icon with its label. Require a regular
        // column of short rows and a nearby matching control as width evidence.
        if peers.count>=2, pitch>=30, pitch<=41, line.width<150,
           let edge=controls.first(where:{ $0.width>130 && $0.width<220 && $0.height>=26 && $0.height<=44 &&
               abs($0.minX-line.minX+11)<6 && $0.maxX>line.maxX && abs($0.midY-line.midY)<760 }) {
            return [CGRect(x:edge.minX,y:line.midY-pitch/2,width:edge.width,height:pitch-2)]
        }
        let icons=controls.filter { $0.width<=26 && $0.height<=26 && $0.height>=8 && abs($0.midY-line.midY)<65 }
        let leading=icons.filter { $0.maxX<=line.minX && $0.maxX>=line.minX-29 && abs($0.midY-line.midY)<5 }
        guard let icon=leading.min(by:{ $0.minX<$1.minX }),
              icons.contains(where:{ abs($0.midX-icon.midX)<4 && abs(abs($0.midY-icon.midY)-pitch)<4 }) else { return [] }
        let left=icon.minX-9,right=(peers.map(\.maxX).max() ?? line.maxX)+10
        return [CGRect(x:left,y:line.midY-pitch/2,width:right-left,height:pitch-2)]
    }
}
