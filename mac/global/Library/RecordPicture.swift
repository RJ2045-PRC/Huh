import AppKit
import ImageIO
import SwiftUI

enum RecordPictures {
    private final class Raster {
        let image:CGImage
        init(_ image:CGImage) { self.image=image }
    }
    private static let thumbnails:NSCache<NSURL,Raster> = {
        let cache=NSCache<NSURL,Raster>()
        cache.countLimit=4
        cache.totalCostLimit=24 * 1024 * 1024
        return cache
    }()
    private static let loader=DispatchQueue(label:"huh.record-pictures",qos:.userInitiated)

    static func source(_ group:HistoryGroup)->URL { group.id.appendingPathComponent("screen.png") }

    static func read(_ url:URL,thumbnail:Bool)->CGImage? {
        let key=url as NSURL
        if thumbnail,let raster=thumbnails.object(forKey:key) { return raster.image }
        guard let source=CGImageSourceCreateWithURL(key,[kCGImageSourceShouldCache:false] as CFDictionary) else { return nil }
        let image:CGImage?
        if thumbnail {
            image=CGImageSourceCreateThumbnailAtIndex(source,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceThumbnailMaxPixelSize:1400,
                kCGImageSourceShouldCacheImmediately:true
            ] as CFDictionary)
            if let image { thumbnails.setObject(Raster(image),forKey:key,cost:image.bytesPerRow * image.height) }
        } else {
            image=CGImageSourceCreateImageAtIndex(source,0,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary)
        }
        return image
    }

    static func load(_ url:URL,thumbnail:Bool) async -> CGImage? {
        await withCheckedContinuation { continuation in
            loader.async { continuation.resume(returning:read(url,thumbnail:thumbnail)) }
        }
    }
}

// Keep the same numbered locations in the library, viewer and exported image.
struct RecordMark {
    let mark:Mark
    let badge:CGRect
    private let historical:Bool
    private static let attributes:[NSAttributedString.Key:Any]=[
        .font:NSFont.monospacedDigitSystemFont(ofSize:11,weight:.semibold),.foregroundColor:NSColor.white
    ]
    private static func label(_ index:Int,_ count:Int,historical:Bool)->NSString {
        ((historical ? L("旧","Old ") : "")+String(index+1)+(count>1 ? " ×"+String(count) : "")) as NSString
    }
    private static func badgeSize(_ mark:Mark,_ index:Int,historical:Bool)->CGSize {
        let width=ceil(label(index,mark.count,historical:historical).size(withAttributes:attributes).width)+34
        return CGSize(width:width,height:26)
    }
    static func badgeImage(_ mark:Mark,index:Int)->NSImage {
        let size=badgeSize(mark,index,historical:false)
        return NSImage(size:size,flipped:true) { _ in
            RecordMark(mark:mark,badge:CGRect(origin:.zero,size:size),historical:false).drawBadge(index)
            return true
        }
    }

    static func layout(_ group:HistoryGroup,within bounds:CGRect,indices:[Int]?=nil)->[RecordMark] {
        var result=[RecordMark]()
        for (i,mark) in group.marks.enumerated() {
            result.append(placed(mark,index:indices?[i] ?? i,within:bounds,previous:result))
        }
        return result
    }
    static func placed(_ mark:Mark,index:Int,within bounds:CGRect,previous:[RecordMark],historical:Bool=false)->RecordMark {
        let box=mark.selected.rect
        let size=badgeSize(mark,index,historical:historical)
        let width=size.width, height=size.height
        let x=max(bounds.minX,min(bounds.maxX-width,mark.point.x-width/2))
        // Keep the badge near its Ping, including when the selected region fills the screen.
        let above=max(mark.point.y-48,min(box.minY-3,mark.point.y-8)-height)
        let below=min(mark.point.y+20,max(box.maxY+3,mark.point.y+8))
        let y=max(bounds.minY,min(bounds.maxY-height,above>=bounds.minY ? above : below))
        let first=CGRect(x:x,y:y,width:width,height:height)
        func available(_ rect:CGRect)->Bool {
            bounds.contains(rect) && !previous.contains { $0.badge.insetBy(dx:-1,dy:-1).intersects(rect) }
        }
        if available(first) { return RecordMark(mark:mark,badge:first,historical:historical) }
        // Search surrounding rows too when several targets share a corner.
        let columns=min(previous.count+1,Int(bounds.width/(width+3))+1)
        let rows=min(previous.count+1,Int(bounds.height/(height+3))+1)
        for row in 0...rows {
            for dy in (row==0 ? [0] : [row,-row]) {
                for col in 0...columns {
                    for dx in (col==0 ? [0] : [col,-col]) {
                        let rect=first.offsetBy(dx:CGFloat(dx)*(width+3),dy:CGFloat(dy)*(height+3))
                        if available(rect) { return RecordMark(mark:mark,badge:rect,historical:historical) }
                    }
                }
            }
        }
        return RecordMark(mark:mark,badge:first,historical:historical)
    }
    func draw(_ index:Int,selected:Int?) {
        let active=selected==index
        let path=NSBezierPath(roundedRect:mark.selected.rect,xRadius:3,yRadius:3)
        NSColor.black.withAlphaComponent(0.78).setStroke()
        path.lineWidth=active ? 4 : 2.5
        path.stroke()
        NSColor.white.withAlphaComponent(active ? 1 : 0.9).setStroke()
        path.lineWidth=active ? 2.5 : 1
        path.stroke()
        func dot(_ point:CGPoint) {
            let path=NSBezierPath(ovalIn:CGRect(x:point.x-2.5,y:point.y-2.5,width:5,height:5))
            NSColor.white.setFill(); path.fill()
            NSColor.black.withAlphaComponent(0.8).setStroke(); path.lineWidth=1; path.stroke()
        }
        dot(mark.point)
        mark.repeats?.forEach { dot($0.point) }
        drawBadge(index)
    }
    private func drawBadge(_ index:Int) {
        MarkIcon.backing(badge)
        MarkIcon.draw(mark,in:CGRect(x:badge.minX+3,y:badge.minY+2,width:22,height:22))
        let text=Self.label(index,mark.count,historical:historical)
        text.draw(at:CGPoint(x:badge.minX+27,y:badge.midY-text.size(withAttributes:Self.attributes).height/2),
                  withAttributes:Self.attributes)
    }
}

