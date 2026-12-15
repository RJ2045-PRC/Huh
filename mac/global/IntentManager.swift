import SwiftUI

struct IntentManager:View {
    private enum Sheet:Identifiable {
        case edit(IntentTemplate), importFile, customize

        var id:String {
            switch self {
            case .edit(let template): template.id.uuidString
            case .importFile: "import"
            case .customize: "customize"
            }
        }
    }

    @ObservedObject var prefs:Preferences
    @ViewState private var sheet:Sheet?
    @ViewState private var removing:IntentTemplate?
    private var signal:String { prefs.editingSignal }

    private func createFromSignal() {
        var intent=prefs.profile.intent(signal).editableCopy
        intent.templateID=nil
        sheet = .edit(IntentTemplate(value:intent))
    }

    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text(L("使用中","In Use")+" · "+prefs.library.current.displayName).font(.headline).lineLimit(1)
                    .help(prefs.library.current.displayName)
                Spacer()
                Button(L("让 Agent 定制…","Customize with Agent…")) { sheet = .customize }
                Button(L("导入…","Import…")) { sheet = .importFile }
                    .accessibilityIdentifier("intent-import-open")
                Menu {
                    Button(L("导出整个意图库…","Export Entire Library…")) {
                        prefs.chooseIntentExport(prefs.templates,filename:"Huh-intents")
                    }
                    Button(L("从当前信号创建","Create from Current Signal"),action:createFromSignal)
                } label:{
                    Image(systemName:"ellipsis")
                }
                .menuIndicator(.hidden).fixedSize().accessibilityLabel(L("意图库操作","Intent Library Actions"))
                Button(L("新建意图","New Intent")) { sheet = .edit(IntentTemplate(value:SignalIntent("",""))) }
                    .buttonStyle(.borderedProminent)
            }
            HStack {
                Text(prefs.wheelStyle.displayName).font(.headline).lineLimit(1)
                Picker(L("信号","Signal"),selection:$prefs.editingSignal) {
                    ForEach(prefs.profile.catalog,id:\.self) { key in
                        let wheel=prefs.profile
                        let icon=wheel.icon(key,packs:prefs.packs)
                        let direction=wheel.order.firstIndex(of:key).map { wheel.directions[$0]+" · " } ?? ""
                        Text(direction+(icon.pack?.style.standard(icon.signal).displayName ?? SignalIntent.standard(icon.signal).displayName)).tag(key)
                    }
                }.frame(width:184)
                Image(systemName:"arrow.right")
                Text(prefs.profile.intent(signal).displayName).lineLimit(1)
                Spacer()
                Button(L("恢复默认","Restore Default")) { prefs.bind(nil,to:signal) }
            }.padding(14).background(.quaternary.opacity(0.4),in:RoundedRectangle(cornerRadius:10))
            Text(L("绑定立即作用于使用中的预设。编辑共享意图会同步到所有绑定的信号，已保存的标注保持原样。",
                   "Binding applies immediately to the active preset. Edits update every linked signal. Saved marks keep their original intents."))
                .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            ForEach(prefs.templates) { template in
                let value=template.value
                let bound=prefs.profile.intent(signal).templateID==template.id
                HStack(spacing:12) {
                    VStack(alignment:.leading,spacing:5) {
                        HStack {
                            Text(value.displayName).font(.headline)
                            Text((value.role ?? .note).title).foregroundStyle(.secondary)
                        }
                        Text(value.instruction.isEmpty ? L("未填写说明","No instruction") : value.displayInstruction)
                            .foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer()
                    Button { prefs.bind(template,to:signal) } label:{
                        ZStack {
                            Text(L("已绑定","Bound")).hidden()
                            Text(bound ? L("已绑定","Bound") : L("绑定","Bind"))
                        }
                    }.disabled(bound)
                    Button(L("编辑","Edit")) {
                        var draft=template
                        draft.value=template.value.editableCopy
                        sheet = .edit(draft)
                    }
                    Menu {
                        Button(L("导出意图…","Export Intent…")) {
                            prefs.chooseIntentExport([template],filename:template.value.displayName)
                        }
                        Button(L("删除意图…","Delete Intent…"),role:.destructive) { removing=template }
                    } label:{ Image(systemName:"ellipsis") }.menuIndicator(.hidden).fixedSize()
                        .accessibilityLabel(L("\(value.displayName)的操作","Actions for \(value.displayName)"))
                }
                Divider()
            }
        }
        .sheet(item:$sheet) { item in
            switch item {
            case .edit(let template): IntentForm(template:template,prefs:prefs)
            case .importFile: IntentImportSheet(prefs:prefs)
            case .customize: IntentCreatorSheet()
            }
        }
        .alert(L("删除意图？","Delete intent?"),isPresented:Binding(get:{removing != nil},set:{ if !$0 { removing=nil } }),presenting:removing) { item in
            Button(L("删除","Delete"),role:.destructive) { prefs.saveTemplates(prefs.templates.filter { $0.id != item.id }) }
            Button(L("取消","Cancel"),role:.cancel) {}
        } message:{ _ in Text(L("解除绑定，保留信号已有的意图和历史标注。","This removes the binding. Signals keep a copy of the intent and saved marks keep their original details.")) }
    }
}

