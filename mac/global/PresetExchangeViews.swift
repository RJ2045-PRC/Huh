import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
extension Preferences {
    func choosePresetExport(_ preset:WorkPreset) {
        let panel=NSSavePanel()
        panel.title=L("导出轮盘预设","Export wheel preset")
        panel.message=L("JSON 会包含预设要求和独立意图文本，绑定的共享意图也会复制为独立说明。保存前请确认这些文字适合分享。","The JSON includes preset instructions and intent text, including independent copies of shared intents. Check the text before sharing.")
        panel.prompt=L("保存 JSON","Save JSON")
        panel.allowedContentTypes=[.json]
        let separators=CharacterSet(charactersIn:"/:").union(.controlCharacters)
        let filename=preset.name.components(separatedBy:separators).joined(separator:"-")
            .trimmingCharacters(in:.whitespacesAndNewlines)
        panel.nameFieldStringValue=(filename.isEmpty ? L("轮盘预设","Wheel preset") : filename)+".json"
        guard panel.runModal() == .OK,let url=panel.url else { return }
        do { try exportPreset(preset,to:url) }
        catch { showPresetFileError(L("无法导出预设","Cannot export preset"),url:url,error:error) }
    }

    private func showPresetFileError(_ title:String,url:URL,error:Error) {
        let alert=NSAlert()
        alert.alertStyle = .warning
        alert.messageText=title
        alert.informativeText=url.lastPathComponent+"\n"+error.localizedDescription
        alert.addButton(withTitle:L("好","OK"))
        alert.runModal()
    }
}

// Read Finder's file URLs together, without requesting file contents from drag providers.
final class PresetDropView:NSView {
    var highlight:(Bool)->Void = { _ in }
    var receive:([URL])->Bool = { _ in false }
    var choose:()->Void = {}

    override func draggingEntered(_ sender:NSDraggingInfo)->NSDragOperation {
        guard sender.draggingSourceOperationMask.contains(.copy) else { return [] }
        highlight(true)
        return .copy
    }
    override func draggingExited(_ sender:NSDraggingInfo?) { highlight(false) }
    override func draggingEnded(_ sender:NSDraggingInfo) { highlight(false) }
    override func performDragOperation(_ sender:NSDraggingInfo)->Bool {
        highlight(false)
        return accept(sender.draggingPasteboard)
    }
    func accept(_ board:NSPasteboard)->Bool {
        guard board.pasteboardItems?.count==1 else { return receive([]) }
        let urls=board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL] ?? []
        return receive(urls)
    }
    override func acceptsFirstMouse(for event:NSEvent?)->Bool { true }
    override func mouseUp(with event:NSEvent) {
        if bounds.contains(convert(event.locationInWindow,from:nil)) { choose() }
    }
}

private struct PresetDropArea:NSViewRepresentable {
    @Binding var targeted:Bool
    let receive:([URL])->Bool
    let choose:()->Void

    func makeNSView(context:Context)->PresetDropView {
        let view=PresetDropView()
        view.registerForDraggedTypes([.fileURL])
        return view
    }
    func updateNSView(_ view:PresetDropView,context:Context) {
        view.highlight={ targeted=$0 }
        view.receive=receive
        view.choose=choose
    }
}

struct PresetImportSheet:View {
    let prefs:Preferences
    @ViewState private var request:PresetImport?
    @ViewState private var targeted=false
    @ViewState private var error=""
    @Environment(\.dismiss) private var dismiss

    private func receive(_ urls:[URL])->Bool {
        guard urls.count==1,let url=urls.first,url.isFileURL,url.pathExtension.lowercased()=="json" else {
            error=L("请一次选择一个 JSON 预设文件。","Select one JSON preset at a time.")
            return false
        }
        do {
            request=try prefs.prepareImport(from:url)
            return true
        } catch {
            self.error=error.localizedDescription
            return false
        }
    }
    private func choose() {
        let panel=NSOpenPanel()
        panel.title=L("导入轮盘预设","Import wheel preset")
        panel.prompt=L("预览","Preview")
        panel.allowedContentTypes=[.json]
        panel.canChooseDirectories=false
        panel.allowsMultipleSelection=false
        if panel.runModal() == .OK { _=receive(panel.urls) }
    }
    var body:some View {
        if let request {
            PresetImportPreview(prefs:prefs,request:request)
        } else {
            VStack(alignment:.leading,spacing:16) {
                Text(L("导入轮盘预设","Import wheel preset")).font(.headline)
                VStack(spacing:9) {
                    Image(systemName:"arrow.down.doc").font(.system(size:34,weight:.medium))
                        .foregroundStyle(Color.accentColor)
                    Text(targeted ? L("松开即可预览","Drop to preview") : L("将预设文件拖到这里","Drag a preset file here")).font(.title3.weight(.medium))
                    Group {
                        if error.isEmpty || targeted {
                            Text(L("单个 JSON 文件，最大 1 MiB","One JSON file, up to 1 MiB")).foregroundStyle(.secondary)
                        } else {
                            Label(error,systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
                                .lineLimit(2).help(error)
                        }
                    }.padding(.horizontal,16).frame(height:36,alignment:.top)
                }
                .padding(.top,16)
                .frame(maxWidth:.infinity).frame(height:162)
                .background(Color.accentColor.opacity(targeted ? 0.13 : 0.035),in:RoundedRectangle(cornerRadius:12))
                .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(
                    Color.accentColor.opacity(targeted ? 1 : 0.58),style:StrokeStyle(lineWidth:1.5,dash:[6,4])))
                .overlay(PresetDropArea(targeted:$targeted,receive:receive,choose:choose))
                HStack {
                    Text(L("预览并确认后才会新增。","Preview and confirm before adding.")).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("取消","Cancel"),role:.cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                    Button(L("选择文件…","Choose file…"),action:choose).keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                }
            }.padding(20).frame(width:456)
        }
    }
}

