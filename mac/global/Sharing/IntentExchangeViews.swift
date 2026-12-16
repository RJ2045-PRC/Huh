import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
extension Preferences {
    func chooseIntentExport(_ selection:[IntentTemplate],filename:String) {
        let panel=NSSavePanel()
        panel.title=L("导出意图","Export intents")
        panel.message=L("JSON 包含意图名称、说明和高级设置。分享前请检查这些文字。",
                        "The JSON includes intent names, instructions and preferences. Review the text before sharing.")
        panel.prompt=L("保存 JSON","Save JSON")
        panel.allowedContentTypes=[.json]
        let separators=CharacterSet(charactersIn:"/:").union(.controlCharacters)
        let name=IntentNames.trim(filename.components(separatedBy:separators).joined(separator:"-"))
        panel.nameFieldStringValue=(name.isEmpty ? "Huh-intents" : name)+".json"
        guard panel.runModal() == .OK,let url=panel.url else { return }
        do { try exportIntents(selection,to:url) }
        catch {
            let alert=NSAlert()
            alert.alertStyle = .warning
            alert.messageText=L("无法导出意图","Couldn’t export intents")
            alert.informativeText=error.localizedDescription
            alert.addButton(withTitle:L("好","OK"))
            alert.runModal()
        }
    }
}

private struct IntentDropArea:NSViewRepresentable {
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

struct IntentImportSheet:View {
    @ObservedObject var prefs:Preferences
    @ViewState private var request:IntentImport?
    @ViewState private var targeted=false
    @ViewState private var error=""
    @Environment(\.dismiss) private var dismiss

    init(prefs:Preferences,preview:IntentImport?=nil) {
        self.prefs=prefs
        _request=ViewState(initialValue:preview)
    }

    private func receive(_ urls:[URL])->Bool {
        guard urls.count==1,let url=urls.first else {
            error=L("请一次选择一个 JSON 意图文件。","Choose one JSON intent file at a time.")
            return false
        }
        do {
            request=try prefs.prepareIntentImport(from:url)
            error=""
            return true
        } catch {
            self.error=error.localizedDescription
            return false
        }
    }

    private func choose() {
        let panel=NSOpenPanel()
        panel.title=L("导入意图","Import intents")
        panel.prompt=L("预览","Preview")
        panel.allowedContentTypes=[.json]
        panel.canChooseDirectories=false
        panel.allowsMultipleSelection=false
        if panel.runModal() == .OK { _=receive(panel.urls) }
    }

