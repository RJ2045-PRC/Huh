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
    let selected:Int
    let image:CGImage
    let select:(Int)->Void
    let open:(LibraryWindow)->Void

    func makeNSView(context:Context)->RecordPictureCanvas {
        RecordPictureCanvas(group,interactiveZoom:false)
    }
    func updateNSView(_ view:RecordPictureCanvas,context:Context) {
        view.image=image
        view.selected=selected
        view.onSelect=select
        view.onOpen={ [weak view] in
            if let window=view?.window as? LibraryWindow { open(window) }
        }
    }
}

struct RecordThumbnail:View {
    let group:HistoryGroup
    let selected:Int
    let height:CGFloat
    let visible:Bool
    let select:(Int)->Void
    @ViewState private var image:CGImage?
    @ViewState private var loaded=false

    var body:some View {
        let ratio=group.first.screen
        Group {
            if visible,let image {
                RecordArtwork(group:group,selected:selected,image:image,select:select,
                              open:{ $0.showRecordPicture(group) })
                    .clipShape(RoundedRectangle(cornerRadius:10))
                    .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(.secondary.opacity(0.18)).allowsHitTesting(false))
                    .overlay(alignment:.bottomTrailing) {
                        Image(systemName:"arrow.up.left.and.arrow.down.right").font(.callout.weight(.medium))
                            .padding(7).background(.regularMaterial,in:Circle()).padding(9).allowsHitTesting(false)
                    }
            } else {
                Color.clear.overlay {
                    if visible {
                        if loaded { Text(L("原图不可用","Image unavailable")).foregroundStyle(.secondary) }
                        else { ProgressView().controlSize(.small) }
                    }
                }
            }
        }.aspectRatio(ratio.width>0 && ratio.height>0 ? ratio.width/ratio.height : 1,contentMode:.fit)
            .frame(maxHeight:height).frame(maxWidth:.infinity)
            .task(id:visible) {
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
    private let marks:[RecordMark]
    private let screen:CGSize
    var selected=0 { didSet { if selected != oldValue { needsDisplay=true } } }
    var artwork=CGRect.zero { didSet { if artwork != oldValue { needsDisplay=true } } }
    override var isFlipped:Bool { true }

    init(_ group:HistoryGroup) {
        screen=group.first.screen
        marks=RecordMark.layout(group,within:CGRect(origin:.zero,size:screen))
        super.init(frame:.zero)
        wantsLayer=true
        setAccessibilityElement(false)
    }
    required init?(coder:NSCoder) { nil }
    override func hitTest(_ point:NSPoint)->NSView? { nil }

    private var scaleX:CGFloat { artwork.width/screen.width }
    private var scaleY:CGFloat { artwork.height/screen.height }
    func index(at point:CGPoint)->Int? {
        guard artwork.contains(point),scaleX.isFinite,scaleY.isFinite,scaleX>0,scaleY>0 else { return nil }
        let local=CGPoint(x:(point.x-artwork.minX)/scaleX,y:(point.y-artwork.minY)/scaleY)
        if marks.indices.contains(selected),marks[selected].badge.contains(local) { return selected }
        return marks.indices.reversed().first { marks[$0].badge.contains(local) }
    }
    override func draw(_ dirtyRect:NSRect) {
        guard screen.width>0,screen.height>0 else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        var transform=AffineTransform(translationByX:artwork.minX,byY:artwork.minY)
        transform.scale(x:scaleX,y:scaleY)
        (transform as NSAffineTransform).concat()
        for i in marks.indices where i != selected { drawMark(i) }
        if marks.indices.contains(selected) { drawMark(selected) }
    }
    private func drawMark(_ index:Int) { marks[index].draw(index,selected:selected) }
}

private final class RecordPictureCanvas:NSView {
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
    var showsMarks=true { didSet { marks.isHidden = !showsMarks } }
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
        camera.layout(pixels,in:bounds.size,previous:lastSize)
        lastSize=bounds.size
        positionArtwork()
    }
    private func positionArtwork() {
        let rect=camera.rect(for:pixels)
        // AppKit views are flipped. The backing layer uses the window's layer geometry.
        photo.frame=layer?.isGeometryFlipped == true ? rect :
            CGRect(x:rect.minX,y:bounds.height-rect.maxY,width:rect.width,height:rect.height)
        // Keep the annotation backing surface bounded by the viewport at every zoom level.
        if marks.frame != bounds { marks.frame=bounds }
        marks.artwork=rect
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
    override func mouseDown(with event:NSEvent) {
        clickStart=convert(event.locationInWindow,from:nil)
        lastDrag=nil
    }
    override func mouseDragged(with event:NSEvent) {
        guard zoomable,let clickStart else { return }
        let point=convert(event.locationInWindow,from:nil)
        let previous=lastDrag ?? clickStart
        if lastDrag != nil || hypot(point.x-clickStart.x,point.y-clickStart.y)>3 {
            lastDrag=point
            pan(point.x-previous.x,point.y-previous.y)
        }
    }
    override func mouseUp(with event:NSEvent) {
        defer { clickStart=nil; lastDrag=nil }
        guard clickStart != nil,lastDrag==nil,image != nil else { return }
        let point=convert(event.locationInWindow,from:nil)
        if zoomable,event.clickCount==2 {
            if isActualSize { showFit() } else { showActual(around:point) }
        } else if showsMarks,let index=marks.index(at:marks.convert(point,from:self)) {
            onSelect?(index)
        } else if !zoomable,camera.rect(for:pixels).contains(point) {
            onOpen?()
        }
    }
    override func accessibilityPerformPress()->Bool {
        guard let onOpen else { return false }
        onOpen()
        return true
    }
}

final class RecordPictureWindow:EditingWindow {
    private let group:HistoryGroup
    var recordID:URL { group.id }
    private let canvas:RecordPictureCanvas
    private let sizing=NSSegmentedControl(labels:[L("适应窗口","Fit"),L("原始像素","Actual pixels")],trackingMode:.selectOne,target:nil,action:nil)
    private let showMarks=NSButton(checkboxWithTitle:L("显示标注","Show marks"),target:nil,action:nil)
    private let note=NSTextField(labelWithString:"")
    private var loadTask:Task<Void,Never>?
    var onSelection:((Int)->Void)?
    var onClose:((Bool)->Void)?

