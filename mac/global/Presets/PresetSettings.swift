import SwiftUI

struct PresetGallery:View {
    @ObservedObject var prefs:Preferences
    @ViewState private var deleting:WorkPreset?
    @ViewState private var renaming:WorkPreset?
    @ViewState private var hovered:UUID?

    @ViewBuilder private func actions(_ preset:WorkPreset)->some View {
        Button(L("重命名…","Rename…")) { renaming=preset }
        Button(L("复制为新预设…","Duplicate…")) { prefs.editingPreset=preset.duplicate() }
        Button(L("导出预设…","Export preset…")) { prefs.choosePresetExport(preset) }
        Divider()
        Button(L("删除预设…","Delete preset…"),role:.destructive) { deleting=preset }.disabled(prefs.library.items.count<2)
    }

    private func dial(_ wheel:WheelProfile,side:CGFloat)->some View {
        let count=wheel.directions.count
        let node=side*(count==8 ? 0.22 : 0.24)
        let radius=side*0.35
        return ZStack {
            Circle().fill(RadialGradient(colors:[Color(red:0.19,green:0.28,blue:0.43),Color(red:0.06,green:0.11,blue:0.2)],
                                         center:.center,startRadius:0,endRadius:side/2))
            Circle().strokeBorder(.white.opacity(0.16))
            Circle().strokeBorder(.white.opacity(0.2)).frame(width:side*0.42,height:side*0.42)
            Text(wheel.active.isEmpty ? L("文字","Text") : "\(wheel.active.count)/\(count)")
                .font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.85))
            ForEach(wheel.directions.indices,id:\.self) { i in
                let icon=wheel.icon(wheel.order[i],packs:prefs.packs)
                let angle=2*Double.pi*Double(i)/Double(count)
                SignalIcon(signal:icon.signal,pack:icon.pack,side:node*0.71,glyph:prefs.nativeGlyph)
                    .frame(width:node,height:node).background(.white.opacity(0.11),in:Circle())
                    .offset(x:sin(angle)*radius,y:cos(angle) * -radius)
            }
        }.frame(width:side,height:side)
    }

    private func preview(_ wheel:WheelProfile)->some View {
        GeometryReader { geometry in
            let side=min(132,geometry.size.width*0.41)
            let columns=wheel.directions.count==8 ? 2 : 1
            HStack(spacing:12) {
                dial(wheel,side:side)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5,alignment:.leading),count:columns),spacing:10) {
                    ForEach(wheel.directions.indices,id:\.self) { i in
                        let id=wheel.order[i]
                        let name=id.isEmpty ? L("空位","Empty") : wheel.intent(id).displayName
                        HStack(spacing:4) {
                            Image(systemName:"arrow.up").rotationEffect(.degrees(360*Double(i)/Double(wheel.directions.count)))
                                .font(.system(size:12,weight:.medium)).foregroundStyle(.secondary).frame(width:14)
                            Text(name).font(.system(size:13,weight:.medium)).lineLimit(1)
                                .foregroundStyle(id.isEmpty ? Color.secondary : .primary)
                        }.help(wheel.directions[i]+" · "+name)
                    }
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }.frame(height:132)
    }

    private func reconnect(_ id:String,for preset:WorkPreset) {
        prefs.pane = .packs
        prefs.chooseAssets(reconnecting:id,requiredBy:preset)
    }

    @ViewBuilder private func reconnectButton(_ missing:[String],for preset:WorkPreset)->some View {
        if let id=missing.first {
            if missing.count==1 {
                Button(L("重新连接…","Reconnect…")) { reconnect(id,for:preset) }
            } else {
                Menu(L("重新连接…","Reconnect…")) {
                    ForEach(missing,id:\.self) { id in
                        Button(id) { reconnect(id,for:preset) }
                    }
                }.fixedSize()
            }
        }
    }

    private func warning(_ issue:String,packs:[String])->some View {
        Label(issue,systemImage:"exclamationmark.triangle")
            .font(.callout).foregroundStyle(.orange)
            .lineLimit(1).frame(height:24).padding(.trailing,100)
            .help(packs.joined(separator:L("、",", "))+" · "+issue)
    }
    private func cardTitle(_ name:String,active:Bool)->some View {
        HStack(spacing:7) {
            Text(name).font(.system(size:16,weight:.semibold)).lineLimit(1).help(name)
            if active {
                Label(L("使用中","Active"),systemImage:"checkmark.circle.fill").font(.callout.weight(.medium))
                    .foregroundStyle(Color.accentColor).fixedSize()
            }
            Spacer(minLength:0)
        }.padding(.trailing,36).frame(height:24)
    }
    private func card(_ preset:WorkPreset)->some View {
        let active=preset.id==prefs.library.active
        let wheel=preset.profile(prefs.style(for:preset))
        let missing=prefs.missingPackIDs(for:preset)
        let issue:String=missing.compactMap { prefs.packs[$0] }.compactMap(preset.packIssue).first ?? L("素材未连接","Disconnected")
        let shape=RoundedRectangle(cornerRadius:14)
        let hot=hovered==preset.id
        let summary=wheel.directions.indices.map { i in
            wheel.directions[i]+(wheel.order[i].isEmpty ? L("空位","Empty") : wheel.intent(wheel.order[i]).displayName)
        }.joined(separator:L("，",", "))
        let description=([preset.displayName,summary]+(missing.isEmpty ? [] : [issue])).joined(separator:L("，",", "))
        func select() { if !active { prefs.library.select(preset.id) } }
        return ZStack(alignment:.topTrailing) {
            Button(action:select) {
                VStack(alignment:.leading,spacing:8) {
                    cardTitle(preset.displayName,active:active)
                    preview(wheel)
                    if !missing.isEmpty { warning(issue,packs:missing) }
                }.padding(.horizontal,15).padding(.vertical,12)
                    .frame(maxWidth:.infinity,alignment:.leading)
                    .background(Color(nsColor:.controlBackgroundColor),in:shape)
                    .overlay(shape.fill(Color.accentColor.opacity(hot ? 0.065 : active ? 0.035 : 0)))
                    .overlay(shape.strokeBorder(active ? Color.accentColor : .secondary.opacity(hot ? 0.5 : 0.2),lineWidth:active ? 2 : 1))
                    .contentShape(shape)
            }.buttonStyle(.plain)
                .focusable()
                .onKeyPress(.space) { select(); return .handled }
                .accessibilityLabel(description)
                .accessibilityValue(active ? L("使用中","Active") : L("启用此预设","Activate this preset"))
                .accessibilityAddTraits(active ? .isSelected : [])
            Button { prefs.editingPreset=preset } label:{
                Image(systemName:"ellipsis").font(.system(size:15,weight:.semibold)).foregroundStyle(.secondary)
                    .frame(width:34,height:28).contentShape(Rectangle())
            }.buttonStyle(.plain).help(L("编辑预设","Edit preset")).accessibilityLabel(L("编辑","Edit")+preset.displayName)
                .padding(.trailing,9).padding(.top,10)
        }.overlay(alignment:.bottomTrailing) {
            reconnectButton(missing,for:preset).frame(height:24).padding(.trailing,15).padding(.bottom,12)
        }
        .contextMenu { actions(preset) }
        .onHover { inside in
            if inside { hovered=preset.id } else if hot { hovered=nil }
        }
    }

    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            if !prefs.wheel {
                HStack {
                    Text(L("轮盘已关闭，可继续编辑预设。","The wheel is off. You can still edit presets."))
                    Spacer()
                    Button(L("前往通用设置","Open General settings")) { prefs.pane = .general }
                }
            }
            LazyVGrid(columns:[GridItem(.flexible(),spacing:16),GridItem(.flexible())],spacing:16) {
                ForEach(prefs.library.items) { preset in card(preset) }
            }
        }
        .sheet(item:$prefs.editingPreset) { preset in PresetEditor(prefs:prefs,value:preset) }
        .sheet(item:$renaming) { preset in
            RenamePreset(prefs:prefs,value:preset)
        }
        .alert(L("删除预设？","Delete preset?"),isPresented:Binding(get:{deleting != nil},set:{if !$0 { deleting=nil }}),presenting:deleting) { preset in
            Button(L("取消","Cancel"),role:.cancel) {}
            Button(L("删除","Delete"),role:.destructive) { prefs.library.remove(preset.id) }
        } message:{ preset in Text(L("删除「","Delete “")+preset.displayName+L("」的配置，保留历史标注与共享意图。","”? Saved marks and shared intents will remain.")) }
    }
}