private struct RecordArtwork:NSViewRepresentable {
    let group:HistoryGroup
    let image:CGImage
    let allowed:Set<Int>?
    let selected:Int
    let shown:Bool
    func makeNSView(context:Context)->RecordPictureCanvas {
        RecordPictureCanvas(group,interactiveZoom:false)
    }
    func updateNSView(_ view:RecordPictureCanvas,context:Context) {
        view.image=image
        view.update(group)
        view.allowed=allowed
        view.selected=selected
        view.previewNotes=group.marks.map { $0.note.isEmpty ? $0.selected.displayText : $0.note }
        view.previewVisible=shown
        view.onOpen={ [weak view] in (view?.window as? LibraryWindow)?.showRecordPicture(group) }
    }
}

struct RecordThumbnail:View {
    let group:HistoryGroup
    let visible:Bool
    var allowed:Set<Int>?=nil
    var selected:Int=0
    @ViewState private var shown=true
    @ViewState private var image:CGImage?
    @ViewState private var loaded=false
    var body:some View {
        Group {
            if visible,let image {
                RecordArtwork(group:group,image:image,allowed:allowed,selected:selected,shown:shown)
                    .overlay(alignment:.topTrailing) {
                        Button { shown.toggle() } label:{
                            Image(systemName:shown ? "eye" : "eye.slash").frame(width:28,height:28)
                        }.buttonStyle(.plain).background(.regularMaterial,in:Circle()).padding(8)
                            .help(shown ? L("隐藏标注","Hide marks") : L("显示标注","Show marks"))
                    }
            } else {
                Color.clear.overlay {
                    if visible {
                        if loaded { Text(L("原图不可用","Image unavailable")).foregroundStyle(.secondary) }
                        else { ProgressView().controlSize(.small) }
                    }
                }
            }
        }.task(id:visible) {
            guard visible,!loaded else { return }
            let raster=await RecordPictures.load(RecordPictures.source(group),thumbnail:true)
            guard !Task.isCancelled else { return }
            image=raster
            loaded=true
        }
    }
}

struct RecordCamera {
    // Zoom is measured in display points per image pixel.
    private(set) var fit=true
    private(set) var scale:CGFloat=1
    private(set) var origin=CGPoint.zero

    private func fitScale(_ pixels:CGSize,in viewport:CGSize)->CGFloat {
        min(viewport.width/pixels.width,viewport.height/pixels.height)
    }
    private mutating func constrain(_ pixels:CGSize,in viewport:CGSize) {
        let size=CGSize(width:pixels.width*scale,height:pixels.height*scale)
        origin.x=size.width<=viewport.width ? (viewport.width-size.width)/2 : max(viewport.width-size.width,min(0,origin.x))
        origin.y=size.height<=viewport.height ? (viewport.height-size.height)/2 : max(viewport.height-size.height,min(0,origin.y))
    }
    mutating func layout(_ pixels:CGSize,in viewport:CGSize,previous:CGSize) {
        if fit { scale=fitScale(pixels,in:viewport) }
        else {
            origin.x+=(viewport.width-previous.width)/2
            origin.y+=(viewport.height-previous.height)/2
        }
        constrain(pixels,in:viewport)
    }
    mutating func showFit(_ pixels:CGSize,in viewport:CGSize) {
        fit=true
        layout(pixels,in:viewport,previous:viewport)
    }
    mutating func zoom(to target:CGFloat,around point:CGPoint,pixels:CGSize,in viewport:CGSize,backing:CGFloat) {
        let next=max(min(fitScale(pixels,in:viewport),1/backing),min(8/backing,target))
        origin.x=point.x-(point.x-origin.x)*next/scale
        origin.y=point.y-(point.y-origin.y)*next/scale
        fit=false
        scale=next
        constrain(pixels,in:viewport)
    }
    mutating func pan(_ delta:CGPoint,pixels:CGSize,in viewport:CGSize) {
        origin.x+=delta.x; origin.y+=delta.y
        constrain(pixels,in:viewport)
    }
    func rect(for pixels:CGSize)->CGRect {
        CGRect(origin:origin,size:CGSize(width:pixels.width*scale,height:pixels.height*scale))
    }
}

private final class RecordMarkLayer:NSView {
    private var marks:[RecordMark]
    private var revision:UUID?
    var allowed:Set<Int>? { didSet { if allowed != oldValue { needsDisplay=true } } }
    var all=true { didSet { needsDisplay=true } }
    var hover:Int? { didSet { if hover != oldValue { needsDisplay=true } } }
    var highlight:CGRect? { didSet { if highlight != oldValue { needsDisplay=true } } }
    func update(_ group:HistoryGroup) {
        guard group.revision != revision else { return }
        revision=group.revision
        marks=RecordMark.layout(group,within:CGRect(origin:.zero,size:screen))
        hover=nil
        needsDisplay=true
    }
    let screen:CGSize
    var selectedMark:Mark? { marks.indices.contains(selected) ? marks[selected].mark : nil }
    var selected=0 { didSet { if selected != oldValue { needsDisplay=true } } }
    var artwork=CGRect.zero { didSet { if artwork != oldValue { needsDisplay=true } } }
    override var isFlipped:Bool { true }

    init(_ group:HistoryGroup) {
        revision=group.revision
        screen=group.capture.screen
        marks=RecordMark.layout(group,within:CGRect(origin:.zero,size:screen))
        super.init(frame:.zero)
        wantsLayer=true
        setAccessibilityElement(false)
    }
    required init?(coder:NSCoder) { nil }
    override func hitTest(_ point:NSPoint)->NSView? { nil }