    private var filePicker:some View {
        VStack(alignment:.leading,spacing:16) {
            Text(L("导入意图","Import intents")).font(.title2.bold())
            VStack(spacing:9) {
                Image(systemName:"arrow.down.doc").font(.system(size:34,weight:.medium)).foregroundStyle(Color.accentColor)
                Text(targeted ? L("松开即可预览","Release to preview") : L("将意图文件拖到这里","Drop an intent file here"))
                    .font(.title3.weight(.medium))
                if error.isEmpty || targeted {
                    Text(L("单个 JSON 文件，最大 1 MiB","One JSON file, up to 1 MiB")).foregroundStyle(.secondary)
                } else {
                    Label(error,systemImage:"exclamationmark.triangle").foregroundStyle(.orange)
                        .lineLimit(3).multilineTextAlignment(.center)
                }
            }.padding(.horizontal,14).frame(maxWidth:.infinity).frame(height:162)
                .background(targeted ? Color.accentColor.opacity(0.10) : Color.clear,in:RoundedRectangle(cornerRadius:10))
                .overlay { RoundedRectangle(cornerRadius:10).strokeBorder(targeted ? Color.accentColor : .secondary,
                                                                          style:StrokeStyle(lineWidth:1,dash:[5,4])) }
                .overlay { IntentDropArea(targeted:$targeted,receive:receive,choose:choose) }
                .accessibilityIdentifier("intent-import-drop")
            HStack {
                Spacer()
                Button(L("取消","Cancel"),role:.cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("选择文件…","Choose File…"),action:choose).keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width:456)
    }

    private func row(_ item:IntentImport.Row)->some View {
        let intent=item.value
        let role=(intent.role ?? .note).title
        let image=(intent.image ?? .automatic).title
        let link=intent.link == true ? L("开启","On") : L("关闭","Off")
        let context=intent.surrounding == true ? L("开启","On") : L("关闭","Off")
        return VStack(alignment:.leading,spacing:5) {
            HStack(alignment:.firstTextBaseline) {
                Text(verbatim:item.sourceName).font(.headline)
                if item.action == .rename {
                    Image(systemName:"arrow.right").foregroundStyle(.secondary)
                    Text(verbatim:intent.name).font(.headline)
                }
                Spacer(minLength:12)
                if item.action == .rename {
                    Text(L("重命名","Renamed")).foregroundStyle(.orange)
                } else if item.action == .skip {
                    Text(L("重复，跳过","Duplicate, skipped")).foregroundStyle(.secondary)
                }
            }
            Text(verbatim:intent.instruction.isEmpty ? L("无说明","No instruction") : intent.instruction)
                .textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                .foregroundStyle(intent.instruction.isEmpty ? .secondary : .primary)
            Text(L("角色 \(role) · 图片 \(image) · 关联建议 \(link) · 周边文字 \(context)",
                   "Role \(role) · Images \(image) · Suggested links \(link) · Surrounding text \(context)"))
                .font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical,5).frame(maxWidth:.infinity,alignment:.leading)
    }

    private func add(_ request:IntentImport) {
        do {
            try prefs.addImportedIntents(request)
            dismiss()
        } catch {
            self.error=error.localizedDescription
            self.request=prefs.refreshedIntentImport(request)
        }
    }

    private func preview(_ request:IntentImport)->some View {
        let added=request.addedCount
        let renamed=request.renamedCount
        let skipped=request.skippedCount
        return VStack(alignment:.leading,spacing:12) {
            Text(L("预览导入的意图","Preview intent import")).font(.title2.bold())
            Text(verbatim:request.filename).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Text(L("新增 \(added) 条（重命名 \(renamed) 条） · 跳过 \(skipped) 条",
                   "\(added) to add (\(renamed) renamed) · \(skipped) to skip"))
                .font(.headline).monospacedDigit()
            Divider()
            ScrollView {
                LazyVStack(alignment:.leading,spacing:6) {
                    if request.rows.isEmpty {
                        Text(L("文件里没有意图。","The file contains no intents.")).foregroundStyle(.secondary)
                    }
                    ForEach(request.rows.indices,id:\.self) { index in
                        row(request.rows[index])
                        if index<request.rows.count-1 { Divider() }
                    }
                }.padding(.trailing,10)
            }.frame(height:324)
            Divider()
            HStack {
                VStack(alignment:.leading,spacing:5) {
                    if !error.isEmpty { Text(verbatim:error).foregroundStyle(.orange) }
                    Text(L("导入后可在意图库绑定到轮盘。","Bind imported intents to signals in the Intent Library."))
                        .foregroundStyle(.secondary)
                }.fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:10)
                Button(L("重新选择…","Choose Another…"),action:choose)
                Button(L("取消","Cancel"),role:.cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("导入意图","Import Intents")) { add(request) }
                    .disabled(added==0).keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("intent-import-confirm")
            }
        }.padding(20).frame(width:624).accessibilityIdentifier("intent-import-preview")
    }

