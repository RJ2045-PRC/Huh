import AppKit
import Accelerate

enum WheelAppearance:String,CaseIterable {
    case floating="C", radial="D"
    var title:String { self == .floating ? L("悬浮按钮","Floating") : L("玻璃圆盘","Glass") }
}

// Visual feedback only. WheelSizing also defines hit testing at the final size, even mid-animation.
final class GlassWheel:NSView {
    override var isFlipped:Bool { true }
    override func hitTest(_ point:NSPoint)->NSView? { nil }
    private let style:SignalStyle
    private let profile:WheelProfile
    private let icons:[(signal:String,pack:SignalPack?)]
    private let sizing:WheelSizing
    private(set) var look:WheelAppearance
    private let anchor:CGPoint
    private let image:CGImage
    private var center:CGPoint { CGPoint(x:bounds.midX,y:bounds.midY) }
    private var orbit:CGFloat { sizing.orbit }
    private var buttonRadius:CGFloat { sizing.buttonRadius }
    private var step:CGFloat { sizing.angleStep }
    private var backing:NSImage?
    private let reduced=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private let solid=NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    private var timer:Timer?
    private var opened:TimeInterval=0
    private var closing:TimeInterval?
    private var lastTick:TimeInterval=0
    private var progress:CGFloat=0
    private var emphasis:[CGFloat]
    private var selected=""
    private var accents=[NSColor]()
    private let glyph:NativeGlyph
    private let lively:Bool
    private var picked:[TimeInterval]
    private var clock:TimeInterval=0
    private let stagger=0.028, flight=0.36, redraw=0.32
    private var span:TimeInterval {
        !lively ? 0.18 : look == .floating ? flight+stagger*Double(profile.order.count-1) : 0.46
    }

