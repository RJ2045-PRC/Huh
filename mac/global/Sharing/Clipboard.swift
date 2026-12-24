import AppKit
import SwiftUI

extension HistoryGroup {
    func bounds(for scope:Scope)->CGRect {
        let full=CGRect(origin:.zero,size:first.screen)
        if scope == .window { return first.windowRect ?? .null }
        guard scope == .regions else { return full }
        let box=marks.reduce(CGRect.null) { $0.union($1.selected.rect) }
        return box.insetBy(dx:-50,dy:-50).integral.intersection(full)
    }
}

// A screenshot can provide several attachments. Keep the archive indices for the
// badges, even if an attachment contains e.g. only the second and fourth marks.
struct ExportPicture:Identifiable {
    let part:CapturePart
    let group:HistoryGroup
    let id:URL
    init(_ original:HistoryGroup,_ part:CapturePart) {
        self.part=part
        group=HistoryGroup(id:original.id,marks:part.numbers.map { original.marks[original.numbers?.firstIndex(of:$0) ?? ($0-1)] },frozenImage:original.frozenImage)
        let name:String
        switch part.scope {
        case .window: name="window-\(part.numbers[0]).png"
        case .regions: name=part.numbers.count==original.marks.count ? "regions.png" : "regions-\(part.numbers[0]).png"
        case .full: name="annotated.png"
        case .text: preconditionFailure("Text-only copies never have pictures")
        }
        let prefix=original.numbers == nil ? "" : original.exportID.uuidString+"-"
        id=original.id.appendingPathComponent(prefix+name)
    }
    func picture() -> NSImage? {
        let crop=part.rect ?? group.bounds(for:part.scope)
        let first=group.first
        let indices=part.numbers.map { $0-1 }
        let canvas=CGRect(origin:.zero,size:first.screen)
        guard !crop.isEmpty,part.singleWindow != nil || canvas.contains(crop) else { return nil }
        let original:NSImage
        let destination:CGRect
        if let image=part.singleWindow {
            original=NSImage(cgImage:image,size:crop.size)
            destination=crop
        } else if part.scope == .window {
            // Clip before scaling so interpolation never samples outside the window.
            guard let raster=group.frozenImage ?? RecordPictures.read(RecordPictures.source(group),thumbnail:false) else { return nil }
            let sx=CGFloat(raster.width)/canvas.width, sy=CGFloat(raster.height)/canvas.height
            let x=ceil(crop.minX*sx),y=ceil(crop.minY*sy)
            let pixels=CGRect(x:x,y:y,width:floor(crop.maxX*sx)-x,height:floor(crop.maxY*sy)-y)
            guard pixels.width>=1,pixels.height>=1,let clipped=raster.cropping(to:pixels) else { return nil }
            if part.visibleOnly {
                guard let safe=first.windowFragment?.masked(clipped,crop:crop) else { return nil }
                original=NSImage(cgImage:safe,size:crop.size)
            } else {
                original=NSImage(cgImage:clipped,size:crop.size)
            }
            destination=crop
        } else {
            guard let source=group.frozenImage.map({ NSImage(cgImage:$0,size:canvas.size) })
                ?? NSImage(contentsOf:RecordPictures.source(group)) else { return nil }
            original=source
            destination=canvas
        }
        return NSImage(size:crop.size,flipped:true) { _ in
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            var transform=AffineTransform()
            transform.translate(x:-crop.minX,y:-crop.minY)
            (transform as NSAffineTransform).concat()
            NSColor(white:0.13,alpha:1).setFill(); crop.fill()
            NSGraphicsContext.saveGraphicsState()
            if part.scope == .regions {
                let mask=NSBezierPath()
                for m in group.marks { mask.appendRect(m.selected.rect) }
                mask.addClip()
            }
            original.draw(in:destination,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
            NSGraphicsContext.restoreGraphicsState()
            for (i,mark) in RecordMark.layout(group,within:crop,indices:indices).enumerated() {
                mark.draw(indices[i],selected:nil)
            }
            return true
        }
    }
    func imageData() throws -> Data {
        guard let image=picture(),let tiff=image.tiffRepresentation,
              let data=NSBitmapImageRep(data:tiff)?.representation(using:.png,properties:[:]) else {
            throw BridgeError(L("无法生成标注图，请检查原图或改用仅文字。","Cannot create the marked image. Check the original or use Text only."))
        }
        return data
    }
    func writeImage() throws -> URL {
        try imageData().write(to:id,options:.atomic)
        return id
    }
}

enum Finish:Int,CaseIterable {
    case save,copy
    var title:String { [L("仅保存","Save only"),L("复制标注","Copy marks")][rawValue] }
}
enum Scope:String,CaseIterable {
    case window="应用窗口", regions="标注区域", full="整屏截图", text="仅文字"
}
enum CopyMode:String,CaseIterable {
    case standard="直接复制", plugin="Codex 插件"
}
enum SourceSharing:String,CaseIterable {
    case preset,always,never
    var title:String {
        switch self {
        case .preset: return L("按预设","Use preset")
        case .always: return L("始终分享","Always")
        case .never: return L("从不分享","Never")
        }
    }
}
struct BridgeError:LocalizedError {
    let errorDescription:String?
    init(_ message:String) { errorDescription=message }
}

struct Outgoing: Identifiable {
    let id=UUID()
    let groups:[HistoryGroup]
    let limit:Scope
    var context:TaskContext
    var override:Scope?
    var copyMode:CopyMode = .standard
    var policy=HandoffPolicy(name:"日常使用")
    var sourceSharing:SourceSharing = .preset
    var sourceOverride:Bool?
    var sharesSource:Bool {
        sourceSharing != .never && (sourceOverride ?? (sourceSharing == .always || policy.shareSource))
    }
    var omittedSelection:Bool {
        !context.includeOCR && scope == .text && context.blocks.contains { !$0.visual }
    }
    func exportImages()throws->[URL] {
        try illustrated.map { picture in try autoreleasepool { try picture.writeImage() } }
    }
    mutating func apply(_ next:HandoffPolicy) {
        policy=next
        context.guide=next.guide
        context.mode=next.mode
        context.expanded=next.expanded
        override=next.pictures.choice(limit:limit)
    }
    var scope:Scope { override ?? context.recommendedScope(limit) }
    var illustrated:[ExportPicture] {
        context.parts(scope,automatic:override == nil).map { ExportPicture(groups[$0.frame-1],$0) }
    }
    var frames:[Int] { illustrated.map(\.part.frame) }
    var text:String { payload(expanded:context.expanded) }
    func share(using store:PluginShare)throws->String {
        guard copyMode == .plugin else { throw BridgeError(L("请选择插件引用。","Select the plugin first.")) }
        var images=[Data](), total=text.utf8.count
        for picture in illustrated {
            let png=try autoreleasepool { try picture.imageData() }
            total+=png.count
            guard total<=PluginShare.limit else { throw BridgeError(L("插件引用超过 12 MiB，请减少图片或改用直接复制。","This share exceeds 12 MiB. Include fewer images or use direct copy.")) }
            images.append(png)
        }
        return try store.publish(text:text,images:images)
    }
    func payload(expanded:Bool)->String {
        let paths=copyMode == .standard ? illustrated.map { $0.id.path } : []
        return context.render(scope,automatic:override == nil,expanded:expanded,paths:paths,shareSource:sharesSource)
    }
}

final class Bridge: ObservableObject {
    private let store:UserDefaults
    private let share:PluginShare
    @Published var busy=false
    @Published var notice=""
    @Published var outgoing:Outgoing?
    @Published var pending:Set<String> { didSet { store.set(Array(pending),forKey:"pending") } }
    @Published var copyMode:CopyMode { didSet { store.set(copyMode.rawValue,forKey:"copyMode") } }
    @Published var sourceSharing:SourceSharing { didSet { store.set(sourceSharing.rawValue,forKey:"sourceSharing") } }
    @Published var recordSources:Bool { didSet { store.set(recordSources,forKey:"recordSources") } }
    @Published var includeOCR:Bool { didSet { store.set(includeOCR,forKey:"includeOCR") } }
    var mode:ContextMode {
        get { prefs?.library.current.policy.mode ?? ContextMode(rawValue:store.string(forKey:"context.mode") ?? "") ?? .balanced }
        set {
            if let prefs { prefs.library.current.policy.mode=newValue }
            else { store.set(newValue.rawValue,forKey:"context.mode") }
        }
    }
    @Published var scope:Scope { didSet { store.set(scope.rawValue,forKey:"scope") } }
    weak var prefs:Preferences?
    init(store:UserDefaults,prefs:Preferences?=nil,share:PluginShare = .local) {
        self.share=share
        copyMode=CopyMode(rawValue:store.string(forKey:"copyMode") ?? "") ?? .standard
        sourceSharing=SourceSharing(rawValue:store.string(forKey:"sourceSharing") ?? "") ?? .preset
        recordSources=store.object(forKey:"recordSources") as? Bool ?? true
        includeOCR=store.bool(forKey:"includeOCR")
        self.prefs=prefs
        self.store=store
        pending=Set(store.stringArray(forKey:"pending") ?? [])
        scope=Scope(rawValue:store.string(forKey:"scope") ?? "") ?? .window
    }
    func queued(_ group:HistoryGroup)->Bool { pending.contains(group.id.lastPathComponent) }
    func toggle(_ group:HistoryGroup) {
        let key=group.id.lastPathComponent
        if pending.contains(key) { pending.remove(key) } else { pending.insert(key) }
    }
    func prepare(group:HistoryGroup) { prepare(groups:[group]) }
    func prepare(groups:[HistoryGroup]) {
        let groups=groups.filter { !$0.marks.isEmpty }
        guard !busy,outgoing == nil,!groups.isEmpty else { return }
        notice=""
        outgoing=makeItem(groups)
    }
    private func makeItem(_ groups:[HistoryGroup])->Outgoing {
        var item=Outgoing(groups:groups,limit:scope,context:TaskContext(groups,mode:mode),copyMode:copyMode)
        item.sourceSharing=sourceSharing
        item.context.includeOCR=includeOCR
        let snapshot=groups[0].first.preset
        if item.context.blocks.allSatisfy({$0.mark.preset==snapshot}) {
            if var policy=snapshot ?? prefs?.library.current.policy {
                // Never grant access retroactively, or keep using an opt-in
                // after a preset was disabled, deleted or recreated by name.
                if policy.shareSource,let prefs {
                    let enabled=Set(prefs.library.items.filter { $0.policy.shareSource }.map(\.id))
                    policy.shareSource=snapshot != nil && item.context.blocks.allSatisfy {
                        $0.mark.presetID.map(enabled.contains) == true
                    }
                }
                item.apply(policy)
            }
        } else {
            item.apply(HandoffPolicy(name:"混合预设",mode:mode))
        }
        return item
    }

