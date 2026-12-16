import SwiftUI

struct PackGuide {
    let root:URL
    init(bundle:Bundle = .main) {
        root=bundle.bundleURL.appendingPathComponent(bundle.bundlePath.hasSuffix(".app") ? "Contents/Resources/PackGuide" : "PackGuide")
    }
    func read(_ file:String)throws->String { try String(contentsOf:root.appendingPathComponent(file),encoding:.utf8) }
    func instructions(theme:String = "",language:Language = Language.output)throws->String {
        let en=language == .english
        let guide=try read(en ? "guide.en.md" : "guide.md")
        guard let start=guide.range(of:en ? "## Agent task" : "## 直接交给 AI"),
              let end=guide.range(of:en ? "**Mixing**" : "**混搭**"), start.upperBound<end.lowerBound else {
            throw BridgeError(L("素材包指南不完整。","Incomplete pack guide."))
        }
        var content=String(guide[start.upperBound..<end.lowerBound])
        let subject=theme.trimmingCharacters(in:.whitespacesAndNewlines)
        let placeholder=en ? "Create a four-way “Reading notes” pack for Huh?" : "请为 Huh? 制作一套「阅读标注」"
        if !subject.isEmpty, let example=content.range(of:placeholder) {
            content.replaceSubrange(example,with:en ? "Create a four-way “\(subject)” pack for Huh?" : "请为 Huh? 制作一套「\(subject)」")
        }
        return """
        \(en ? "# Huh? asset pack task and requirements" : "# Huh? 素材制作任务与规范")
        \(content)
        \(en ? "## pack.json template" : "## pack.json 模板")
        \(try read(en ? "examples/pack.en.json" : "examples/pack.json"))
        \(en ? "## pack.schema.json (validate media and references separately)" : "## pack.schema.json（清单结构，仍需检查媒体和引用）")
        \(try read("examples/pack.schema.json"))
        """
    }

    // Produce a usable icon-only pack from the same template shipped to creators.
    func example(in parent:URL)throws->URL {
        let fm=FileManager.default
        let folder=parent.appendingPathComponent("Huh-Example",isDirectory:true)
        try fm.createDirectory(at:folder,withIntermediateDirectories:false)
        do {
            let textures=folder.appendingPathComponent("textures")
            try fm.createDirectory(at:textures,withIntermediateDirectories:false)
            var body=try JSONSerialization.jsonObject(with:Data(read(L("examples/pack.json","examples/pack.en.json")).utf8)) as? [String:Any] ?? [:]
            var signals=body["signals"] as? [String:[String:String]] ?? [:]
            for (key,signal) in ["ask":"?","alert":"!","confirm":"✓","flag":"⚑"] {
                guard let ctx=CGContext(data:nil,width:256,height:256,bitsPerComponent:8,bytesPerRow:0,
                                        space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
                else { throw BridgeError(L("无法创建示例画布。","Cannot create the example canvas.")) }
                ctx.translateBy(x:0,y:256); ctx.scaleBy(x:1,y:-1)
                guard NativeGlyph.solid.draw(signal,in:CGRect(x:20,y:20,width:216,height:216),color:.systemBlue,context:ctx),
                      let cg=ctx.makeImage(),let data=NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:])
                else { throw BridgeError(L("无法生成图标 · ","Cannot generate icon · ")+key) }
                try data.write(to:textures.appendingPathComponent(key+".png"))
                signals[key]?["sound"]=nil
            }
            body["signals"]=signals
            body["id"]="huh-example"; body["name"]=L("四向示例","Four-way example"); body["source"]=L("Huh? 内置图形，供本机练习","Built-in Huh? artwork for local practice")
            let manifest=folder.appendingPathComponent("pack.json")
            try JSONSerialization.data(withJSONObject:body,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]).write(to:manifest)
            try read("examples/pack.schema.json").write(to:folder.appendingPathComponent("pack.schema.json"),atomically:true,encoding:.utf8)
            try instructions(language:Language.ui).write(to:folder.appendingPathComponent(L("制作指南.md","Guide.md")),atomically:true,encoding:.utf8)
            _=try SignalPack(PackLocation(manifest:manifest,directory:folder))
            return folder
        } catch {
            try? fm.removeItem(at:folder)
            throw error
        }
    }
}

struct PackLibraryActions:View {
    @ObservedObject var prefs:Preferences
    let imported:(String)->Void
    @ViewState private var show=false
    @ViewState private var expanded=false
    @ViewState private var theme=""
    @ViewState private var status=""
    @ViewState private var instructions=""
    @ViewState private var preview:SignalPack?
    private let guide=PackGuide()