    private var scaleX:CGFloat { artwork.width/screen.width }
    private var scaleY:CGFloat { artwork.height/screen.height }
    func badge(for mark:Mark,index:Int?)->CGRect {
        if let index,marks.indices.contains(index) { return marks[index].badge }
        return RecordMark.placed(mark,index:marks.count,within:CGRect(origin:.zero,size:screen),previous:marks).badge
    }
    func project(_ rect:CGRect)->CGRect {
        CGRect(origin:project(rect.origin),size:CGSize(width:rect.width*scaleX,height:rect.height*scaleY))
    }
    func project(_ point:CGPoint)->CGPoint {
        CGPoint(x:artwork.minX+point.x*scaleX,y:artwork.minY+point.y*scaleY)
    }
    func location(_ point:CGPoint,clamped:Bool=false)->CGPoint? {
        guard clamped || artwork.contains(point),scaleX.isFinite,scaleY.isFinite,scaleX>0,scaleY>0 else { return nil }
        return CGPoint(x:min(screen.width,max(0,(point.x-artwork.minX)/scaleX)),
                       y:min(screen.height,max(0,(point.y-artwork.minY)/scaleY)))
    }
    func index(at point:CGPoint,includeTarget:Bool=false)->Int? {
        guard let local=location(point) else { return nil }
        if allowed?.contains(selected) != false, marks.indices.contains(selected),marks[selected].badge.contains(local) { return selected }
        if let hit=marks.indices.reversed().first(where:{ allowed?.contains($0) != false && marks[$0].badge.contains(local) }) { return hit }
        guard includeTarget else { return nil }
        let radius=7/scaleX
        return marks.indices.reversed().first { i in
            guard allowed?.contains(i) != false else { return false }
            let m=marks[i].mark
            func near(_ p:CGPoint)->Bool { hypot(local.x-p.x,local.y-p.y)<=radius }
            return near(m.point) || m.repeats?.contains(where:{ near($0.point) })==true || m.selected.rect.contains(local)
        }
    }
    override func draw(_ dirtyRect:NSRect) {
        guard screen.width>0,screen.height>0 else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        var transform=AffineTransform(translationByX:artwork.minX,byY:artwork.minY)
        transform.scale(x:scaleX,y:scaleY)
        (transform as NSAffineTransform).concat()
        if let highlight {
            let path=NSBezierPath(roundedRect:highlight,xRadius:3,yRadius:3)
            NSColor.systemBlue.withAlphaComponent(0.15).setFill(); path.fill()
            NSColor.systemBlue.setStroke(); path.lineWidth=1.5/scaleX; path.stroke()
        }
        if all {
            for i in marks.indices where i != selected { drawMark(i) }
            if marks.indices.contains(selected) { drawMark(selected) }
        } else if let hover,marks.indices.contains(hover) { drawMark(hover) }
    }
    private func drawMark(_ index:Int) {
        if allowed?.contains(index) != false { marks[index].draw(index,selected:selected) }
    }

}