    @discardableResult func copy(groups:[HistoryGroup],board:NSPasteboard = .general)->Bool {
        let groups=groups.filter { !$0.marks.isEmpty }
        guard !groups.isEmpty,!busy,outgoing == nil else { return false }
        return write(makeItem(groups),to:board)
    }
    func submit(_ item:Outgoing,board:NSPasteboard = .general) {
        guard !busy,outgoing?.id == item.id else { return }
        outgoing=write(item,to:board) ? nil : item
    }
    private func write(_ draft:Outgoing,to board:NSPasteboard)->Bool {
        var item=draft
        if sourceSharing == .never { item.sourceSharing = .never }
        busy=true
        defer { busy=false }
        do {
            let content:String
            switch item.copyMode {
            case .standard:
                _=try item.exportImages()
                content=item.text
            case .plugin:
                let code=try item.share(using:share)
                content=A("请调用 Huh? 插件的 read_huh 读取标注，按本轮要求处理。引用码 \(code)","Use read_huh in the Huh? plugin to read the marks and follow my request. Code \(code)")
            }
            board.clearContents()
            guard board.setString(content,forType:.string) else {
                if item.copyMode == .plugin { try? share.revoke() }
                throw BridgeError(L("无法写入剪贴板，请重试。","Could not write to the clipboard. Try again."))
            }
            notice=item.copyMode == .plugin ? L("已复制插件引用，请在 10 分钟内粘贴到装有插件的 Codex。","Reference copied. Paste into Codex with the plugin installed within 10 minutes.")
                : item.frames.isEmpty ? L("已复制批注文字。","Copied notes.") : L("已复制批注和 \(item.frames.count) 张标注图的本机路径。","Copied notes and local image paths (\(item.frames.count)).")
            if item.omittedSelection {
                notice += L(" 未附选区内容，可在预览里选择配图或 OCR。"," Selection omitted. Add an image or OCR in preview.")
            }
            return true
        } catch {
            notice=L("复制失败 · ","Copy failed · ")+error.localizedDescription
            return false
        }
    }
}

struct CopyReview:View {
    @ObservedObject var bridge:Bridge
    @ViewState var item:Outgoing

