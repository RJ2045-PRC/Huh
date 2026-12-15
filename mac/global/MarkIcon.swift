import AppKit
import ImageIO

// Freeze the resolved wheel artwork once. No library, pack or preferences are needed on replay.
enum MarkIcon {
    static let pixels=64
    static let byteLimit=24*1024
    private static let cache:NSCache<NSData,NSImage> = {
        let cache=NSCache<NSData,NSImage>()
        cache.countLimit=128
        return cache
    }()

    static func color(_ signal:String,catalog:[String])->NSColor {
        let palette:[NSColor]=[.systemYellow,.systemOrange,.systemMint,.systemCyan]
        return palette[(catalog.firstIndex(of:signal) ?? 3)%palette.count]
    }
    static func fallback(_ mark:Mark)->String {
        if mark.signal=="标注" { return "✎" }
        if SignalStyle.native.catalog.contains(mark.signal) { return mark.signal }
        return String([mark.intent?.displayName,mark.signal].compactMap { $0?.trimmingCharacters(in:.whitespacesAndNewlines) }
            .first { !$0.isEmpty }?.prefix(2) ?? "•")
    }

    private static func drawText(_ text:String,in rect:CGRect,color:NSColor) {
        let size=rect.height*(text.count==1 ? 0.86 : 0.42)
        let label=NSAttributedString(string:text,attributes:[.font:NSFont.systemFont(ofSize:size,weight:.semibold),
                                                             .foregroundColor:color])
        label.draw(at:CGPoint(x:rect.midX-label.size().width/2,y:rect.midY-label.size().height/2))
    }
    static func snapshot(_ mark:Mark,profile:WheelProfile,packs:[String:SignalPack],glyph:NativeGlyph)->Data? {
        guard let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,
            bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0),
              let context=NSGraphicsContext(bitmapImageRep:bitmap) else { return nil }
        let side=CGFloat(pixels),rect=CGRect(x:0,y:0,width:side,height:side)
        context.cgContext.translateBy(x:0,y:side)
        context.cgContext.scaleBy(x:1,y:-1)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current=NSGraphicsContext(cgContext:context.cgContext,flipped:true)
        if mark.signal=="标注" {
            drawText("✎",in:rect,color:.white)
        } else {
            let source=profile.icon(mark.signal,packs:packs)
            if let image=source.pack?.icons[source.signal] {
                context.imageInterpolation = .high
                image.draw(in:rect,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
            } else if source.pack==nil {
                let tint=color(source.signal,catalog:SignalStyle.native.catalog)
                if !glyph.draw(source.signal,in:rect.insetBy(dx:2,dy:2),color:tint,context:context.cgContext) {
                    drawText(source.signal,in:rect,color:tint)
                }
            } else {
                drawText(String(profile.intent(mark.signal).displayName.prefix(2)),in:rect,color:.white)
            }
        }
        guard let png=bitmap.representation(using:.png,properties:[:]),png.count<=byteLimit else { return nil }
        return png
    }
    static func image(_ data:Data?)->NSImage? {
        guard let data,data.count<=byteLimit else { return nil }
        let key=data as NSData
        if let hit=cache.object(forKey:key) { return hit }
        guard let source=CGImageSourceCreateWithData(key,nil),
              CGImageSourceGetType(source) as String? == "public.png",CGImageSourceGetCount(source)==1,
              let props=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let width=props[kCGImagePropertyPixelWidth] as? Int,let height=props[kCGImagePropertyPixelHeight] as? Int,
              (1...pixels).contains(width),(1...pixels).contains(height),
              let cg=CGImageSourceCreateImageAtIndex(source,0,nil) else { return nil }
        let image=NSImage(cgImage:cg,size:CGSize(width:width,height:height))
        cache.setObject(image,forKey:key)
        return image
    }

    static func draw(_ mark:Mark,in rect:CGRect) {
        if let image=image(mark.iconPNG) {
            image.draw(in:rect,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        } else {
            let tint=SignalStyle.native.catalog.contains(mark.signal) ? color(mark.signal,catalog:SignalStyle.native.catalog) : .white
            drawText(fallback(mark),in:rect,color:tint)
        }
    }
    static func backing(_ rect:CGRect) {
        let path=NSBezierPath(roundedRect:rect,xRadius:rect.height/2,yRadius:rect.height/2)
        NSColor(srgbRed:0.07,green:0.12,blue:0.19,alpha:0.96).setFill()
        path.fill()
        NSColor.white.withAlphaComponent(0.85).setStroke()
        path.lineWidth=1
        path.stroke()
    }
}