    init(pack:SignalPack?,profile:WheelProfile,look:WheelAppearance,point:CGPoint,screen:CGSize,image:CGImage,
         glyph:NativeGlyph = .classic,motion:WheelMotion = .standard,packs:[String:SignalPack]=[:],
         sizing:WheelSizing?=nil) {
        let style=profile.geometry
        let sizing=sizing ?? WheelSizing(style:style,screen:screen)
        var sources=packs
        if let pack { sources[pack.style.rawValue]=pack }
        let icons=profile.order.map { profile.icon($0,packs:sources) }
        self.style=style; self.profile=profile; self.icons=icons; self.look=look
        self.glyph=glyph
        lively=motion == .lively && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        picked=Array(repeating:0,count:profile.order.count)
        self.sizing=sizing; self.image=image
        let frame=sizing.frame(for:point)
        anchor=CGPoint(x:point.x-frame.minX,y:point.y-frame.minY)
        emphasis=Array(repeating:0,count:profile.order.count)
        super.init(frame:frame)
        wantsLayer=true
        accents=icons.map { source in
            if let icon=source.pack?.icons[source.signal] { return Self.tint(icon) }
            return MarkIcon.color(source.signal,catalog:source.pack?.style.catalog ?? SignalStyle.native.catalog)
        }
    }
    required init?(coder:NSCoder) { fatalError() }
    private var now:TimeInterval { ProcessInfo.processInfo.systemUptime }
    func present() {
        cacheMaterial()
        opened=now
        progress=reduced ? 1 : 0
        animate()
    }
    func changeLook(_ next:WheelAppearance) {
        guard look != next else { return }
        look=next
        cacheMaterial()
        needsDisplay=true
    }
    func select(_ signal:String) {
        guard selected != signal else { return }
        selected=signal
        if let index=profile.order.firstIndex(of:signal),!signal.isEmpty { picked[index]=now }
        animate()
    }
    func dismiss() {
        guard !reduced,progress>0 else { removeFromSuperview(); return }
        closing=now
        animate()
    }
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        if superview==nil { stop() }
    }
    private func stop() { timer?.invalidate(); timer=nil }
    private func animate() {
        guard timer==nil else { return }
        lastTick=now
        if reduced { advance(); return }
        let link=Timer(timeInterval:1/60.0,repeats:true) { [weak self] timer in
            guard let self,self.superview != nil else { timer.invalidate(); return }
            self.advance()
        }
        timer=link
        RunLoop.main.add(link,forMode:.common)
    }
    private func advance() {
        let time=now, delta=time-lastTick
        lastTick=time; clock=time
        if let closing {
            let t=min(1,(time-closing)/0.13)
            if t>=1 { removeFromSuperview(); return }
            alphaValue=pow(1-t,2)
        } else if !reduced { progress=min(1,(time-opened)/span) }
        var moving=closing != nil || progress<1
        if lively && picked.contains(where:{ $0>0 && time-$0<0.5 }) { moving=true }
        for i in profile.order.indices {
            let goal:CGFloat=selected != "" && profile.order[i]==selected ? 1 : 0
            let difference=goal-emphasis[i]
            emphasis[i]+=difference*min(1,reduced ? 1 : 1-exp(-delta/0.036))
            if abs(goal-emphasis[i])<0.01 { emphasis[i]=goal } else { moving=true }
        }
        if !moving { stop() }
        needsDisplay=true
    }

    // Small, local, in-memory sample of the frozen image. Never blur a live window
    // or recapture the screen. Material and shadows are rasterized once per look.
    private static func bitmap(_ side:Int)->CGContext? {
        CGContext(data:nil,width:side,height:side,bitsPerComponent:8,bytesPerRow:side*4,
                  space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
    }
    private static func tint(_ icon:NSImage)->NSColor {
        guard let cg=icon.cgImage(forProposedRect:nil,context:nil,hints:nil),
              let ctx=bitmap(1),let pixels=ctx.data?.assumingMemoryBound(to:UInt8.self) else { return .systemCyan }
        ctx.interpolationQuality = .high
        ctx.draw(cg,in:CGRect(x:0,y:0,width:1,height:1))
        let rgb=(0..<3).map { CGFloat(pixels[$0]) }
        let low=rgb.min()!, range=rgb.max()!-low
        guard range>3 else { return .systemCyan }
        let channels=rgb.map { 0.22+0.78*($0-low)/range }
        return NSColor(srgbRed:channels[0],green:channels[1],blue:channels[2],alpha:1)
    }
    private func frost()->NSImage? {
        let side=Int(bounds.width/4)
        let screen=sizing.screen
        guard !solid,screen.width>0,screen.height>0,let ctx=Self.bitmap(side),let data=ctx.data else { return nil }
        let ratio=CGFloat(side)/bounds.width
        ctx.scaleBy(x:ratio,y:ratio)
        ctx.interpolationQuality = .medium
        let sx=CGFloat(image.width)/screen.width,sy=CGFloat(image.height)/screen.height
        let region=frame.intersection(CGRect(origin:.zero,size:screen))
        guard !region.isEmpty else { return nil }
        let imageBounds=CGRect(x:0,y:0,width:image.width,height:image.height)
        let pixels=CGRect(x:region.minX*sx,y:region.minY*sy,width:region.width*sx,height:region.height*sy)
            .integral.intersection(imageBounds)
        guard let crop=image.cropping(to:pixels) else { return nil }
        ctx.draw(crop,in:CGRect(x:pixels.minX/sx-frame.minX,y:frame.maxY-pixels.maxY/sy,
                                width:pixels.width/sx,height:pixels.height/sy))
        var src=vImage_Buffer(data:data,height:UInt(side),width:UInt(side),rowBytes:ctx.bytesPerRow)
        guard let out=Self.bitmap(side),let pixels=out.data else { return nil }
        var dest=vImage_Buffer(data:pixels,height:UInt(side),width:UInt(side),rowBytes:out.bytesPerRow)
        guard vImageTentConvolve_ARGB8888(&src,&dest,nil,0,0,13,13,nil,vImage_Flags(kvImageEdgeExtend))==0,
              let cg=out.makeImage() else { return nil }
        return NSImage(cgImage:cg,size:bounds.size)
    }
    private func cacheMaterial() {
        guard sizing.radius>0 else { return }
        let scale=window?.backingScaleFactor ?? 2
        let pixels=Int(ceil(bounds.width*scale))
        guard let ctx=Self.bitmap(pixels) else { return }
        let pixelScale=CGFloat(pixels)/bounds.width
        ctx.scaleBy(x:pixelScale,y:-pixelScale)
        ctx.translateBy(x:0,y:-bounds.height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:true)
        let glass=frost()
        if look == .radial {
            surface(circle(center,sizing.radius),glass:glass)
            let core=sizing.cancelRadius
            for i in profile.order.indices {
                let angle=(CGFloat(i)-0.5)*step
                let line=NSBezierPath()
                line.move(to:position(angle,core)); line.line(to:position(angle,sizing.radius-min(1,sizing.radius/10)))
                stroke(line,.white,0.18,0.8)
            }
            let inset=circle(center,core)
            NSColor.black.withAlphaComponent(0.24).setFill(); inset.fill()
            stroke(inset,.white,0.3,1)
        } else {
            for i in profile.order.indices where !profile.order[i].isEmpty {
                surface(circle(position(CGFloat(i)*step,orbit),buttonRadius),glass:glass)
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        backing=ctx.makeImage().map { NSImage(cgImage:$0,size:bounds.size) }
    }
    private func surface(_ path:NSBezierPath,glass:NSImage?) {
        let context=NSGraphicsContext.current!.cgContext
        let shadowScale=min(1,sizing.radius/90)
        for (offset,blur,alpha):(CGFloat,CGFloat,CGFloat) in [(-10,26,0.28),(-2,5,0.25)] {
            context.saveGState()
            context.setShadow(offset:CGSize(width:0,height:offset*shadowScale),blur:blur*shadowScale,
                              color:NSColor.black.withAlphaComponent(alpha).cgColor)
            NSColor.black.setFill(); path.fill()
            context.restoreGState()
        }
        context.saveGState()
        path.addClip()
        glass?.draw(in:bounds,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        let top=NSColor(srgbRed:0.23,green:0.30,blue:0.40,alpha:glass==nil ? 1 : 0.65)
        let middle=NSColor(srgbRed:0.06,green:0.105,blue:0.19,alpha:glass==nil ? 1 : 0.79)
        let bottom=NSColor(srgbRed:0.055,green:0.10,blue:0.19,alpha:glass==nil ? 1 : 0.86)
        NSGradient(colors:[top,middle,bottom])?.draw(in:path,angle:78)
        // A directional rim gives the glass an edge on both dark and light screens.
        stroke(path,.white,0.10,6)
        let rimInset=min(1.25,path.bounds.width/4)
        let rim=path.bounds.insetBy(dx:rimInset,dy:rimInset)
        context.addEllipse(in:rim)
        context.setLineWidth(2)
        context.replacePathWithStrokedPath()
        context.clip()
        NSGradient(colors:[NSColor.white.withAlphaComponent(0.9),.clear,
                           NSColor.white.withAlphaComponent(0.28)])?.draw(in:path.bounds,angle:68)
        context.restoreGState()
        stroke(path,.white,0.46,1)
    }
    private func circle(_ p:CGPoint,_ r:CGFloat)->NSBezierPath {
        NSBezierPath(ovalIn:CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r))
    }
    private func stroke(_ path:NSBezierPath,_ color:NSColor,_ alpha:CGFloat,_ width:CGFloat) {
        color.withAlphaComponent(alpha).setStroke(); path.lineWidth=width; path.stroke()
    }
    private func position(_ angle:CGFloat,_ radius:CGFloat)->CGPoint {
        CGPoint(x:center.x+sin(angle)*radius,y:center.y-cos(angle)*radius)
    }
    private func highlight(_ angle:CGFloat,_ p:CGPoint,_ color:NSColor,_ weight:CGFloat) {
        let shape:NSBezierPath
        if look == .floating {
            shape=circle(p,buttonRadius)
        } else {
            let start=(angle-step/2)*180 / .pi-90, end=(angle+step/2)*180 / .pi-90
            shape=NSBezierPath()
            let inset=min(1,sizing.radius/10)
            let inner=sizing.cancelRadius+inset, rim=sizing.radius-inset
            let outer=lively ? inner+(rim-inner)*min(1,weight*1.15) : rim
            shape.appendArc(withCenter:center,radius:outer,startAngle:start,endAngle:end)
            shape.appendArc(withCenter:center,radius:inner,startAngle:end,endAngle:start,clockwise:true)
            shape.close()
        }
        color.withAlphaComponent(0.23*weight).setFill(); shape.fill()
        stroke(shape,color,0.95*weight,2)
    }
    private func spring(_ t:CGFloat,_ damping:CGFloat,_ frequency:CGFloat)->CGFloat {
        t>=1 ? 1 : t<=0 ? 0 : 1-exp(-damping*t)*cos(frequency*t)
    }
    // Per-slot entrance for the floating look: each button leaves the centre a beat after the last.
    private func arrival(_ index:Int)->CGFloat {
        guard lively else { return 1 }
        let elapsed=Double(progress)*span
        return look == .floating ? CGFloat(max(0,min(1,(elapsed-stagger*Double(index))/flight)))
                                 : max(0,min(1,(progress-0.2)/0.8))
    }
    // Seconds since this slot became the selection, or nil when it never was.
    private func sincePick(_ index:Int)->CGFloat? {
        lively && picked[index]>0 ? CGFloat(max(0,clock-picked[index])) : nil
    }
    private func drawSlot(_ index:Int) {
        let signal=profile.order[index]
        guard !signal.isEmpty else { return }
        let source=icons[index]
        let native=source.pack == nil && SignalStyle.native.catalog.contains(source.signal)
        let glyph=native ? self.glyph : .classic
        let amount=emphasis[index],angle=CGFloat(index)*step
        let color=accents[index], p=position(angle,orbit)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if amount>0 {
            highlight(angle,p,color,amount)
            let shadow=NSShadow()
            shadow.shadowColor=color.withAlphaComponent(0.65*amount)
            shadow.shadowBlurRadius=12; shadow.shadowOffset = .zero; shadow.set()
        }
        var side=sizing.iconSide*(1+(reduced ? 0 : 0.13*amount))
        var ink:CGFloat=1
        if lively {
            // Line glyphs are drawn stroke by stroke. Solid ones arrive whole and spring up to size.
            if glyph == .solid { side*=0.45+0.55*spring(arrival(index),6,9) } else { ink=arrival(index) }
            if let age=sincePick(index) {
                if glyph == .line { ink=min(ink,age/CGFloat(redraw)) }
                side*=1+0.07*amount*exp(-9*age)*sin(22*age)*4
            }
        }
        if native,let ctx=NSGraphicsContext.current?.cgContext,
           glyph.draw(source.signal,in:CGRect(x:p.x-side*0.46,y:p.y-side*0.46,width:side*0.92,height:side*0.92),
                      color:color,progress:ink,context:ctx) {
        } else if let icon=source.pack?.icons[source.signal] {
            let box=CGRect(x:p.x-side/2,y:p.y-side/2,width:side,height:side)
            NSGraphicsContext.current?.cgContext.interpolationQuality = .high
            icon.draw(in:box,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        } else {
            let text=native ? source.signal : String(profile.intent(signal).displayName.prefix(2))
            label(text,p,side*(native ? 0.87 : 0.42),native ? color : .white)
        }
    }
    private func label(_ text:String,_ p:CGPoint,_ size:CGFloat,_ color:NSColor,width:CGFloat?=nil) {
        guard size>0 else { return }
        let attributes:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:size,weight:.semibold),
                                                      .foregroundColor:color]
        var title=NSAttributedString(string:text,attributes:attributes)
        if let width,title.size().width>width {
            var prefix=text.dropLast()
            title=NSAttributedString(string:prefix+"…",attributes:attributes)
            while !prefix.isEmpty && title.size().width>width {
                prefix=prefix.dropLast()
                title=NSAttributedString(string:prefix+"…",attributes:attributes)
            }
            guard title.size().width<=width else { return }
        }
        title.draw(at:CGPoint(x:p.x-title.size().width/2,y:p.y-title.size().height/2))
    }
    private func caption() {
        let title=selected.isEmpty ? L("松开取消","Release to cancel") : profile.intent(selected).displayName
        // Move small captions outside the wheel instead of truncating short signal names.
        let externalCaption = style == .native || (look == .radial ? sizing.cancelRadius<25 : orbit-buttonRadius<38)
        if look == .radial && !externalCaption {
            let width=sizing.cancelRadius*1.8
            let font=min(19,max(11,sizing.cancelRadius*0.45),width/2)
            let message=selected.isEmpty && width<font*4 ? L("取消","Cancel") : title
            label(message,center,font,.white,width:width)
            if !selected.isEmpty && sizing.cancelRadius>=52 {
                label(L("回到中心取消","Center to cancel"),position(.pi,sizing.cancelRadius*0.55),11,.white.withAlphaComponent(0.78))
            }
            return
        }
        let box: CGRect
        if externalCaption {
            let height=min(28,sizing.screen.height*0.16)
            let width=min(146,CGFloat(title.count)*14+26,sizing.screen.width)
            let offset=sizing.radius+height/2+10
            let above=frame.midY>=offset+height/2
            let x=min(sizing.screen.width-width,max(0,frame.midX-width/2))-frame.minX
            let top=min(sizing.screen.height-height,max(0,frame.midY+(above ? -offset : offset)-height/2))-frame.minY
            box=CGRect(x:x,y:top,width:width,height:height)
        } else {
            // Keep all four corners clear of the nearest edge of the floating buttons,
            // including the diagonals, with a gap above the caption for the pointer.
            let clearance=orbit-buttonRadius-1
            guard clearance>0 else { return }
            let gap=min(3,clearance*0.08)
            let height=min(24,clearance*0.56)
            let width=min(146,CGFloat(title.count)*14+14,2*sqrt(pow(clearance,2)-pow(gap+height,2)))
            box=CGRect(x:center.x-width/2,y:center.y+gap,width:width,height:height)
        }
        let path=NSBezierPath(roundedRect:box,xRadius:box.height/2,yRadius:box.height/2)
        NSColor(srgbRed:0.07,green:0.10,blue:0.16,alpha:solid ? 1 : 0.87).setFill()
        path.fill(); stroke(path,.white,0.48,1)
        let width=box.width-min(12,box.width*0.15)
        let font=min(13,box.height*0.62,width/(CGFloat(min(4,title.count))+0.15))
        let message=selected.isEmpty && width<font*4 ? L("取消","Cancel") : title
        label(message,CGPoint(x:box.midX,y:box.midY),font,.white,width:width)
    }
    private func guide() {
        let distance=hypot(anchor.x-center.x,anchor.y-center.y)
        guard distance>12 else { return }
        let angle=atan2(anchor.x-center.x,center.y-anchor.y)
        let start=look == .radial ? sizing.radius : sizing.cancelRadius*0.65
        if distance>start+8 {
            let line=NSBezierPath()
            line.move(to:position(angle,start)); line.line(to:position(angle,distance-6))
            stroke(line,.white,0.68,3); stroke(line,.systemBlue,0.76,1)
        }
        if look == .radial && distance<sizing.radius {
            let marker=circle(anchor,4)
            NSColor.systemRed.setFill(); marker.fill(); stroke(marker,.white,0.94,1.5)
        }
    }
    private func paint(_ backing:NSImage) {
        backing.draw(in:bounds,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
    }
    override func draw(_ dirtyRect:NSRect) {
        guard progress>0,let backing,let ctx=NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if lively { drawLively(ctx,backing); return }
        let scale=1-0.12*pow(1-progress,3)-0.09*(1-alphaValue)
        ctx.translateBy(x:center.x*(1-scale),y:center.y*(1-scale))
        ctx.scaleBy(x:scale,y:scale)
        ctx.setAlpha(min(1,progress*1.55))
        ctx.beginTransparencyLayer(auxiliaryInfo:nil)
        paint(backing)
        guide()
        if look == .radial && style == .native {
            label("×",center,min(19,sizing.cancelRadius),.white.withAlphaComponent(0.85))
        }
        for i in profile.order.indices { drawSlot(i) }
        if closing==nil { caption() }
        ctx.endTransparencyLayer()
    }
    // Lively motion. C sends each button out from the centre in turn, D springs the whole
    // disc open with a slight turn. Hit testing still uses the final geometry.
    private func drawLively(_ ctx:CGContext,_ backing:NSImage) {
        let shrink=1-0.09*(1-alphaValue)
        ctx.setAlpha(min(1,progress*4))
        ctx.beginTransparencyLayer(auxiliaryInfo:nil)
        defer { ctx.endTransparencyLayer() }
        if look == .radial {
            let open=spring(progress,5.5,10)
            ctx.saveGState()
            ctx.translateBy(x:center.x,y:center.y)
            ctx.rotate(by:-0.42*(1-open))
            ctx.scaleBy(x:(0.55+0.45*open)*shrink,y:(0.55+0.45*open)*shrink)
            ctx.translateBy(x:-center.x,y:-center.y)
            paint(backing)
            if style == .native { label("×",center,min(19,sizing.cancelRadius),.white.withAlphaComponent(0.85)) }
            for i in profile.order.indices { drawSlot(i) }
            ctx.restoreGState()
        } else if progress>=1 && shrink>=1 {
            paint(backing)
            for i in profile.order.indices { drawSlot(i) }
        } else {
            // Each button carries its own patch of the cached glass and shadow.
            let reach=min(buttonRadius+30,orbit*sin(step/2))
            for i in profile.order.indices where !profile.order[i].isEmpty {
                let local=arrival(i)
                guard local>0 else { continue }
                let travel=spring(local,7,7), home=position(CGFloat(i)*step,orbit)
                let size=(0.4+0.6*travel)*shrink
                ctx.saveGState()
                ctx.translateBy(x:center.x+(home.x-center.x)*travel,y:center.y+(home.y-center.y)*travel)
                ctx.scaleBy(x:size,y:size)
                ctx.translateBy(x:-home.x,y:-home.y)
                ctx.setAlpha(min(1,local*5))
                ctx.beginTransparencyLayer(auxiliaryInfo:nil)
                ctx.addEllipse(in:CGRect(x:home.x-reach,y:home.y-reach,width:2*reach,height:2*reach))
                ctx.clip()
                paint(backing)
                drawSlot(i)
                ctx.endTransparencyLayer()
                ctx.restoreGState()
            }
        }
        guide()
        if closing==nil && progress>0.45 { caption() }
    }
}