private struct IntentForm:View {
    @ViewState var template:IntentTemplate
    @ObservedObject var prefs:Preferences
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        let name=IntentNames.trim(template.value.name)
        let nameKey=IntentNames.key(name)
        let duplicate=prefs.templates.contains {
            $0.id != template.id && (IntentNames.key($0.value.name)==nameKey || IntentNames.key($0.value.displayName)==nameKey)
        }
        let valid=IntentNames.valid(name,original:template.value.name) &&
            template.value.instruction.count<=SignalIntent.instructionLimit
        VStack(alignment:.leading,spacing:14) {
            Text(L("编辑意图","Edit intent")).font(.title2.bold())
            TextField(L("意图名称，最多 \(SignalIntent.nameLimit) 字","Intent name, up to \(SignalIntent.nameLimit) characters"),text:$template.value.name)
            Picker(L("语义角色","Role"),selection:Binding(get:{template.value.role ?? .note},set:{template.value.role=$0})) {
                ForEach(IntentRole.allCases,id:\.self) { Text($0.title) }
            }
            Text(L("意图说明与补充要求","Instruction")+" · \(template.value.instruction.count) / \(SignalIntent.instructionLimit)")
                .foregroundStyle(.secondary)
            TextEditor(text:$template.value.instruction).font(.body).frame(height:88)
                .accessibilityLabel(L("意图说明与补充要求","Instruction"))
            DisclosureGroup(L("高级设置","Advanced Settings")) {
                VStack(alignment:.leading,spacing:10) {
                    Toggle(L("只有一个目标时建议关联到它","Suggest a link when there is one target"),isOn:Binding(get:{template.value.link ?? false},set:{template.value.link=$0}))
                    Toggle(L("复制整屏时补充所在文字块","Include surrounding text with a full-screen handoff"),isOn:Binding(get:{template.value.surrounding ?? false},set:{template.value.surrounding=$0}))
                    Picker(L("图片偏好","Image Preference"),selection:Binding(get:{template.value.image ?? .automatic},set:{template.value.image=$0})) {
                        ForEach(ImagePreference.allCases,id:\.self) { Text($0.title) }
                    }
                    Text(L("图片偏好用于推荐整组范围。复制前可调整关联和配图。",
                           "This preference guides picture suggestions. You can adjust links and pictures before copying."))
                        .font(.callout).foregroundStyle(.secondary)
                }.padding(.top,8)
            }
            HStack {
                if duplicate { Text(L("名称已存在","Name already in use")).foregroundStyle(.orange) }
                else if !valid { Text(L("请检查名称和说明长度","Check the name and instruction length")).foregroundStyle(.secondary) }
                Spacer()
                Button(L("取消","Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("保存","Save")) {
                    template.value.name=name
                    var list=prefs.templates
                    if let i=list.firstIndex(where:{$0.id==template.id}) { list[i]=template }
                    else { list.append(template) }
                    prefs.saveTemplates(list)
                    dismiss()
                }.disabled(duplicate || !valid).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width:480)
    }
}