private final class RecordPictureCanvas:NoteCanvas {
    private let zoomable:Bool
    private let marks:RecordMarkLayer
    private let photo=CALayer()
    private var camera=RecordCamera()
    private var lastSize=CGSize.zero
    private var clickStart:CGPoint?
    private var lastDrag:CGPoint?
    private var actualRequested=false
    var onOpen:(()->Void)?
    var onSelect:((Int)->Void)?
    var onZoom:(()->Void)?
    var missing=false { didSet { needsDisplay=true } }
    var previewNotes=[String]()
    var previewVisible=true { didSet { marks.isHidden = !previewVisible; if !previewVisible { toolTip=nil } } }
    var showsMarks=true { didSet { marks.isHidden=false; marks.all=showsMarks; setHover(nil) } }
    var prefs:Preferences?
    var onEdit:((Int)->Void)?
    var onAdd:((Pick)->Void)?
    var onHover:((Int?)->Void)?
    var onFinishTyping:(()->Bool)?
    var clusters=[Cluster]()
    var controls=[CGRect]()
    var boxKey=false
    var boxed=false
    var allowed:Set<Int>? {
        get { marks.allowed }
        set { marks.allowed=newValue }
    }
    override var noteTarget:(text:String,point:CGPoint)? {
        guard zoomable,image != nil,!editing,clickStart==nil,let mark=marks.selectedMark else { return nil }
        return (mark.note,marks.project(mark.point))
    }
    override var activeText:NSTextView? { editing ? card?.field.currentEditor() as? NSTextView : nil }
    override func beginNote() { onEdit?(selected) }
    var editing=false
    private(set) var card:MarkCard?
    private var anchor=CGPoint.zero
    private var anchorBadge=CGRect.zero
    func show(_ next:MarkCard,for mark:Mark) {
        hideCard()
        anchor=mark.point
        anchorBadge=marks.badge(for:mark,index:next.index)
        card=next
        addSubview(next)
        positionCard()
    }
    func hideCard() {
        card?.removeFromSuperview()
        card=nil
    }
    private func positionCard() {
        card?.place(near:marks.project(anchor),avoiding:marks.project(anchorBadge),in:bounds)
    }
    private var pick:Pick?
    private var wheel:GlassWheel?
    private var sizing:WheelSizing?
    private var panning=false
    private var boxing=false
    private var lastSignal:String?
    func update(_ group:HistoryGroup) { marks.update(group) }
    func indicate(_ mark:Mark?) { marks.highlight=mark?.selected.rect }
    func reveal(_ index:Int?) { marks.hover=index }
    private func setHover(_ i:Int?) {
        guard !editing else { return }
        marks.hover=i
        onHover?(i)
    }
    override var acceptsFirstResponder:Bool { zoomable }
    override func acceptsFirstMouse(for event:NSEvent?)->Bool { !zoomable }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard trackingAreas.isEmpty else { return }
        addTrackingArea(NSTrackingArea(rect:.zero,options:[.activeInKeyWindow,.mouseMoved,.mouseEnteredAndExited,.inVisibleRect],owner:self))
    }
    override func mouseExited(with event:NSEvent) {
        if !editing,pick==nil { setHover(nil); marks.highlight=nil }
    }
    private func target(at point:CGPoint)->Pick? {
        guard let p=marks.location(point) else { return nil }
        let hit=PointSelection(at:p,groups:clusters,controls:controls)
        if let target=hit.target { return Pick(target:target,context:hit.context,point:p,signal:"标注") }
        let rect=CGRect(x:p.x-10,y:p.y-10,width:20,height:20).intersection(CGRect(origin:.zero,size:marks.screen))
        return Pick(target:Target(rect:rect,text:"画面位置",kind:"位置"),context:"",point:p,signal:"标注")
    }
    func waitForPointer() { marks.isHidden=true }
    override func mouseMoved(with event:NSEvent) {
        if !zoomable {
            let i=marks.index(at:convert(event.locationInWindow,from:nil),includeTarget:true)
            toolTip=previewVisible ? i.flatMap { previewNotes.indices.contains($0) ? previewNotes[$0] : nil } : nil
            return
        }
        guard !editing,clickStart==nil else { return }
        marks.isHidden=false
        let point=convert(event.locationInWindow,from:nil)
        if card?.containsApproach(point)==true { return }
        let index=marks.index(at:point,includeTarget:true)
        guard allowsPreview(at:point,index:index) else { return }
        setHover(index)
        if index != nil { card?.approach(from:point) }
        let candidate=index==nil ? target(at:point) : nil
        marks.highlight=candidate?.target.kind=="位置" ? nil : candidate?.target.rect
    }
    var selected:Int {
        get { marks.selected }
        set { marks.selected=newValue }
    }
    var image:CGImage? {
        didSet {
            if image === oldValue { return }
            photo.contents=image
            camera=RecordCamera()
            needsLayout=true
            needsDisplay=true
        }
    }
    private var pixels:CGSize { image.map { CGSize(width:$0.width,height:$0.height) } ?? .zero }
    private var backing:CGFloat { window?.backingScaleFactor ?? 1 }
    private var center:CGPoint { CGPoint(x:bounds.midX,y:bounds.midY) }
    var fit:Bool { camera.fit }
    var isActualSize:Bool { !fit && abs(camera.scale*backing-1)<0.0001 }
    override var isFlipped:Bool { true }

    init(_ group:HistoryGroup,interactiveZoom:Bool) {
        zoomable=interactiveZoom
        marks=RecordMarkLayer(group)
        super.init(frame:.zero)
        wantsLayer=true
        layer?.masksToBounds=true
        if zoomable { layer?.backgroundColor=NSColor(white:0.10,alpha:1).cgColor }
        photo.actions=["bounds":NSNull(),"position":NSNull(),"contents":NSNull()]
        photo.minificationFilter = .linear
        layer?.addSublayer(photo)
        addSubview(marks)
        if !zoomable {
            setAccessibilityElement(true)
            setAccessibilityRole(.button)
            setAccessibilityLabel(L("放大标注图","Enlarge image"))
        }
    }
    required init?(coder:NSCoder) { nil }

    override func layout() {
        super.layout()
        guard image != nil,bounds.width>0,bounds.height>0 else { return }
        let viewport=bounds.size
        camera.layout(pixels,in:viewport,previous:lastSize)
        lastSize=viewport
        positionArtwork()
    }
    private func positionArtwork() {
        if !editing { marks.highlight=nil }
        let rect=camera.rect(for:pixels)
        // AppKit views are flipped. The backing layer uses the window's layer geometry.
        photo.frame=layer?.isGeometryFlipped == true ? rect :
            CGRect(x:rect.minX,y:bounds.height-rect.maxY,width:rect.width,height:rect.height)
        // Keep the annotation backing surface bounded by the viewport at every zoom level.
        if marks.frame != bounds { marks.frame=bounds }
        marks.artwork=rect
        positionCard()
    }
    override func draw(_ dirtyRect:NSRect) {
        guard zoomable,image==nil else { return }
        let title=missing ? L("原图不可用","Image unavailable") : L("正在加载原图","Loading image")
        let style:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:14),.foregroundColor:NSColor.white]
        let size=(title as NSString).size(withAttributes:style)
        (title as NSString).draw(at:CGPoint(x:bounds.midX-size.width/2,y:bounds.midY-size.height/2),withAttributes:style)
    }
    func showFit() {
        guard image != nil else { return }
        actualRequested=false
        camera.showFit(pixels,in:bounds.size)
        positionArtwork()
        onZoom?()
    }
    func showActual(around point:CGPoint?=nil) {
        actualRequested=true
        zoom(to:1/backing,around:point ?? center)
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if actualRequested { showActual() }
    }
    private func zoom(to scale:CGFloat,around point:CGPoint) {
        guard image != nil,bounds.width>0,bounds.height>0,camera.scale>0 else { return }
        camera.zoom(to:scale,around:point,pixels:pixels,in:bounds.size,backing:backing)
        positionArtwork()
        onZoom?()
    }
    private func pan(_ dx:CGFloat,_ dy:CGFloat) {
        guard image != nil else { return }
        camera.pan(CGPoint(x:dx,y:dy),pixels:pixels,in:bounds.size)
        positionArtwork()
    }
    override func magnify(with event:NSEvent) {
        guard zoomable else { super.magnify(with:event); return }
        actualRequested=false
        zoom(to:camera.scale*max(0.1,1+event.magnification),around:convert(event.locationInWindow,from:nil))
    }
    override func scrollWheel(with event:NSEvent) {
        guard zoomable else { super.scrollWheel(with:event); return }
        pan(event.scrollingDeltaX,event.scrollingDeltaY)
    }
    func cancelGesture() {
        wheel?.dismiss(); wheel=nil; sizing=nil
        clickStart=nil; lastDrag=nil; pick=nil; marks.highlight=nil
        boxing=false; panning=false
    }
    override func mouseDown(with event:NSEvent) {
        guard onFinishTyping?() != false else { return }
        resumePreviews()
        hideCard()
        cancelGesture()
        let point=convert(event.locationInWindow,from:nil)
        clickStart=point
        guard zoomable else { return }
        marks.isHidden=false
        window?.makeFirstResponder(self)
        boxing=boxKey
        if boxing { boxed=true }
        panning = !boxing && (event.modifierFlags.contains(.option) || !camera.fit || prefs?.wheelActive != true)
        pick=target(at:point)
        if !panning,!boxing,let prefs {
            sizing=WheelSizing(style:prefs.profile.geometry,screen:bounds.size,step:prefs.wheelSizeStep)
        }
    }
    override func mouseDragged(with event:NSEvent) {
        guard zoomable,let clickStart else { return }
        let point=convert(event.locationInWindow,from:nil)
        let previous=lastDrag ?? clickStart
        let distance=hypot(point.x-clickStart.x,point.y-clickStart.y)
        guard lastDrag != nil || distance>3 else { return }
        lastDrag=point
        if panning { pan(point.x-previous.x,point.y-previous.y); return }
        guard var target=pick else { return }
        if boxing,let end=marks.location(point,clamped:true) {
            let r=CGRect(x:target.point.x,y:target.point.y,width:end.x-target.point.x,height:end.y-target.point.y).standardized
            if r.width>3 && r.height>3 {
                target.target=Target(rect:r,text:"手动框选",kind:"区域")
                pick=Pick(target:target.target,context:"",point:target.point,signal:"标注")
                marks.highlight=r
            }
        } else if let sizing,let prefs,let image,wheel != nil || distance>=sizing.openingDistance {
            if wheel==nil {
                let view=GlassWheel(pack:prefs.pack,profile:prefs.profile,look:prefs.wheelAppearance,point:clickStart,
                                    screen:bounds.size,image:image,glyph:prefs.nativeGlyph,motion:prefs.wheelMotion,
                                    packs:prefs.packs,sizing:sizing)
                addSubview(view); view.present(); wheel=view
            }
            let signal=sizing.direction(from:clickStart,to:point).map { prefs.profile.order[$0] } ?? ""
            if !signal.isEmpty && signal != target.signal { prefs.tick() }
            target.signal=signal
            wheel?.select(signal); pick=target; marks.highlight=target.target.rect
        }
    }
    override func mouseUp(with event:NSEvent) {
        defer {
            clickStart=nil; lastDrag=nil; pick=nil; sizing=nil; boxing=false
            wheel?.dismiss(); wheel=nil
            if !editing { marks.highlight=nil }
        }
        guard clickStart != nil,image != nil else { return }
        let point=convert(event.locationInWindow,from:nil)
        if !zoomable {
            if camera.rect(for:pixels).contains(point) { onOpen?() }
            return
        }
        guard var pick else { return }
        func ping(_ target:Pick) {
            lastSignal=target.signal
            onAdd?(target)
            if selected>=0 { suppressPreview(after:selected,at:point) }
        }
        if lastDrag != nil {
            mouseDragged(with:event)
            if let current=self.pick,wheel != nil,!current.signal.isEmpty {
                ping(current)
            } else if boxing,let current=self.pick,current.target.text=="手动框选" { onAdd?(current) }
        } else if event.modifierFlags.contains(.shift),let prefs,prefs.wheelActive,
                  let signal=lastSignal ?? prefs.profile.firstSignal {
            pick.signal=signal; ping(pick)
        } else if let index=marks.index(at:point,includeTarget:true) {
            onSelect?(index)
            if event.clickCount>=2 { onEdit?(index) }
        } else if event.clickCount>=2 {
            if isActualSize { showFit() } else { showActual(around:point) }
        } else if !boxing {
            onAdd?(pick)
        }
    }
    override func accessibilityPerformPress()->Bool {
        guard let onOpen else { return false }
        onOpen()
        return true
    }
}

