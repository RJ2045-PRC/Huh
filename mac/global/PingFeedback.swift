import SwiftUI

// Feedback never takes a click away from the underlying image or editor.
final class PingFeedback:NSView {
    override var isFlipped:Bool { true }
    override func hitTest(_ point:NSPoint)->NSView? { nil }
    private var image:NSImage?
    private var label=""
    private var effect=PingEffect.ripple
    private var progress:CGFloat=0
    private var reduced=false
    private var timer:Timer?
    private var sequence=0
    private var symbol=""
    private var glyph=NativeGlyph.classic
    func play(_ signal:String,pack:SignalPack?,sequence:Int=1,remove:Bool=false,glyph:NativeGlyph = .classic,
              effect:PingEffect?=nil) {
        guard self.sequence != sequence else { return }
        self.sequence=sequence
        timer?.invalidate()
        image=pack?.icons[signal]
        symbol=pack == nil ? signal : ""; self.glyph=glyph
        label=String((pack?.style.labels[signal] ?? signal).prefix(2))
        self.effect=effect ?? pack?.effect(for:signal) ?? .ripple
        reduced=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let start=ProcessInfo.processInfo.systemUptime
        progress=reduced ? 0.38 : 0
        needsDisplay=true
        let timer=Timer(timeInterval:reduced ? 0.45 : 1/60.0,repeats:true) { [weak self] t in
            guard let self,self.superview != nil else { t.invalidate(); return }
            self.progress=self.reduced ? 1 : min(1,(ProcessInfo.processInfo.systemUptime-start)/0.84)
            self.needsDisplay=true
            if self.progress>=1 {
                t.invalidate()
                if remove { self.removeFromSuperview() }
            }
        }
        self.timer=timer
        RunLoop.main.add(timer,forMode:.common)
    }
    override func draw(_ dirtyRect:NSRect) {
        guard progress>0 && progress<1 else { return }
        let t=progress, center=CGPoint(x:bounds.midX,y:bounds.midY)
        let color:NSColor=effect == .pulse ? .systemOrange : effect == .rise ? .systemYellow : .systemCyan
        let alpha=min(1,t/0.12,(1-t)/0.36)
        func circle(_ r:CGFloat)->NSRect { CGRect(x:center.x-r,y:center.y-r,width:r*2,height:r*2) }
        if !reduced {
            for delay in [CGFloat(0),0.16] {
                let age=(t-delay)/0.76
                guard age>0,age<1 else { continue }
                let path=NSBezierPath(ovalIn:circle(9+48*(1-pow(1-age,2))))
                path.lineWidth=1+2*(1-age)
                color.withAlphaComponent(alpha*(1-age)*0.9).setStroke(); path.stroke()
            }
        }
        let lift:CGFloat=reduced ? 0 : effect == .rise ? 26*t : 6*sin(t * .pi)
        let beat:CGFloat=effect == .pulse ? 0.14*sin(4 * .pi*t) : 0
        let scale:CGFloat=reduced ? 1 : 1-0.64*exp(-10*t)*cos(18*t)+beat
        let frame=circle(22*scale).offsetBy(dx:0,dy:-lift)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let glow=NSShadow()
        glow.shadowColor=color.withAlphaComponent(0.75*alpha); glow.shadowBlurRadius=10; glow.shadowOffset = .zero
        glow.set()
        NSColor(srgbRed:0.04,green:0.09,blue:0.16,alpha:0.88*alpha).setFill()
        NSBezierPath(ovalIn:frame).fill()
        if let image {
            image.draw(in:frame,from:.zero,operation:.sourceOver,fraction:alpha,respectFlipped:true,hints:nil)
        } else if let ctx=NSGraphicsContext.current?.cgContext,
                  glyph.draw(symbol,in:frame.insetBy(dx:frame.width*0.19,dy:frame.height*0.19),
                             color:.white.withAlphaComponent(alpha),progress:reduced ? 1 : t/0.36,context:ctx) {
        } else {
            let title=NSAttributedString(string:label,attributes:[.font:NSFont.boldSystemFont(ofSize:(label.count==1 ? 27 : 16)*scale),.foregroundColor:NSColor.white.withAlphaComponent(alpha)])
            title.draw(at:CGPoint(x:frame.midX-title.size().width/2,y:frame.midY-title.size().height/2))
        }
    }
}

struct PingPreview:NSViewRepresentable {
    let signal:String
    let pack:SignalPack?
    let sequence:Int
    var glyph=NativeGlyph.stored()
    var effect:PingEffect?=nil
    func makeNSView(context:Context)->PingFeedback { PingFeedback() }
    func updateNSView(_ view:PingFeedback,context:Context) {
        if sequence>0 { view.play(signal,pack:pack,sequence:sequence,glyph:glyph,effect:effect) }
    }
}
