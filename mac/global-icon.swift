import AppKit

// Coordinates are in a 100-point square with the origin at bottom left.
func drawMark(_ side:Int, template:Bool=false) throws -> Data {
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:side,pixelsHigh:side,bitsPerSample:8,
                                samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)
    let context=NSGraphicsContext.current!.cgContext
    let s=CGFloat(side)/100
    context.scaleBy(x:s,y:s)
    context.clear(CGRect(x:0,y:0,width:100,height:100))
    let small=side<=32
    if template {
        context.translateBy(x:-18,y:-16)
        context.scaleBy(x:1.36,y:1.36)
    } else {
        let plate=NSBezierPath(roundedRect:NSRect(x:6,y:6,width:88,height:88),xRadius:21,yRadius:21)
        let colors=[NSColor(srgbRed:0.13,green:0.15,blue:0.66,alpha:1),
                    NSColor(srgbRed:0.13,green:0.36,blue:0.96,alpha:1),
                    NSColor(srgbRed:0.30,green:0.75,blue:1,alpha:1)]
        NSGradient(colors:colors)?.draw(in:plate,angle:118)
        if !small {
            NSColor.white.withAlphaComponent(0.24).setStroke()
            plate.lineWidth=0.65; plate.stroke()
        }
    }
    let hook=NSBezierPath()
    hook.move(to:NSPoint(x:34,y:66))
    hook.curve(to:NSPoint(x:51,y:79),controlPoint1:NSPoint(x:36,y:75),controlPoint2:NSPoint(x:43,y:79))
    hook.curve(to:NSPoint(x:68,y:65),controlPoint1:NSPoint(x:61,y:79),controlPoint2:NSPoint(x:68,y:74))
    hook.curve(to:NSPoint(x:50,y:43),controlPoint1:NSPoint(x:68,y:52),controlPoint2:NSPoint(x:50,y:54))
    hook.lineWidth=template ? 10.5 : small ? 14 : 12.6
    hook.lineCapStyle = .round
    NSGraphicsContext.saveGraphicsState()
    if !template && !small {
        context.setShadow(offset:CGSize(width:0,height:-2*s),blur:3*s,color:NSColor(srgbRed:0,green:0.1,blue:0.5,alpha:0.42).cgColor)
    }
    (template ? NSColor.black : .white).setStroke()
    hook.stroke()
    NSGraphicsContext.restoreGraphicsState()
    let y:CGFloat=25
    if side>16 {
        for i in 0..<(small || template ? 1 : 2) {
            let w:CGFloat=i==0 ? 39 : 63
            let h:CGFloat=i==0 ? 12 : 21
            let ring=NSBezierPath(ovalIn:CGRect(x:50-w/2,y:y-h/2,width:w,height:h))
            ring.lineWidth=template ? 4 : small ? 3.6 : i==0 ? 2.5 : 1.65
            (template ? NSColor.black : NSColor(srgbRed:0.76,green:0.94,blue:1,alpha:i==0 ? 0.94 : 0.52)).setStroke()
            ring.stroke()
        }
    }
    let r:CGFloat=template ? 6 : small ? 8 : 7
    let point=NSBezierPath(ovalIn:CGRect(x:50-r,y:y-r,width:2*r,height:2*r))
    if template {
        context.setBlendMode(.clear)
        NSBezierPath(ovalIn:CGRect(x:41,y:y-9,width:18,height:18)).fill()
        context.setBlendMode(.normal)
        NSColor.black.setFill(); point.fill()
    } else {
        NSGradient(starting:NSColor(srgbRed:1,green:0.22,blue:0.34,alpha:1),
                   ending:NSColor(srgbRed:1,green:0.61,blue:0.45,alpha:1))?.draw(in:point,angle:105)
        if !small { NSColor.white.withAlphaComponent(0.85).setStroke(); point.lineWidth=0.9; point.stroke() }
    }
    return bitmap.representation(using:.png,properties:[:])!
}

// The six variants share a stepped silhouette. Only the tile, hook and ping colors vary.
private func rgb(_ n:Int)->NSColor {
    NSColor(srgbRed:CGFloat(n>>16)/255,green:CGFloat((n>>8)&255)/255,blue:CGFloat(n&255)/255,alpha:1)
}