final class RecordPictureWindow:EditingWindow {
    private(set) var editor:PictureEditor
    private(set) var reader:PictureReader?
    private let shell=NSView()
    private var rail:NSView?
    private var edge:NSLayoutConstraint?
    private var edits=[URL:(revision:UUID,draft:Draft)]()
    private var prefs:Preferences?
    func attachLibrary(_ history:HistoryList) {
        let initial=frame
        contentMinSize=CGSize(width:min(640,initial.width),height:min(330,initial.height))
        let book=PictureReader(history:history,viewer:self)
        reader=book
        contentView=shell
        let side=NSHostingView(rootView:ReaderSidebar(book:book,history:history))
        side.sizingOptions=[]
        side.translatesAutoresizingMaskIntoConstraints=false
        shell.addSubview(side)
        rail=side
        edge=side.widthAnchor.constraint(equalToConstant:0)
        NSLayoutConstraint.activate([edge!,side.leadingAnchor.constraint(equalTo:shell.leadingAnchor),
            side.topAnchor.constraint(equalTo:shell.topAnchor),side.bottomAnchor.constraint(equalTo:shell.bottomAnchor)])
        side.isHidden=true
        installPage()
        setFrame(initial,display:false)
    }
    func toggleSidebar() {
        guard let rail else { return }
        if rail.isHidden && shell.bounds.width<820 {
            guard let visible=screen?.visibleFrame,visible.width>=820 else { NSSound.beep(); return }
            var larger=frame
            larger.size.width=820
            larger.origin.x=max(visible.minX,min(visible.maxX-820,larger.midX-410))
            setFrame(larger,display:true)
        }
        rail.isHidden.toggle()
        contentMinSize.width=rail.isHidden ? 640 : 820
        edge?.constant=rail.isHidden ? 0 : 194
        shell.layoutSubtreeIfNeeded()
    }
    func showPage(_ next:HistoryGroup,reset:Bool=false) {
        if next.id != recordID || next.revision != group.revision || reset {
            let show=editor.canvas.showsMarks
            // Preserve undo per page, without retaining decoded page images.
            if let revision=group.revision,editor.draft.canUndo { edits[group.id]=(revision,editor.draft) }
            else { edits[group.id]=nil }
            editor.stop()
            editor.root.removeFromSuperview()
            editor=PictureEditor(group:next,selected:-1,prefs:prefs)
            if let saved=edits.removeValue(forKey:next.id),saved.revision==next.revision {
                editor.draft=saved.draft
                editor.draft.select(nil)
            }
            editor.setDisplayMarks(show)
            installPage()
        } else { reader?.filterMarks() }
    }
    private func installPage() {
        guard let reader,let rail else { return }
        title=group.sources+" · "+group.capture.date.formatted(date:.abbreviated,time:.shortened)
        editor.canChange=canChange
        editor.onSelection=onSelection
        editor.onChange={ [weak reader] in reader?.commit($0) }
        editor.installNavigation(NSHostingView(rootView:ReaderControls(book:reader,history:reader.history)))
        let root=editor.root
        root.translatesAutoresizingMaskIntoConstraints=false
        shell.addSubview(root)
        NSLayoutConstraint.activate([root.leadingAnchor.constraint(equalTo:rail.trailingAnchor),
            root.trailingAnchor.constraint(equalTo:shell.trailingAnchor),root.topAnchor.constraint(equalTo:shell.topAnchor),
            root.bottomAnchor.constraint(equalTo:shell.bottomAnchor)])
        reader.filterMarks()
        shell.layoutSubtreeIfNeeded()
    }
    var group:HistoryGroup { editor.group }
    var recordID:URL { editor.recordID }
    var onChange:((HistoryGroup)->Void)? { didSet { editor.onChange=onChange } }
    var onSelection:((Int)->Void)? { didSet { editor.onSelection=onSelection } }
    var canChange:()->Bool={true} { didSet { editor.canChange=canChange } }
    var onClose:((Bool)->Void)?
    static func frame(in visible:CGRect)->CGRect {
        visible.insetBy(dx:visible.width*0.05,dy:visible.height*0.05)
    }
    init(group:HistoryGroup,selected:Int,on screen:NSScreen?,prefs:Preferences?=nil) {
        self.prefs=prefs
        editor=PictureEditor(group:group,selected:selected,prefs:prefs)
        let available=(screen ?? NSScreen.main)?.visibleFrame ?? CGRect(x:0,y:0,width:1120,height:740)
        super.init(contentRect:.zero,styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
        let initial=Self.frame(in:available)
        setFrame(initial,display:false)
        contentMinSize=CGSize(width:min(540,initial.width),height:min(230,initial.height))
        isReleasedWhenClosed=false
        acceptsMouseMovedEvents=true
        title=group.title
        contentView=editor.root
    }
    required init?(coder:NSCoder) { nil }
    override func close() {
        guard editor.finishTyping() else { return }
        editor.stop()
        let wasKey=isKeyWindow
        super.close()
        onClose?(wasKey)
    }
    @objc func undo(_ sender:Any?) { editor.undo(sender) }
    override func performKeyEquivalent(with event:NSEvent)->Bool {
        if !(firstResponder is NSTextView),event.modifierFlags.intersection([.command,.option,.control,.shift]) == .command,
           event.keyCode==6 { undo(nil); return true }
        return super.performKeyEquivalent(with:event)
    }
    override func sendEvent(_ event:NSEvent) {
        let canvas=editor.canvas
        if event.type == .keyUp,event.keyCode==49,canvas.boxKey {
            canvas.boxKey=false
            if !canvas.boxed { close() }
            return
        }
        if event.type == .keyDown,!(firstResponder is NSTextView),
           event.modifierFlags.intersection([.command,.option,.control]).isEmpty {
            switch event.keyCode {
            case 53:
                if !event.isARepeat {
                    if canvas.editing { editor.cancelTyping() }
                    else if canvas.card != nil { editor.dismissCard() }
                    else { close() }
                }
                return
            case 49:
                if !event.isARepeat { canvas.boxKey=true; canvas.boxed=false }
                return
            case 123,116:
                reader?.step(-1); return
            case 124,121:
                reader?.step(1); return
            case 51,117:
                if !event.isARepeat { editor.deleteSelected() }
                return
            case 36,76:
                editor.editSelected(); return
            default:
                if canvas.handleNoteKey(event) { return }
            }
        }
        super.sendEvent(event)
    }
}

@MainActor final class PictureEditor:NSObject,NSTextFieldDelegate {
    let root=NSView()
    private(set) var group:HistoryGroup
    fileprivate var draft:Draft
    private var editBase:Draft?
    private var pendingMark:Mark?
    fileprivate let field=NSTextField()
    private let editButton=NSButton(title:L("编辑","Edit"),target:nil,action:nil)
    private let deleteButton=NSButton(image:NSImage(systemSymbolName:"trash",accessibilityDescription:L("删除批注","Delete mark"))!,target:nil,action:nil)
    private let undoButton=NSButton(image:NSImage(systemSymbolName:"arrow.uturn.backward",accessibilityDescription:L("撤销","Undo"))!,target:nil,action:nil)
    private var failed=false
    var onChange:((HistoryGroup)->Void)?
    var canChange:()->Bool={ true }
    var recordID:URL { group.id }
    fileprivate let canvas:RecordPictureCanvas
    private let sizing=NSSegmentedControl(labels:[L("适应窗口","Fit"),L("原始像素","Actual pixels")],trackingMode:.selectOne,target:nil,action:nil)
    private let showMarks=NSButton(checkboxWithTitle:L("显示全部批注","Show all marks"),target:nil,action:nil)
    private let note=NSTextField(labelWithString:"")
    private var loadTask:Task<Void,Never>?
    var onSelection:((Int)->Void)?