private struct PresetImportPreview:View {
    @ObservedObject var prefs:Preferences
    let request:PresetImport
    @ViewState private var name:String
    @ViewState private var layoutID:String
    @ViewState private var error=""
    @Environment(\.dismiss) private var dismiss

    init(prefs:Preferences,request:PresetImport) {
        self.prefs=prefs
        self.request=request
        _name=ViewState(initialValue:request.suggestedName)
        _layoutID=ViewState(initialValue:request.preset.styleID)
    }

    private var preset:WorkPreset { request.preset }
    private var layoutIDs:[String] {
        [preset.styleID]+preset.profiles.keys.filter { $0 != preset.styleID }.sorted()
    }
    private var validName:Bool {
        var candidate=preset
        candidate.policy.name=name.trimmingCharacters(in:.whitespacesAndNewlines)
        return prefs.library.valid(candidate) && candidate.name.rangeOfCharacter(from:.controlCharacters)==nil
    }

    private func packName(_ id:String)->String {
        id==SignalStyle.native.rawValue ? L("原生素材","Native") : prefs.packs[id]?.style.displayName ?? id
    }

    private var title:some View {
        VStack(alignment:.leading,spacing:6) {
            Text(L("导入轮盘预设","Import wheel preset")).font(.headline)
            HStack(alignment:.firstTextBaseline,spacing:8) {
                Text(L("文件中的名称","Original name")).foregroundStyle(.secondary)
                Text(verbatim:preset.name).textSelection(.enabled)
            }
            HStack(spacing:8) {
                Text(L("导入名称","Import as"))
                TextField(L("新预设名称","New preset name"),text:$name)
                    .accessibilityLabel(L("导入名称","Import as"))
                    .accessibilityIdentifier("preset-import-name")
                    .onChange(of:name) { error="" }
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }

    private func detail(_ label:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(verbatim:value).textSelection(.enabled)
                .fixedSize(horizontal:false,vertical:true)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }

    private func assetName(_ asset:SignalAsset)->String {
        if asset.packID=="native" { return Preferences.tones[asset.signal] ?? asset.signal }
        return packName(asset.packID)+" · "+(prefs.packs[asset.packID]?.style.labels[asset.signal] ?? asset.signal)
    }
    private func soundName(_ sound:WheelSound?)->String {
        switch sound {
        case .muted: return L("静音","Mute")
        case .original: return L("图标原声","Original")
        case .asset(let asset): return assetName(asset)
        case nil: return L("跟随预设","Preset")
        }
    }
    private func intentDetails(_ wheel:WheelProfile,_ signal:String)->some View {
        let intent=wheel.intent(signal)
        let icon=wheel.mix.icons[signal] ?? (signal.hasPrefix("~") ? wheel.defaultAsset(signal) : SignalAsset(packID:layoutID,signal:signal))
        return VStack(alignment:.leading,spacing:7) {
            Text(verbatim:intent.displayInstruction.isEmpty ? L("无说明","No instructions") : intent.displayInstruction)
                .textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
            detail(L("图标","Icon"),assetName(icon))
            detail(L("音效","Sound"),soundName(wheel.mix.sounds[signal]))
            detail(L("动效","Effect"),wheel.mix.effects[signal]?.title ?? L("跟随图标","Icon"))
            if let role=intent.role { detail(L("角色","Role"),role.title) }
            if let link=intent.link { detail(L("关联建议","Suggest links"),link ? L("开启","On") : L("关闭","Off")) }
            if let surrounding=intent.surrounding { detail(L("周边文字","Surrounding text"),surrounding ? L("补充","Include") : L("关闭","Off")) }
            if let image=intent.image { detail(L("图片偏好","Image preference"),image.title) }
        }.padding(.vertical,4)
    }

    private func wheelContents(_ wheel:WheelProfile)->some View {
        let spare=wheel.exchangeIntents.keys.filter { !wheel.active.contains($0) }.sorted()
        return VStack(alignment:.leading,spacing:7) {
            Text(wheel.active.isEmpty ? L("\(wheel.order.count) 向 · 纯文字标注","\(wheel.order.count) directions · Notes only") : L("\(wheel.active.count) / \(wheel.order.count) 个方向已配置","\(wheel.active.count) / \(wheel.order.count) directions assigned"))
                .foregroundStyle(.secondary)
            ForEach(wheel.order.indices,id:\.self) { index in
                let signal=wheel.order[index]
                let direction=wheel.directions[index]
                if signal.isEmpty {
                    Text(direction+L(" · 空位"," · Empty")).foregroundStyle(.secondary).padding(.leading,17)
                } else {
                    let intent=wheel.intent(signal)
                    DisclosureGroup {
                        intentDetails(wheel,signal)
                    } label:{
                        Text(verbatim:direction+" · "+intent.displayName)
                    }
                }
            }
            if !spare.isEmpty {
                DisclosureGroup(L("备选意图（\(spare.count)）","Other intents (\(spare.count))")) {
                    VStack(alignment:.leading,spacing:8) {
                        ForEach(spare,id:\.self) { signal in
                            let intent=wheel.intent(signal)
                            DisclosureGroup {
                                intentDetails(wheel,signal)
                            } label:{
                                Text(verbatim:intent.displayName)
                            }
                        }
                    }.padding(.vertical,4)
                }
            }
        }.id(layoutID)
    }

    private var layouts:some View {
        VStack(alignment:.leading,spacing:9) {
            Text(L("轮盘布局","Wheel layout")).font(.headline)
            if layoutIDs.count>1 {
                Picker(L("布局","Layout"),selection:$layoutID) {
                    ForEach(layoutIDs,id:\.self) { id in
                        Text(verbatim:packName(id)+(id==preset.styleID ? L("（预设所选）"," (selected)") : "")).tag(id)
                    }
                }.labelsHidden().accessibilityLabel(L("布局","Layout"))
            } else {
                Text(verbatim:packName(layoutID)).textSelection(.enabled)
            }
            if let layout=preset.profiles[layoutID] { wheelContents(layout) }
            Divider()
            detail(L("预设音效","Preset sound"),preset.soundBank.map { $0==WorkPreset.mute ? L("静音","Mute") : packName($0) } ?? L("跟随全局","Global"))
        }.frame(maxWidth:.infinity,alignment:.leading)
    }

    private var policy:some View {
        let value=preset.policy
        return VStack(alignment:.leading,spacing:10) {
            Text(L("复制内容","Copy options")).font(.headline)
            detail(L("上下文信息量","Context detail"),value.mode.title)
            HStack(alignment:.top,spacing:12) {
                detail(L("配图偏好","Images"),value.pictures.title)
                detail(L("默认文本版式","Default format"),value.expanded ? L("展开版","Expanded") : L("精简版","Concise"))
            }
            if value.guide.isEmpty {
                detail(L("预设要求","Preset instructions"),L("无","None"))
            } else {
                DisclosureGroup(L("预设要求","Preset instructions")) {
                    Text(verbatim:value.guide).textSelection(.enabled)
                        .fixedSize(horizontal:false,vertical:true).padding(.vertical,4)
                }
            }
            Divider()
            Text(L("外部素材","External assets")).font(.headline)
            if request.packIDs.isEmpty { Text(L("无","None")).foregroundStyle(.secondary) }
            ForEach(request.packIDs,id:\.self) { id in
                let missing=request.missingPackIDs.contains(id)
                VStack(alignment:.leading,spacing:3) {
                    Text(verbatim:id).textSelection(.enabled)
                        .fixedSize(horizontal:false,vertical:true)
                    if missing {
                        Label(L("未连接","Disconnected"),systemImage:"exclamationmark.triangle").foregroundStyle(.orange).font(.callout)
                    } else {
                        Text(L("已连接","Connected")).foregroundStyle(.secondary).font(.callout)
                    }
                }
            }
            if !request.missingPackIDs.isEmpty {
                Text(L("可先导入，稍后在「素材库」连接。","Import now and connect later in Assets.")).foregroundStyle(.secondary)
                    .fixedSize(horizontal:false,vertical:true)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }

    private func add() {
        do {
            try prefs.addImported(request,name:name)
            dismiss()
        } catch { self.error=error.localizedDescription }
    }

    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            title
            Divider()
            ScrollView {
                HStack(alignment:.top,spacing:22) {
                    layouts
                    Divider()
                    policy
                }.padding(.trailing,12).padding(.vertical,4)
            }.frame(height:324)
            Divider()
            HStack {
                if !error.isEmpty {
                    Text(verbatim:error).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
                } else if !validName {
                    Text(L("名称不能为空或重复，最多 24 字。","Use a unique name of 1–24 characters.")).foregroundStyle(.orange)
                } else {
                    Text(L("新增一套预设，保持当前启用项。","Adds a preset without changing the active one.")).foregroundStyle(.secondary)
                }
                Spacer(minLength:14)
                Button(L("取消","Cancel"),role:.cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("导入预设","Import preset"),action:add).disabled(!validName).keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("preset-import-confirm")
            }
        }.padding(20).frame(width:624)
            .accessibilityIdentifier("preset-import-preview")
    }
}