    private func startGuide() {
        do { instructions=try guide.instructions(); status="" }
        catch { instructions=""; status=error.localizedDescription }
        prefs.packError=""
        preview=nil
        expanded=false
        show=true
    }
    private func selectFiles() {
        status=""
        prefs.packError=""
        prefs.chooseAssets { pack in
            preview=pack
            show=true
        }
    }
    private func add(_ pack:SignalPack) {
        do {
            try prefs.connect(pack)
            show=false
            imported(pack.style.rawValue)
        } catch { status=error.localizedDescription }
    }
    private func exportExample() {
        let panel=NSOpenPanel()
        panel.canChooseDirectories=true
        panel.canChooseFiles=false
        panel.prompt=L("导出示例","Export example")
        panel.message=L("选择保存位置，将新建 Huh-Example 文件夹。","Choose a location for a new Huh-Example folder.")
        guard panel.runModal() == .OK, let url=panel.url else { return }
        do {
            let folder=try guide.example(in:url)
            NSWorkspace.shared.activateFileViewerSelecting([folder])
            status=L("已导出四向示例。可选择这个文件夹预览并导入。","Exported the four-way example. Choose the folder to preview and import.")
        } catch { status=error.localizedDescription }
    }
    private func copyInstructions() {
        do {
            let text=try guide.instructions(theme:theme)
            NSPasteboard.general.clearContents()
            status=NSPasteboard.general.setString(text,forType:.string) ? L("已复制。请粘贴给你的 AI，生成后选取素材文件夹。","Copied. Paste into your AI, then choose the folder it creates.") : L("复制失败，请重试。","Copy failed. Try again.")
        } catch { status=error.localizedDescription }
    }
    var body:some View {
        HStack {
            Button(L("让 AI 制作…","Create with AI…"),action:startGuide)
            Button(action:selectFiles) { Label(L("导入素材包…","Import pack…"),systemImage:"plus") }
                .buttonStyle(.borderedProminent)
        }.controlSize(.large).sheet(isPresented:$show) {
            VStack(alignment:.leading,spacing:14) {
                if let pack=preview {
                    Text(L("预览素材包","Preview pack")).font(.title2.bold())
                    Text(pack.style.displayName).font(.headline)
                    Text(L("\(pack.style.slots.count) 个方向 · \(pack.style.catalog.count) 个信号","\(pack.style.slots.count) directions · \(pack.style.catalog.count) signals")).foregroundStyle(.secondary)
                    ScrollView {
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:82))],spacing:10) {
                            ForEach(pack.style.catalog,id:\.self) { key in
                                VStack {
                                    SignalIcon(signal:key,pack:pack,side:28).padding(6)
                                        .background(Color(red:0.07,green:0.13,blue:0.22),in:RoundedRectangle(cornerRadius:8))
                                    Text(pack.style.standard(key).displayName).lineLimit(1)
                                }.padding(5).frame(maxWidth:.infinity)
                            }
                        }
                    }.frame(maxHeight:180)
                    Text(L("加入素材库后，可试听、试看，再选择要应用的轮盘或声音。","Add to Assets to preview effects and sounds before applying the wheel or audio.")).foregroundStyle(.secondary)
                    if !status.isEmpty { Text(status).foregroundStyle(.secondary).textSelection(.enabled) }
                    if !prefs.packError.isEmpty { Text(prefs.packError).foregroundStyle(.orange) }
                    HStack {
                        Button(L("重新选择…","Choose again…"),action:selectFiles)
                        Spacer()
                        Button(L("取消","Cancel")) { show=false }.keyboardShortcut(.cancelAction)
                        Button(L("加入素材库","Add to Assets")) { add(pack) }.keyboardShortcut(.defaultAction).disabled(!prefs.packError.isEmpty)
                    }
                } else {
                    Text(L("让 AI 制作素材包","Create a pack with AI")).font(.title2.bold())
                    Text(L("告诉你的 AI 想要的主题，Huh? 会附上图标、音效和文件格式要求。","Describe a theme for your AI. Huh? includes icon, sound and file requirements.")).foregroundStyle(.secondary)
                    TextField(L("素材主题，例如复古像素或论文审阅","Theme, e.g. retro pixels or paper review"),text:$theme)
                    Button(L("复制制作要求","Copy instructions"),action:copyInstructions).disabled(instructions.isEmpty)
                    DisclosureGroup(L("查看格式要求与示例","View requirements and example"),isExpanded:$expanded) {
                        VStack(alignment:.leading,spacing:8) {
                            ScrollView { Text(verbatim:instructions).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }
                                .frame(height:118)
                            Button(L("导出四向示例…","Export four-way example…"),action:exportExample)
                        }.padding(.top,6)
                    }
                    Divider()
                    Text(L("收到素材后，选择文件夹预览。ZIP 文件请先解压。","Select the folder to preview your pack. Unzip archives first.")).foregroundStyle(.secondary)
                    if !status.isEmpty { Text(status).textSelection(.enabled) }
                    if !prefs.packError.isEmpty { Text(prefs.packError).foregroundStyle(.orange) }
                    HStack {
                        Button(L("关闭","Close")) { show=false }.keyboardShortcut(.cancelAction)
                        Spacer()
                        Button(L("选择制作好的素材包…","Choose finished pack…"),action:selectFiles)
                    }
                }
            }.padding(22).frame(width:475)
        }
    }
}
