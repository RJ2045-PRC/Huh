import AppKit

struct SignalStyle:Hashable {
    let rawValue:String
    let name:String
    let slots:[String]
    let catalog:[String]
    let labels:[String:String]
    let presets:[String:String]
    static let native=SignalStyle(rawValue:"native",name:"Huh? 原生",slots:["?","!","✓","⚑"],
                                  catalog:["?","!","✓","⚑","★","↻","＋","✕"],labels:[:],presets:[:])
    static let nativeIDs=["?":"ask","!":"alert","✓":"confirm","⚑":"flag","★":"star","↻":"redo","＋":"add","✕":"remove"]
    var question:String { self == .native ? "?" : catalog.contains("ask") ? "ask" : slots[0] }
    var directions:[String] {
        if Language.ui == .english { return slots.count == 8 ? ["Up","Up right","Right","Down right","Down","Down left","Left","Up left"] : ["Up","Right","Down","Left"] }
        return slots.count == 8 ? ["上","右上","右","右下","下","左下","左","左上"] : ["上","右","下","左"]
    }
    func standard(_ signal:String)->SignalIntent {
        if let label=labels[signal] { return SignalIntent(label,presets[signal].flatMap { SignalIntent.presets[$0] } ?? "") }
        return .standard(signal)
    }
    func center(for point: CGPoint, in size: CGSize) -> CGPoint {
        WheelSizing(style:self,screen:size).center(for:point)
    }

    func direction(from point: CGPoint, to p: CGPoint, in size: CGSize) -> Int? {
        WheelSizing(style:self,screen:size).direction(from:point,to:p)
    }
}

struct WheelSizing {
    // Finer adjustments around the compact default. The upper half also
    // includes the previous default and reaches beyond the previous maximum.
    private static let scales:[CGFloat]=[0.60,0.63,0.66,0.70,0.75,0.85,1,1.20,1.40]
    static let defaultStep=scales.count/2
    static let steps=0...(scales.count-1)

    let screen:CGSize
    let radius:CGFloat
    let cancelRadius:CGFloat
    let orbit:CGFloat
    let buttonRadius:CGFloat
    let iconSide:CGFloat
    let angleStep:CGFloat
    let openingDistance:CGFloat
    private let directionCount:Int
    private let margin:CGFloat
    private let returnDistance:CGFloat

    init(style:SignalStyle,screen:CGSize,step:Int?=nil) {
        self.screen=screen
        let shortSide=max(0,min(screen.width,screen.height))
        directionCount=style.slots.count
        angleStep=2 * .pi / CGFloat(directionCount)
        let selected=step.flatMap { Self.steps.contains($0) ? $0 : nil } ?? Self.defaultStep
        let multiplier=Self.scales[selected]
        let native=style == .native
        let eight=directionCount == 8
        let ratio:CGFloat=eight ? 0.22 : native ? 0.19 : 0.20
        let minimum:CGFloat=eight ? 66 : 58
        let maximum:CGFloat=eight ? 140 : native ? 104 : 120
        let base=min(maximum,max(minimum,shortSide*ratio/2))
        margin=min(4,shortSide*0.08)
        radius=min(base*multiplier,shortSide/2-margin)
        let reference:CGFloat=eight ? 188 : native ? 92 : 140
        let scale=radius/reference
        cancelRadius=(eight ? 86 : native ? 22 : 50)*scale
        orbit=native ? 61*scale : (radius+cancelRadius)/2
        buttonRadius=(eight ? 38 : native ? 24 : 33)*scale
        iconSide=(eight ? 60 : native ? 30 : 48)*scale
        openingDistance=min(14,shortSide*0.18)
        returnDistance=min(12,shortSide*0.15,cancelRadius)
    }

    func center(for point:CGPoint)->CGPoint {
        let inset=radius+margin
        return CGPoint(x:min(screen.width-inset,max(inset,point.x)),
                       y:min(screen.height-inset,max(inset,point.y)))
    }

    func frame(for point:CGPoint)->CGRect {
        let c=center(for:point)
        // This surrounding area provides space for shadows, captions, and the anchor.
        let extent=radius+54
        return CGRect(x:c.x-extent,y:c.y-extent,width:extent*2,height:extent*2)
    }

    func direction(from point:CGPoint,to p:CGPoint)->Int? {
        let c=center(for:point)
        let dx = p.x-c.x, dy = p.y-c.y
        guard radius>0,hypot(dx,dy)>cancelRadius,
              hypot(p.x-point.x,p.y-point.y)>returnDistance else { return nil }
        let angle = atan2(dx,-dy)
        return (Int(floor(angle/angleStep+0.5))+directionCount) % directionCount
    }
}