private struct RenamePreset:View {
    @ObservedObject var prefs:Preferences
    @ViewState var value:WorkPreset
    @Environment(\.dismiss) private var dismiss

    var body:some View {
        let valid=prefs.library.valid(value)
        VStack(alignment:.leading,spacing:14) {
            Text(L("重命名预设","Rename preset")).font(.headline)
            TextField(L("预设名称","Preset name"),text:Binding(get:{ value.displayName },set:{ value.policy.name=$0 }))
            Text(L("名称不能为空或重复，最多 24 字。","Use a unique name of 1–24 characters."))
                .foregroundStyle(valid ? Color.secondary : .orange)
            HStack {
                Spacer()
                Button(L("取消","Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("保存","Save")) {
                    prefs.library.save(value,activate:false)
                    dismiss()
                }.disabled(!valid).keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width:360)
    }
}

struct PresetEditor:View {
    @ObservedObject var prefs:Preferences
    @ViewState var value:WorkPreset
    @ViewState private var policyPage=false
    @ViewState private var selected=[String:String]()
    @ViewState private var deleting=false
    @Environment(\.dismiss) private var dismiss
    private var style:SignalStyle { prefs.style(for:value) }
    private var signal:Binding<String> {
        let style=self.style
        let key=style.rawValue
        return Binding(get:{
            if let id=selected[key],value.profile(style).catalog.contains(id) { return id }
            if value.id==prefs.library.active && style==prefs.wheelStyle && value.profile(style).catalog.contains(prefs.editingSignal) { return prefs.editingSignal }
            return value.profile(style).firstSignal ?? style.question
        },set:{ selected[self.style.rawValue]=$0 })
    }
    private var layout:some View {
        WheelEditor(prefs:prefs,preset:$value,selected:signal)
            .id(value.id)
    }
    private var manage:some View {
        let exists=prefs.library.items.contains { $0.id==value.id }
        return Menu(L("管理","Manage")) {
            Button(L("复制为新预设","Duplicate")) {
                let title=String(value.displayName.prefix(Language.ui == .english ? 19 : 20))
                value=value.duplicate()
                value.policy.name=title+L(" 副本"," Copy")
            }
            Button(L("导出当前草稿…","Export draft…")) { prefs.choosePresetExport(value) }
            Button(L("删除预设…","Delete preset…"),role:.destructive) { deleting=true }.disabled(!exists || prefs.library.items.count<2)
        }.fixedSize()
        .alert(L("删除预设？","Delete preset?"),isPresented:$deleting) {
            Button(L("取消","Cancel"),role:.cancel) {}
            Button(L("删除","Delete"),role:.destructive) { prefs.library.remove(value.id); dismiss() }
        } message:{ Text(L("删除这套预设，保留历史标注与共享意图。","Saved marks and shared intents will remain.")) }
    }
    private var policy:some View {
        VStack(alignment:.leading,spacing:18) {
            Picker(L("上下文信息量","Context detail"),selection:$value.policy.mode) {
                ForEach(ContextMode.allCases,id:\.self) { Text($0.title) }
            }.pickerStyle(.segmented)
            Text(value.policy.mode.detail).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Picker(L("配图偏好","Images"),selection:$value.policy.pictures) {
                ForEach(AttachmentPolicy.allCases,id:\.self) { Text($0.title) }
            }
            Toggle(L("默认展开文本","Use expanded text by default"),isOn:$value.policy.expanded)
            Toggle(L("分享原始来源（受全局设置限制）","Share original sources (subject to global settings)"),isOn:$value.policy.shareSource)
            TextField(L("预设要求（可选，最多 1000 字）","Preset instructions (optional, up to 1,000 characters)"),text:$value.policy.guide,axis:.vertical).lineLimit(2...5)
            Text(L("配图范围受设置中的「自动配图上限」限制。","The automatic image limit in Settings applies."))
                .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
    }
    private func save(activate:Bool) {
        guard prefs.library.valid(value) else { return }
        let id=signal.wrappedValue
        prefs.library.save(value,activate:activate)
        if prefs.library.active==value.id { prefs.editingSignal=id }
        dismiss()
    }
    var body:some View {
        let valid=prefs.library.valid(value)
        VStack(spacing:12) {
            HStack {
                Text(prefs.library.items.contains(where:{$0.id==value.id}) ? L("编辑预设","Edit preset") : L("新建预设","New preset")).font(.headline)
                TextField(L("预设名称，最多 24 字","Name, up to 24 characters"),text:Binding(get:{ value.displayName },set:{ value.policy.name=$0 }))
                Picker(L("预设内容","Preset options"),selection:$policyPage) {
                    Text(L("轮盘布局","Wheel layout")).tag(false)
                    Text(L("复制内容","Copy options")).tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width:232)
            }
            Divider()
            ScrollView {
                Group {
                    if policyPage { policy }
                    else { layout }
                }.frame(width:612,alignment:.leading).padding(.vertical,4)
            }.frame(height:440)
            Divider()
            HStack {
                manage
                if !prefs.missingPackIDs(for:value).isEmpty {
                    Label(L("素材不可用 · 暂用默认","Assets unavailable · Using defaults"),systemImage:"exclamationmark.triangle")
                        .foregroundStyle(.orange).font(.callout)
                }
                if !valid { Text(L("请检查预设名称和要求长度","Check the name and instructions")).foregroundStyle(.orange) }
                Spacer()
                Button(L("取消","Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                if value.id != prefs.library.active {
                    Button(L("仅保存","Save only")) { save(activate:false) }.disabled(!valid)
                }
                Button(L("保存并使用","Save & use")) { save(activate:true) }.disabled(!valid).keyboardShortcut(.defaultAction)
            }
        }.padding(18).frame(width:668).interactiveDismissDisabled()
    }
}