    static func frame(in visible:CGRect)->CGRect {
        visible.insetBy(dx:visible.width*0.05,dy:visible.height*0.05)
    }
    init(group:HistoryGroup,selected:Int,on screen:NSScreen?) {
        self.group=group
        canvas=RecordPictureCanvas(group,interactiveZoom:true)
        let available=(screen ?? NSScreen.main)?.visibleFrame ?? CGRect(x:0,y:0,width:1120,height:740)
        super.init(contentRect:.zero,styleMask:[.titled,.closable,.resizable],backing:.buffered,defer:false)
        let initial=Self.frame(in:available)
        setFrame(initial,display:false)
        contentMinSize=CGSize(width:min(400,initial.width),height:min(230,initial.height))
        isReleasedWhenClosed=false
        title=group.title
        sizing.target=self; sizing.action=#selector(changeSize)
        sizing.selectedSegment=0
        sizing.setContentHuggingPriority(.required,for:.horizontal)
        showMarks.target=self; showMarks.action=#selector(toggleMarks)
        showMarks.state = .on
        showMarks.setContentHuggingPriority(.required,for:.horizontal)
        note.lineBreakMode = .byTruncatingTail
        note.textColor = .secondaryLabelColor
        note.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        let toolbar=NSStackView(views:[sizing,showMarks,note])
        toolbar.edgeInsets=NSEdgeInsets(top:8,left:12,bottom:8,right:12)
        toolbar.spacing=12
        let root=NSView()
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
        contentView=root
        canvas.onZoom={ [weak self] in
            guard let self else { return }
            sizing.selectedSegment=canvas.fit ? 0 : (canvas.isActualSize ? 1 : -1)
        }
        canvas.onSelect={ [weak self] in self?.select($0) }
        select(selected)
        sizing.isEnabled=false
        let url=RecordPictures.source(group)
        loadTask=Task { [weak self] in
            let image=await RecordPictures.load(url,thumbnail:false)
            guard !Task.isCancelled,let self else { return }
            canvas.image=image
            canvas.missing=image==nil
            sizing.isEnabled=image != nil
        }
    }
    required init?(coder:NSCoder) { nil }
    override func close() {
        loadTask?.cancel()
        loadTask=nil
        let wasKey=isKeyWindow
        super.close()
        canvas.image=nil
        onClose?(wasKey)
    }
    override func sendEvent(_ event:NSEvent) {
        if event.type == .keyDown,event.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty,
           event.keyCode==53 || event.keyCode==49 {
            if !event.isARepeat { close() }
            return
        }
        super.sendEvent(event)
    }
    @objc private func changeSize() {
        if sizing.selectedSegment==0 { canvas.showFit() } else { canvas.showActual() }
    }
    @objc private func toggleMarks() {
        canvas.showsMarks=showMarks.state == .on
        note.alphaValue=canvas.showsMarks ? 1 : 0
    }
    private func select(_ index:Int) {
        guard group.marks.indices.contains(index) else { return }
        canvas.selected=index
        let mark=group.marks[index]
        let text=mark.note.isEmpty ? mark.selected.displayText : mark.note
        note.stringValue="\(index+1). "+(text.isEmpty ? mark.summary : text)
        note.toolTip=note.stringValue
        onSelection?(index)
    }
}