    @ViewState private var zoom:ExportPicture?
    @ViewState private var message=""
    private func reference(_ i:Int,pictures:[ExportPicture])->some View {
        let block=item.context.blocks[i]
        let image=pictures.firstIndex { $0.part.frame==block.frame && $0.part.numbers.contains(block.number) }
        return VStack(alignment:.leading,spacing:5) {
            HStack {
                Menu {
                    Button(L("恢复标注时的意图","Restore original intent")) { item.context.changeIntent(block.mark.intent ?? .standard(block.mark.signal),at:i) }
                    Button(L("纯批注","Note only")) { item.context.changeIntent(SignalIntent("标注",""),at:i) }
                    if let prefs=bridge.prefs {
                        Section(L("当前轮盘 · ","Current wheel · ")+prefs.library.current.displayName) {
                            ForEach(prefs.profile.active,id:\.self) { signal in
                                let intent=prefs.profile.intent(signal)
                                Button(intent.displayName) { item.context.changeIntent(intent,at:i) }
                            }
                        }
                        Section(L("共享意图","Shared intents")) {
                            ForEach(prefs.templates) { template in
                                Button(template.value.displayName) { item.context.changeIntent(template.bound,at:i) }
                            }
                        }
                    }
                } label:{ Text("R\(block.id)").bold().monospacedDigit() }
                .menuStyle(.borderlessButton).fixedSize().help(L("更换本次 Ping 意图 · ","Change intent for this copy · ")+block.intent.displayName)
                if let image {
                    Text(L("图\(image+1)#\(block.number)","Fig. \(image+1)#\(block.number)")).font(.caption).foregroundStyle(.secondary)
                }
                Text(block.mark.selected.displayText).lineLimit(1).help(block.mark.selected.displayText).layoutPriority(-1)
                Spacer()
                Picker(L("角色","Role"),selection:Binding(get:{ block.role },set:{ item.context.changeRole($0,at:i) })) {
                    ForEach(IntentRole.allCases,id:\.self) { Text($0.title) }
                }.labelsHidden().frame(width:Language.ui == .english ? 103 : 73)
                if item.context.blocks.count>1 {
                    if block.suggested {
                        Button(L("采纳","Accept")) { item.context.associate(block.link,at:i) }.buttonStyle(.link).help(L("采纳建议关联","Accept suggested link"))
                    }
                    Picker(L("关联","Link"),selection:Binding(get:{ block.link ?? 0 },set:{ value in
                        item.context.associate(value==0 ? nil : value,at:i)
                    })) {
                        Text(L("无","None")).tag(0)
                        ForEach(item.context.blocks.filter { $0.id != block.id }) { other in
                            Text("R\(other.id)").tag(other.id)
                        }
                    }.labelsHidden().frame(width:68)
                }
            }
            TextField(L("补充批注 · 仅本次","Add a note for this copy"),text:$item.context.blocks[i].mark.note,axis:.vertical)
                .lineLimit(1...4).accessibilityLabel(L("R\(block.id) 批注","R\(block.id) note"))
            if !block.usesOriginalIntent {
                Text(L("仅本次使用新角色，省略原轮盘说明。","This role replaces the wheel instructions for this copy.")).font(.caption).foregroundStyle(.secondary)
            }
            if let source=block.mark.sourceEvidence {
                let detail=source.resource ?? source.title ?? source.label ?? source.role ?? ""
                Text(L("来源 · ","Source · ")+detail)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    .help(detail)
            }
            if item.context.includeOCR && block.hasContext {
                Toggle(L("另附选区外 OCR · ","Include surrounding OCR · ")+block.mark.context.replacingOccurrences(of:"\n",with:" / "),
                       isOn:Binding(get:{ block.sharesContext(image.map { pictures[$0].part.scope } ?? .text,item.context.mode) },
                                    set:{ item.context.blocks[i].includeContext=$0 }))
                    .toggleStyle(.checkbox).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal:false,vertical:true)
            }
        }
    }
    private var annotations:some View {
        let pictures=item.illustrated
        return VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(L("批注 · \(item.context.blocks.count) 处","Notes · \(item.context.blocks.count)")).font(.headline)
                Spacer()
                if item.context.blocks.contains(where:{$0.suggested}) {
                    Button(L("确认全部建议关联","Accept all links")) {
                        for i in item.context.blocks.indices where item.context.blocks[i].suggested {
                            let target=item.context.blocks[i].link
                            item.context.associate(target,at:i)
                        }
                    }.buttonStyle(.link)
                }
            }.frame(height:24)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:10) {
                    if !pictures.isEmpty {
                        ScrollView(.horizontal,showsIndicators:true) {
                            HStack(spacing:8) {
                                ForEach(pictures.indices,id:\.self) { i in
                                    let group=pictures[i]
                                    if let image=group.picture() {
                                        Button { zoom=group } label:{
                                            Image(nsImage:image).resizable().scaledToFit()
                                                .frame(width:pictures.count==1 ? 322 : 156,height:80)
                                                .background(Color(white:0.13),in:RoundedRectangle(cornerRadius:6))
                                                .overlay(alignment:.topLeading) {
                                                    Text(L("图\(i+1)","Fig. \(i+1)")+(group.part.visibleOnly ? L(" · 可见部分"," · Visible area") : "")).font(.caption).padding(3)
                                                        .background(.regularMaterial,in:RoundedRectangle(cornerRadius:4)).padding(3)
                                                }
                                        }.buttonStyle(.plain).help(L("查看图\(i+1) · ","View Fig. \(i+1) · ")+group.part.label)
                                    } else { Text(L("图\(i+1) 不可用","Fig. \(i+1) unavailable")).foregroundStyle(.orange) }
                                }
                            }
                        }
                    }
                    ForEach(item.context.blocks.indices,id:\.self) { i in
                        reference(i,pictures:pictures)
                        Divider()
                    }
                }.padding(10)
            }.background(.quaternary.opacity(0.4),in:RoundedRectangle(cornerRadius:9))
        }
    }
    private var preview:some View {
        let payload=item.text
        let cost=TaskContext.estimate(payload)
        let other=TaskContext.estimate(item.payload(expanded:!item.context.expanded))
        let saving=item.context.expanded ? cost-other : other-cost
        return VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(L("标注正文","Prompt")).font(.headline)
                Spacer()
                Picker(L("格式","Format"),selection:$item.context.expanded) {
                    Text(L("精简版","Concise")).tag(false)
                    Text(L("展开版","Expanded")).tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width:136)
            }.frame(height:24)
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    if !message.isEmpty { Text(message).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true) }
                    Text(verbatim:payload).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                        .fixedSize(horizontal:false,vertical:true).lineSpacing(4)
                }.padding(12)
            }.background(.quaternary.opacity(0.4),in:RoundedRectangle(cornerRadius:9))
            HStack {
                Text(L("约 \(cost) Token","≈ \(cost) tokens")).fontWeight(.medium)
                if saving>0 { Text(L("精简版少 \(saving)","Save \(saving) in concise")).foregroundStyle(.green) }
                Spacer()
                Text(L("\(item.frames.count) 张图另计","Images separate (\(item.frames.count))")).foregroundStyle(.secondary)
            }.monospacedDigit().help(L("每 4 个 ASCII 字符或 1 个其他字符约计 1 Token。未计入图片。","About one token per 4 ASCII characters or 1 other character. Images are counted separately."))
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(L("预览并编辑 · ","Preview & edit · ")+item.copyMode.title).font(.title2.bold())
                Spacer()
                Menu(L("预设 · ","Preset · ")+item.policy.displayName) {
                    ForEach(bridge.prefs?.library.items ?? []) { preset in
                        Button(preset.displayName) {
                            item.apply(preset.policy)
                        }
                    }
                }.fixedSize().help(L("仅本次切换输出策略，保留标注时的轮盘意图。","Change the output settings for this copy and keep the original intents."))
            }
            TextField(L("本轮任务（可选）","Task for this copy (optional)"),text:$item.context.task)
            HStack {
                Picker(L("信息量","Detail"),selection:$item.context.mode) {
                    ForEach(ContextMode.allCases,id:\.self) { Text($0.title) }
                }.pickerStyle(.segmented).frame(width:Language.ui == .english ? 310 : 226)
                Spacer()
                Picker(L("复制内容","Copy options"),selection:$item.override) {
                    Text(L("自动 · ","Auto · ")+item.context.recommendedScope(item.limit).title).tag(Scope?.none)
                    ForEach(Scope.allCases,id:\.self) { Text($0.title).tag(Optional($0)) }
                }.frame(width:Language.ui == .english ? 295 : 240)
            }
            HStack(spacing:18) {
                let hasSources=item.context.blocks.contains { $0.mark.sourceEvidence != nil }
                Toggle(L("分享原始来源","Share sources"),isOn:Binding(
                    get:{ hasSources && item.sharesSource },set:{ item.sourceOverride=$0 }))
                    .disabled(!hasSources || item.sourceSharing == .never)
                Toggle(L("附上选区 OCR","Include selection OCR"),isOn:$item.context.includeOCR)
                Spacer()
                Text(item.omittedSelection ? L("选区内容未附上，可选配图或 OCR","Selection omitted. Add an image or OCR.") :
                    !hasSources ? L("未记录来源","No recorded source") :
                    item.sourceSharing == .never ? L("设置中已关闭来源分享","Source sharing disabled in Settings") :
                    L("仅影响本次复制","This copy only")).font(.caption).foregroundStyle(.secondary)
            }.toggleStyle(.checkbox)
            HStack(alignment:.top,spacing:16) {
                annotations.frame(width:368)
                preview
            }.frame(height:290)
            HStack {
                Text(item.copyMode == .plugin ? L("复制本机引用，10 分钟内粘贴到装有插件的 Codex。","Paste the reference into Codex with the plugin within 10 minutes.") :
                    item.frames.isEmpty ? L("仅复制批注文字。","Copy notes as text only.") : L("复制批注和标注图路径。目标软件需能读取本机文件。","Copy notes and image paths. The receiving app needs local file access."))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L("取消","Cancel")) { bridge.outgoing=nil }.keyboardShortcut(.cancelAction)
                Button(item.copyMode == .plugin ? L("复制引用","Copy reference") : L("复制标注","Copy marks")) {
                    bridge.submit(item)
                    message=bridge.notice
                }.buttonStyle(.borderedProminent)
            }
        }.padding(18).frame(width:806).background(Color(nsColor:.windowBackgroundColor))
        .sheet(item:$zoom) { group in
            VStack {
                if let picture=group.picture() {
                    Image(nsImage:picture).resizable().scaledToFit().frame(maxWidth:780,maxHeight:460)
                }
                Button(L("关闭","Close")) { zoom=nil }.keyboardShortcut(.cancelAction)
            }.padding()
        }
        .onChange(of:item.scope) {
            for i in item.context.blocks.indices { item.context.blocks[i].includeContext=nil }
        }
    }
}