    init(group:HistoryGroup,selected:Int,prefs:Preferences?) {
        self.group=group
        draft=Draft(marks:group.marks)
        canvas=RecordPictureCanvas(group,interactiveZoom:true)
        super.init()
        sizing.target=self; sizing.action=#selector(changeSize)
        sizing.selectedSegment=0
        sizing.setContentHuggingPriority(.required,for:.horizontal)
        showMarks.target=self; showMarks.action=#selector(toggleMarks)
        showMarks.state = .on
        showMarks.setContentHuggingPriority(.required,for:.horizontal)
        note.lineBreakMode = .byTruncatingTail
        note.textColor = .secondaryLabelColor
        note.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        note.setContentHuggingPriority(.init(1),for:.horizontal)
        for button in [editButton,deleteButton,undoButton] {
            button.target=self
            button.bezelStyle = .accessoryBarAction
            button.setContentHuggingPriority(.required,for:.horizontal)
        }
        editButton.action=#selector(editSelected)
        deleteButton.action=#selector(deleteSelected)
        undoButton.action=#selector(undo(_:))
        editButton.toolTip=L("编辑所选批注  ↵","Edit selected mark  ↵")
        deleteButton.toolTip=L("删除所选批注  ⌫","Delete selected mark  ⌫")
        undoButton.toolTip=L("撤销  ⌘Z","Undo  ⌘Z")
        let toolbar=NSStackView(views:[sizing,showMarks,note,editButton,deleteButton,undoButton])
        toolbar.distribution = .fill
        toolbar.edgeInsets=NSEdgeInsets(top:8,left:12,bottom:8,right:12)
        toolbar.spacing=12

        root.addSubview(toolbar); root.addSubview(canvas)
        toolbar.translatesAutoresizingMaskIntoConstraints=false
        canvas.translatesAutoresizingMaskIntoConstraints=false
        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo:root.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo:root.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo:root.trailingAnchor),
            canvas.topAnchor.constraint(equalTo:toolbar.bottomAnchor),
            canvas.leadingAnchor.constraint(equalTo:root.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo:root.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo:root.bottomAnchor)
        ])

        canvas.onZoom={ [weak self] in
            guard let self else { return }
            sizing.selectedSegment=canvas.fit ? 0 : (canvas.isActualSize ? 1 : -1)
        }
        canvas.prefs=prefs
        canvas.onSelect={ [weak self] i in
            self?.select(i)
            self?.preview(i)
        }
        canvas.onHover={ [weak self] i in
            guard let self else { return }
            canvas.reveal(i ?? draft.selection)
            if let i { preview(i) }
            else if canvas.card?.index != draft.selection { canvas.hideCard() }
            display(i)
            updateButtons()
        }
        canvas.onEdit={ [weak self] index in self?.editMark(index) }
        canvas.onAdd={ [weak self] in self?.add($0) }
        canvas.onFinishTyping={ [weak self] in self?.finishTyping() ?? true }
        field.delegate=self
        field.font = .systemFont(ofSize:15)
        field.bezelStyle = .roundedBezel
        select(selected)
        sizing.isEnabled=false
        let url=RecordPictures.source(group)
        loadTask=Task { [weak self] in
            let image=await RecordPictures.load(url,thumbnail:false)
            guard !Task.isCancelled,let self else { return }
            canvas.image=image
            canvas.missing=image==nil
            sizing.isEnabled=image != nil
            updateButtons()
            if let image {
                let size=group.capture.screen
                DispatchQueue.global(qos:.userInitiated).async { [weak self] in
                    guard self != nil else { return }
                    let boxes=ControlBoxes.detect(image,size:size)
                    DispatchQueue.main.async { [weak self] in self?.canvas.controls=boxes }
                    guard self != nil else { return }
                    let clusters=(try? Recognition.recognize(image,size:size)) ?? []
                    DispatchQueue.main.async { [weak self] in self?.canvas.clusters=clusters }
                }
            }
        }
    }

    func stop() {
        canvas.hideCard()
        canvas.cancelGesture()
        loadTask?.cancel()
        loadTask=nil
        canvas.image=nil
    }
    func setDisplayMarks(_ show:Bool) {
        showMarks.state=show ? .on : .off
        canvas.showsMarks=show
    }
    func filter(_ ids:Set<Int>?) {
        canvas.allowed=ids
        if let i=canvas.card?.index ?? draft.selection,ids?.contains(i)==false,!canvas.editing {
            dismissCard()
        }
    }
    func installNavigation(_ bar:NSView) {
        let stack=root.subviews[0] as! NSStackView
        stack.removeArrangedSubview(editButton); editButton.removeFromSuperview()
        stack.removeArrangedSubview(deleteButton); deleteButton.removeFromSuperview()
        stack.insertArrangedSubview(bar,at:0)
        stack.insertArrangedSubview(NSView(),at:1)
        stack.spacing=8
        bar.setContentHuggingPriority(.required,for:.horizontal)
        note.isHidden=true
        canvas.waitForPointer()
    }
    @objc private func changeSize() {
        guard finishTyping() else { return }
        if sizing.selectedSegment==0 { canvas.showFit() } else { canvas.showActual() }
    }
    @objc private func toggleMarks() {
        if !canvas.editing { canvas.hideCard() }
        canvas.showsMarks=showMarks.state == .on
        if !canvas.showsMarks && !canvas.editing { select(nil) }
        else if canvas.editing { canvas.reveal(draft.selection) }
        display(nil)
    }
    private func updateButtons() {
        let selected=canvas.image != nil && (canvas.card?.index ?? draft.selection) != nil
        editButton.isEnabled=selected && !canvas.editing
        deleteButton.isEnabled=selected && !canvas.editing
        undoButton.isEnabled=draft.canUndo
    }
    private func display(_ hover:Int?) {
        guard !failed else { return }
        let index=hover ?? draft.selection
        note.alphaValue=canvas.showsMarks || index != nil ? 1 : 0
        if let index,group.marks.indices.contains(index) {
            let mark=group.marks[index]
            let text=mark.note.isEmpty ? mark.selected.displayText : mark.note
            note.stringValue="\(index+1). "+(text.isEmpty ? mark.summary : text)
        } else { note.stringValue=L("单击写批注 · 空格拖动框选","Click to annotate · Space-drag to select") }
        note.toolTip=note.stringValue
    }
    private func select(_ index:Int?) {
        canvas.resumePreviews()
        draft.select(index)
        canvas.selected=draft.selection ?? -1
        canvas.reveal(draft.selection)
        display(nil)
        updateButtons()
        if let i=draft.selection { onSelection?(i) }
    }
    @discardableResult private func persist(_ next:Draft)->Bool {
        do {
            guard canChange() else { throw BridgeError(L("请先关闭复制或删除对话框。","Close the review or deletion dialog first.")) }
            let archive=Archive(directory:recordID.deletingLastPathComponent())
            group=try archive.saveEdits(next.marks,to:group)
            if !canvas.editing { canvas.hideCard() }
            draft=next
            failed=false
            note.textColor = .secondaryLabelColor
            note.isHidden = (root.window as? RecordPictureWindow)?.reader != nil
            canvas.update(group)
            onChange?(group)
            select(draft.selection)
            return true
        } catch {
            failed=true
            note.isHidden=false
            note.stringValue=L("未保存 · ","Not saved · ")+error.localizedDescription
            note.toolTip=note.stringValue
            note.textColor = .systemRed
            note.alphaValue=1
            return false
        }
    }
    @objc func undo(_ sender:Any?) {
        guard finishTyping(),draft.canUndo else { return }
        var next=draft
        next.undo()
        persist(next)
    }
    @objc fileprivate func deleteSelected() {
        guard finishTyping() else { return }
        if let index=canvas.card?.index { select(index) }
        guard draft.selection != nil else { return }
        var next=draft
        next.removeSelected()
        persist(next)
    }
    private func add(_ pick:Pick) {
        guard canvas.image != nil,finishTyping() else { return }
        let frame=group.capture
        let prefs=canvas.prefs
        let profile=prefs?.profile ?? WheelProfile(.native)
        // A new point has no verified app, document or window. Keep frame provenance
        // and sharing policy, never query the live desktop or borrow a neighbour's source.
        var mark=Mark(date:Date(),screen:frame.screen,point:pick.point,selected:pick.target,
                      context:pick.context,signal:pick.signal,note:"",fingerprint:frame.fingerprint,
                      intent:pick.signal=="标注" ? nil : profile.intent(pick.signal),preset:frame.preset,
                      captureID:frame.captureID,capturedAt:frame.capturedAt ?? frame.date,markID:UUID(),presetID:frame.presetID)
        mark.iconPNG=MarkIcon.snapshot(mark,profile:profile,packs:prefs?.packs ?? [:],glyph:prefs?.nativeGlyph ?? .classic)
        if pick.signal=="标注" {
            beginTyping(mark,new:true)
        } else {
            var next=draft
            next.add(mark)
            if persist(next) { prefs?.playSignal(pick.signal) }
        }
    }
    fileprivate func dismissCard() {
        canvas.hideCard()
        select(nil)
        root.window?.makeFirstResponder(canvas)
    }
    private func preview(_ index:Int) {
        guard !canvas.editing,canvas.card?.index != index,group.marks.indices.contains(index) else { return }
        let mark=group.marks[index]
        let card=MarkCard(title:"#\(index+1)   "+mark.summary+"   "+mark.selected.displayText,
                          note:mark.note,index:index,
                          edit:{ [weak self] in self?.editSelected() },
                          remove:{ [weak self] in self?.deleteSelected() },
                          done:{ [weak self] in self?.dismissCard() })
        canvas.show(card,for:mark)
    }
    @objc fileprivate func editSelected() {
        if let i=canvas.card?.index ?? draft.selection { editMark(i) }
    }
    private func editMark(_ i:Int) {
        guard canvas.image != nil,!canvas.editing,draft.marks.indices.contains(i) else { return }
        select(i)
        beginTyping(draft.marks[i],new:false)
    }
    private func beginTyping(_ mark:Mark,new:Bool) {
        editBase=draft
        pendingMark=new ? mark : nil
        canvas.editing=true
        if new { select(nil) }
        canvas.indicate(mark)
        let index=new ? nil : draft.selection
        let title=index.map { "#\($0+1)   " } ?? ""
        let card=MarkCard(title:title+mark.summary+"   "+mark.selected.displayText,
                          note:mark.note,index:index,input:field,
                          remove:new ? nil : { [weak self] in self?.deleteSelected() },
                          cancel:{ [weak self] in self?.cancelTyping() },
                          done:{ [weak self] in _=self?.finishTyping() })
        canvas.show(card,for:mark)
        root.window?.makeFirstResponder(field)
        (field.currentEditor() as? NSTextView)?.setSelectedRange(NSRange(location:(mark.note as NSString).length,length:0))
        updateButtons()
    }
    func controlTextDidChange(_ obj:Notification) {
        if (field.currentEditor() as? NSTextView)?.hasMarkedText() != true { saveText() }
    }
    // Rebuild from the start of this typing session so one undo reverts the whole note.
    @discardableResult private func saveText()->Bool {
        guard var next=editBase else { return true }
        let text=field.currentEditor()?.string ?? field.stringValue
        if var mark=pendingMark {
            if !text.isEmpty { mark.note=text; next.add(mark) }
            if draft.marks.count==next.marks.count,draft.marks.last?.note==next.marks.last?.note { return true }
        } else if let i=next.selection {
            if draft.marks[i].note==text { return true }
            next.edit(i,note:text)
        }
        return persist(next)
    }
    fileprivate func cancelTyping() {
        guard let base=editBase else { return }
        // Live changes are already on disk. Roll back the entire typing session,
        // including a new note, without undoing the preceding gesture.
        let changed=base.marks.count != draft.marks.count ||
            (base.selection.map { base.marks[$0].note != draft.marks[$0].note } ?? false)
        if changed && !persist(base) { return }
        _=finishTyping(discardUnsaved:true)
    }
    func finishTyping(discardUnsaved:Bool=false)->Bool {
        guard canvas.editing else { return true }
        guard discardUnsaved || saveText() else { return false }
        if discardUnsaved {
            failed=false
            note.textColor = .secondaryLabelColor
            note.isHidden = (root.window as? RecordPictureWindow)?.reader != nil
        }
        canvas.editing=false
        editBase=nil; pendingMark=nil
        root.window?.makeFirstResponder(canvas)
        canvas.hideCard()
        canvas.indicate(nil)
        select(draft.selection)
        if let i=draft.selection { preview(i) }
        return true
    }
    func control(_ control:NSControl,textView:NSTextView,doCommandBy selector:Selector)->Bool {
        guard !textView.hasMarkedText() else { return false }
        if selector == #selector(NSResponder.cancelOperation(_:)) { cancelTyping(); return true }
        if selector == #selector(NSResponder.insertNewline(_:)) { _=finishTyping(); return true }
        return false
    }
}