private func palette(_ icon:AppIcon)->(tile:Int,hook:Int,ping:Int)? {
    switch icon {
    case .midnight:  return (0x101C38,0xFFF7DF,0x498AFF)
    case .cream:     return (0xFFF0D6,0x272324,0xF45643)
    case .mint:      return (0x083E35,0x99F6BB,0x43E4DC)
    case .blueberry: return (0x33245C,0xE4D6FF,0xFF60B6)
    case .macintosh: return (0xE3E1D9,0x28282A,0x0956FF)
    case .glacier:   return (0xE0F2FF,0x21377B,0x048ACC)
    case .classic:   return nil
    }
}

private func drawIcon(_ icon:AppIcon,side:Int)throws->Data {
    guard let colors=palette(icon) else { return try drawMark(side) }
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:side,pixelsHigh:side,bitsPerSample:8,
                                samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)
    let context=NSGraphicsContext.current!.cgContext
    let width=CGFloat(side)
    context.clear(CGRect(x:0,y:0,width:width,height:width))
    let inset=(width*0.06).rounded()
    let edge=width-2*inset
    context.translateBy(x:inset,y:width-inset)
    context.scaleBy(x:edge/100,y:-edge/100)
    let plate=NSBezierPath(roundedRect:CGRect(x:0,y:0,width:100,height:100),xRadius:23,yRadius:23)
    let base=rgb(colors.tile)
    NSGradient(colors:[base.blended(withFraction:0.07,of:.white)!,base,
                       base.blended(withFraction:0.045,of:.black)!])?.draw(in:plate,angle:90)
    if side>32 {
        NSColor.white.withAlphaComponent(0.18).setStroke()
        plate.lineWidth=0.5
        plate.stroke()
    }

    // Align step edges to physical pixels. Use one heavier ripple at tiny sizes.
    func step(_ x:CGFloat,_ y:CGFloat,_ right:CGFloat,_ bottom:CGFloat) {
        func snap(_ v:CGFloat)->CGFloat { (v*edge/100).rounded()*100/edge }
        context.fill(CGRect(x:snap(x),y:snap(y),width:snap(right)-snap(x),height:snap(bottom)-snap(y)))
    }
    context.setShouldAntialias(false)
    context.setFillColor(rgb(colors.hook).cgColor)
    step(35,7,65,21)
    step(28,13,72,21)
    step(21,18,37,33)
    step(35,18,43,27)
    step(57,18,65,27)
    step(62,18,79,38)
    step(56,32,73,43)
    step(51,37,67,48)
    step(45,41,61,53)
    step(40,46,56,60)
    let ping=rgb(colors.ping)
    context.setFillColor(ping.cgColor)
    step(43,64,57,77)

    // Clip the rainbow to the two rings so the Macintosh dot stays solid blue.
    context.beginPath()
    func band(_ x:CGFloat,_ y:CGFloat,_ right:CGFloat,_ height:CGFloat) {
        context.addRect(CGRect(x:x,y:y,width:right-x,height:height))
        if right<50 { context.addRect(CGRect(x:100-right,y:y,width:right-x,height:height)) }
    }
    if side<=32 {
        band(22,70,36,6); band(15,75,25,8)
        band(22,81,36,6); band(32,86,68,6)
    } else {
        band(33,69,38,3); band(27,71,34,3); band(23,73,28,3)
        band(18,75,24,3); band(15,77,20,5); band(18,81,23,3)
        band(21,83,26,3); band(25,85,34,3); band(33,87,67,3)
        band(30,77,34,4); band(33,80,40,3); band(38,82,62,3)
    }
    context.clip()
    if icon == .macintosh {
        NSGradient(colors:[0x15BC47,0xFFCE00,0xFF8714,0xF23D39,0x943AC1,0x1667FF].map(rgb))?
            .draw(from:NSPoint(x:18,y:80),to:NSPoint(x:82,y:80),options:[.drawsBeforeStartingLocation,.drawsAfterEndingLocation])
    } else {
        context.fill(CGRect(x:0,y:0,width:100,height:100))
    }
    return bitmap.representation(using:.png,properties:[:])!
}

@main
struct IconGenerator {
    static func main() throws {
        let root=URL(fileURLWithPath:CommandLine.arguments[1])
        for icon in AppIcon.allCases {
            let folder=root.appendingPathComponent(icon.resource+".iconset")
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            for size in [16,32,128,256,512] {
                for scale in [1,2] {
                    let name="icon_\(size)x\(size)"+(scale==2 ? "@2x" : "")+".png"
                    try drawIcon(icon,side:size*scale).write(to:folder.appendingPathComponent(name))
                }
            }
        }
        try drawMark(72,template:true).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
    }
}
