import AppKit

// How the built-in signals are drawn. Classic keeps the system-font characters.
// Line and solid share one 24-unit vector set, so strokes can be drawn in order.
enum NativeGlyph:String,CaseIterable {
    case classic, line, solid
    static let key="nativeGlyph"
    var title:String { self == .classic ? L("经典字符","Classic") : self == .line ? L("细线条","Outline") : L("实心","Solid") }
    static func stored(_ defaults:UserDefaults = .standard)->NativeGlyph {
        NativeGlyph(rawValue:defaults.string(forKey:key) ?? "") ?? .classic
    }

    /// Draws into a y-down context. Progress 0…1 lays the strokes down in order,
    /// then lands fills and dots. Returns false when the signal has no vector form.
    @discardableResult
    func draw(_ signal:String,in rect:CGRect,color:NSColor,progress:CGFloat=1,context ctx:CGContext)->Bool {
        guard self != .classic,let shape=GlyphShape.all[signal] else { return false }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x:rect.minX,y:rect.minY)
        ctx.scaleBy(x:rect.width/24,y:rect.height/24)
        ctx.setLineCap(.round); ctx.setLineJoin(.round)
        ctx.setLineWidth(self == .line ? 1.6 : 2.7)
        ctx.setStrokeColor(color.cgColor)
        let p=max(0,min(1,progress))
        let landing = !shape.dots.isEmpty || (self == .solid && !shape.fills.isEmpty)
        let inkEnd:CGFloat=landing ? 0.74 : 1
        var remaining=min(1,p/inkEnd)*shape.lengths.reduce(0,+)
        for (path,length) in zip(shape.strokes,shape.lengths) {
            guard remaining>0.01 else { break }
            ctx.addPath(path)
            ctx.setLineDash(phase:0,lengths:remaining<length ? [remaining,length+4] : [])
            ctx.strokePath()
            remaining-=length
        }
        let tail=landing ? max(0,(p-inkEnd)/(1-inkEnd)) : 0
        guard tail>0 else { return true }
        if self == .solid {
            ctx.setFillColor(color.withAlphaComponent(color.alphaComponent*tail).cgColor)
            for fill in shape.fills { ctx.addPath(fill); ctx.fillPath() }
        }
        // The dot overshoots slightly before settling.
        let radius=(self == .line ? 1.05 : 1.55)*(1-pow(1-tail,2)+0.5*tail*(1-tail))
        ctx.setFillColor(color.cgColor)
        for dot in shape.dots {
            ctx.fillEllipse(in:CGRect(x:dot.x-radius,y:dot.y-radius,width:2*radius,height:2*radius))
        }
        return true
    }
}

enum WheelMotion:String,CaseIterable {
    case standard, lively
    var title:String { self == .standard ? L("标准","Standard") : L("灵动","Lively") }
}

struct GlyphShape {
    let strokes:[CGPath]
    let lengths:[CGFloat]
    let fills:[CGPath]
    let dots:[CGPoint]
    private init(_ strokes:[CGPath],fills:[CGPath]=[],dots:[CGPoint]=[]) {
        self.strokes=strokes; self.fills=fills; self.dots=dots
        lengths=strokes.map(Self.length)
    }
    private static func length(_ path:CGPath)->CGFloat {
        var total:CGFloat=0, last=CGPoint.zero, start=CGPoint.zero
        path.flattened(threshold:0.05).applyWithBlock { element in
            let points=element.pointee.points
            switch element.pointee.type {
            case .moveToPoint: last=points[0]; start=last
            case .addLineToPoint: total+=hypot(points[0].x-last.x,points[0].y-last.y); last=points[0]
            case .closeSubpath: total+=hypot(start.x-last.x,start.y-last.y); last=start
            default: break
            }
        }
        return total
    }
    private static func line(_ points:[(CGFloat,CGFloat)],closed:Bool=false)->CGPath {
        let path=CGMutablePath()
        path.addLines(between:points.map { CGPoint(x:$0.0,y:$0.1) })
        if closed { path.closeSubpath() }
        return path
    }
    private static let hook:CGPath={
        let path=CGMutablePath()
        path.addArc(center:CGPoint(x:12,y:9.1),radius:3.4,startAngle:.pi,endAngle:2 * .pi+0.974,clockwise:false)
        path.addCurve(to:CGPoint(x:12,y:14.75),control1:CGPoint(x:12.8,y:12.65),control2:CGPoint(x:12,y:13.3))
        return path
    }()
    private static let turn:CGPath={
        let path=CGMutablePath()
        path.addArc(center:CGPoint(x:12,y:12),radius:6.5,startAngle:-20 * .pi/180,endAngle:280 * .pi/180,clockwise:false)
        return path
    }()
    private static let star:[(CGFloat,CGFloat)]=(0..<10).map { i in
        let angle=CGFloat(i)*CGFloat.pi/5-CGFloat.pi/2, radius:CGFloat=i%2==0 ? 7.6 : 3.3
        return (12+cos(angle)*radius,12.6+sin(angle)*radius)
    }
    private static let flag:[(CGFloat,CGFloat)]=[(7.5,5.5),(17.3,5.5),(14.9,8.9),(17.3,12.3),(7.5,12.3)]

    static let all:[String:GlyphShape]=[
        "?":GlyphShape([hook],dots:[CGPoint(x:12,y:18)]),
        "!":GlyphShape([line([(12,5.5),(12,14.5)])],dots:[CGPoint(x:12,y:18)]),
        "✓":GlyphShape([line([(6,12.6),(10,16.6),(18,8.4)])]),
        "⚑":GlyphShape([line([(7.5,20),(7.5,4.5)]),line(flag)],fills:[line(flag,closed:true)]),
        "★":GlyphShape([line(star,closed:true)],fills:[line(star,closed:true)]),
        "↻":GlyphShape([turn,line([(10.94,2.99),(13.13,5.6),(10.19,7.3)])]),
        "＋":GlyphShape([line([(12,5.5),(12,18.5)]),line([(5.5,12),(18.5,12)])]),
        "✕":GlyphShape([line([(6.5,6.5),(17.5,17.5)]),line([(17.5,6.5),(6.5,17.5)])])
    ]
}
