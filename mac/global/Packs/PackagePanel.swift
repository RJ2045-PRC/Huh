import AppKit
import SwiftUI

struct PackagePanel:View {
    @ObservedObject var prefs:Preferences
    let style:SignalStyle
    let pack:SignalPack?
    let remove:()->Void
    @ViewState private var choice:String?
    @ViewState private var sequence=0
    private var selected:String { choice ?? style.question }

    private func use(_ label:String,selection:Binding<SignalStyle>)->some View {
        let active=selection.wrappedValue==style
        return Button { selection.wrappedValue=style } label:{
            HStack(spacing:5) {
                Image(systemName:active ? "checkmark.circle.fill" : "circle").foregroundStyle(active ? Color.accentColor : .secondary)
                Text(label)
            }.frame(width:Language.ui == .english ? 122 : 84)
        }.help(active ? L("已选为","Selected for ")+label+L("方案","") : L("设为","Use for ")+label+L("方案",""))
            .accessibilityAddTraits(active ? .isSelected : [])
    }
    private var header:some View {
        HStack(spacing:10) {
            VStack(alignment:.leading,spacing:5) {
                Text(style.displayName).font(.system(size:16,weight:.semibold)).lineLimit(1)
                Text(L("\(style.slots.count) 向  ·  \(style.catalog.count) 个标签  ·  ","\(style.slots.count) directions  ·  \(style.catalog.count) signals  ·  ")+(pack==nil ? L("内置","Built in") : L("本机目录","Local folder")))
                    .font(.callout).foregroundStyle(.secondary)
            }.help(pack?.manifest.source ?? L("Huh? 原生","Huh? Native"))
            Spacer()
            use(L("轮盘","Wheel"),selection:$prefs.wheelStyle)
            use(L("默认音效","Default sound"),selection:$prefs.audioStyle)
            if let pack {
                Menu {
                    Button(L("在 Finder 显示清单","Show manifest in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([pack.location.manifest]) }
                    Button(L("重新加载","Reload")) {
                        do { try prefs.reload(pack) } catch { prefs.packError=error.localizedDescription }
                    }
                    Divider()
                    Button(L("移除连接…","Disconnect…"),role:.destructive,action:remove)
                } label:{ Image(systemName:"ellipsis.circle") }.menuIndicator(.hidden).fixedSize().frame(width:40).help(L("管理此包","Manage pack"))
            } else { Color.clear.frame(width:40,height:24) }
        }
    }
    private var tiles:some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:8),spacing:6) {
            ForEach(style.catalog,id:\.self) { id in
                Button { choice=id; sequence=0 } label:{
                    VStack(spacing:2) {
                        SignalIcon(signal:id,pack:pack,side:27)
                        Text(style.standard(id).displayName).font(.system(size:11,weight:.medium)).lineLimit(1)
                    }.frame(maxWidth:.infinity).frame(height:56).foregroundStyle(.white)
                        .background(.white.opacity(selected==id ? 0.16 : 0.045),in:RoundedRectangle(cornerRadius:8))
                        .overlay(RoundedRectangle(cornerRadius:8).stroke(selected==id ? Color.yellow : .clear,lineWidth:1.5))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).help(style.standard(id).displayName)
            }
        }.padding(10).background(Color(red:0.07,green:0.13,blue:0.22),in:RoundedRectangle(cornerRadius:12))
    }
    var body:some View {
        VStack(spacing:14) {
            header
            tiles
            HStack(spacing:10) {
                Text(style.standard(selected).displayName).font(.headline).lineLimit(1)
                Text(pack?.sound(for:selected)==nil ? L("系统提示音","System sound") : L("包内音效","Pack sound")).font(.callout).foregroundStyle(.secondary)
                Spacer(minLength:65)
                Button { prefs.play(selected,bank:pack) } label:{ Label(L("试听音效","Play sound"),systemImage:"speaker.wave.2") }
                    .disabled(!prefs.audio).help(prefs.audio ? L("试听此标签","Play this signal") : L("请先开启声音","Enable sound first"))
                Button { sequence += 1 } label:{ Label(L("试看动效","Preview effect"),systemImage:"play.circle") }
            }.frame(height:33).overlay {
                PingPreview(signal:selected,pack:pack,sequence:sequence).id(selected)
                    .frame(width:120,height:120).scaleEffect(0.72).allowsHitTesting(false)
            }
        }.padding(16).background(Color.secondary.opacity(0.05),in:RoundedRectangle(cornerRadius:15))
            .overlay(RoundedRectangle(cornerRadius:15).stroke(.secondary.opacity(0.15)))
    }
}