    var body:some View {
        if let request { preview(request) }
        else { filePicker }
    }
}

enum IntentCreator {
    static func instructions(workflow:String)->String {
        let detail=IntentNames.trim(workflow)
        return A("""
        请为我制作一个可导入 Huh? 意图库的 JSON 文件。Huh? 让用户先在屏幕上指向内容，再用轮盘信号说明希望 AI 如何处理这个位置。

        我的使用场景：\(detail.isEmpty ? "先向我了解常见任务，以及我希望每次标注后得到什么结果。" : detail)

        为不同动作各写一条短说明，明确 AI 应该检查、解释、修改或保留什么。名称使用简短、可区分的动词短语，我会在轮盘里识别它们。用简体中文写名称和说明，除非我指定其他语言。

        输出一个 UTF-8 的 .json 文件，最大 1 MiB。顶层包含 format（固定为 "huh.intents"）、version（数字 1）和 intents（数组）。每条包含下面六个字段：
        - name：必填，去掉首尾空格后为 1–24 字，名称唯一，不含控制字符。
        - instruction：最多 500 字，可留空。
        - role：固定选项 note（标注）、question（提问）、check（核查）、target（目标）、reference（参考）、keep（保留）、compare（对比）、avoid（避免）、bookmark（标记）。
        - link：布尔值。仅当这条意图适合关联到当前唯一的目标时设为 true。
        - surrounding：布尔值。需要在复制整屏时附上所在文字块，才设为 true。
        - image：固定选项 automatic（自动）、text（文字优先）、image（图片优先）。

        示例：
        {"format":"huh.intents","version":1,"intents":[{"name":"核对量纲","instruction":"列出各项单位，确认等式两侧量纲一致。","role":"check","link":false,"surrounding":false,"image":"text"}]}
        字段、格式标识与枚举值使用示例规定的英文。只使用意图配置，省略本机路径、预设和轮盘绑定、截图、历史记录及标识符。生成后请检查格式和长度。
        ""","""
        Create a JSON file I can import into the Huh? Intent Library. Huh? lets users point at something on screen and signal what they want AI to do with it.

        My workflow: \(detail.isEmpty ? "Ask me what I typically mark and what outcome I want from each mark." : detail)

        Write one short instruction per action and specify what AI should check, explain, change or preserve. Give each action a short, distinct name I can recognize on a wheel. Use English for names and instructions unless I specify another language.

        Output one UTF-8 .json file up to 1 MiB. Include format (the literal "huh.intents"), version (the number 1), and the intents array at the top level. Each intent has six fields:
        - name: 1–24 characters after trimming, unique, with no control characters.
        - instruction: up to 500 characters. An empty string is allowed.
        - role: note, question, check, target, reference, keep, compare, avoid, or bookmark.
        - link: boolean. Set to true to suggest a link when there is exactly one target.
        - surrounding: boolean. Set to true if a full-screen handoff should include the surrounding text block.
        - image: automatic, text (prefer text), or image (prefer an image).

        Example:
        {"format":"huh.intents","version":1,"intents":[{"name":"Check Dimensions","instruction":"List the units of each term and check dimensional consistency across the equation.","role":"check","link":false,"surrounding":false,"image":"text"}]}
        Keep field names, the format identifier, and enum values in English. Include only intent configuration. Omit local paths, preset and wheel bindings, screenshots, history, and identifiers. Validate the format and lengths before returning the file.
        """)
    }
}

struct IntentCreatorSheet:View {
    @ViewState private var workflow=""
    @ViewState private var status=""
    @Environment(\.dismiss) private var dismiss

    private func copy() {
        let board=NSPasteboard.general
        board.clearContents()
        let copied=board.setString(IntentCreator.instructions(workflow:workflow),forType:.string)
        status=copied ? L("已复制。请粘贴给你的 Agent，再导入生成的 JSON。",
                          "Copied. Paste into your Agent, then import the JSON it creates.")
            : L("复制失败，请重试。","Couldn’t copy. Try again.")
    }

    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text(L("让你的 Agent 定制意图","Customize with Your Agent")).font(.title2.bold())
            Text(L("复制制作要求给你的 Agent，拿到 JSON 后在意图库预览并导入。",
                   "Give your Agent these instructions, then preview and import its JSON in the Intent Library."))
                .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            TextField(L("使用场景（选填），如代码评审","Optional workflow, e.g. code review"),text:$workflow)
                .onChange(of:workflow) { status="" }
            DisclosureGroup(L("查看制作要求","View Instructions")) {
                ScrollView {
                    Text(verbatim:IntentCreator.instructions(workflow:workflow)).textSelection(.enabled)
                        .frame(maxWidth:.infinity,alignment:.leading)
                }.frame(height:155).padding(.top,6)
            }
            Text(verbatim:status.isEmpty ? " " : status).foregroundStyle(.secondary).lineLimit(2)
            HStack {
                Spacer()
                Button(L("关闭","Close")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("复制制作要求","Copy Instructions"),action:copy).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width:512)
    }
}
