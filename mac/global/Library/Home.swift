import SwiftUI

struct HistoryGroup: Identifiable {
    let id: URL
    let marks: [Mark]
    // Supplied only for the immediate copy. The history list never retains a full screen.
    var frozenImage:CGImage?
    var first: Mark { marks[0] }
    var sources:String {
        var seen=Set<String>()
        return marks.map { $0.displayApp ?? L("未知应用","Unknown app") }.filter { seen.insert($0).inserted }.joined(separator:L("、",", "))
    }
    var title: String {
        let mark=first
        let text=mark.note.isEmpty ? mark.selected.displayText : mark.note
        return text.isEmpty ? mark.summary : text.replacingOccurrences(of:"\n",with:" ")
    }
    func matches(_ query:String) -> Bool {
        query.isEmpty || marks.contains { mark in
            [mark.note,mark.selected.text,mark.sourceApp ?? "",mark.preset?.name ?? "",mark.signal,mark.summary,mark.intent?.name ?? "",mark.intent?.instruction ?? "",
             mark.preset?.displayName ?? "",mark.intent?.displayName ?? "",mark.intent?.displayInstruction ?? "",mark.selected.displayText]
                .contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }
}

final class HistoryList: ObservableObject {
    @Published private(set) var groups: [HistoryGroup]=[]
    @Published private(set) var selected=Set<URL>()
    var clickModifiers:NSEvent.ModifierFlags=[]
    private(set) var anchor:URL?
    private(set) var cursor:URL?
    var selection:URL? {
        get { cursor }
        set {
            cursor=newValue; anchor=newValue
            selected=newValue.map { [$0] } ?? []
        }
    }
    @Published private var activeMark:(group:URL,index:Int)?
    func pin(in group:HistoryGroup)->Int {
        guard let activeMark,activeMark.group==group.id,group.marks.indices.contains(activeMark.index) else { return 0 }
        return activeMark.index
    }
    func selectPin(_ index:Int,in group:HistoryGroup) {
        guard group.marks.indices.contains(index) else { return }
        activeMark=(group.id,index)
    }
    func resetPin() {
        if activeMark != nil { activeMark=nil }
    }
    @Published var removal:[HistoryGroup]?
    @Published var reveal:URL?
    @Published var searchRequest=0
    enum Filter:String,CaseIterable {
        case all="全部记录", favorites="我的收藏", pending="稍后处理"
        var title:String {
            switch self {
            case .all: return L("全部记录","All records")
            case .favorites: return L("我的收藏","Favorites")
            case .pending: return L("稍后处理","Later")
            }
        }
    }
    @Published var filter:Filter = .all
    var onlyPending:Bool { filter == .pending }
    private let store:UserDefaults
    @Published private var favorites:Set<String> { didSet { store.set(Array(favorites),forKey:"favorites") } }
    init(store:UserDefaults) {
        self.store=store
        favorites=Set(store.stringArray(forKey:"favorites") ?? [])
    }
    func starred(_ group:HistoryGroup)->Bool { favorites.contains(group.id.lastPathComponent) }
    func star(_ group:HistoryGroup) { favorites.formSymmetricDifference([group.id.lastPathComponent]) }
    func visible(_ bridge:Bridge)->[HistoryGroup] {
        groups.filter { group in
            (filter == .all || (filter == .favorites ? starred(group) : bridge.queued(group))) && group.matches(query)
        }
    }
    func chosen(in rows:[HistoryGroup])->[HistoryGroup] { rows.filter { selected.contains($0.id) } }

    func reconcile(_ ids:[URL]) {
        let remaining=selected.intersection(ids)
        guard !remaining.isEmpty else { selection=ids.first; return }
        if let id=cursor,!remaining.contains(id) { cursor=ids.first(where:remaining.contains) }
        if let id=anchor,!remaining.contains(id) { anchor=cursor }
        selected=remaining
    }
    func select(_ id:URL,in rows:[HistoryGroup],modifiers:NSEvent.ModifierFlags=[]) {
        guard let i=rows.firstIndex(where:{$0.id==id}) else { return }
        if modifiers.contains(.shift),let anchor,let j=rows.firstIndex(where:{$0.id==anchor}) {
            let range=Set(rows[min(i,j)...max(i,j)].map(\.id))
            cursor=id
            selected=modifiers.contains(.command) ? selected.union(range) : range
        } else if modifiers.contains(.command) {
            var next=selected
            next.formSymmetricDifference([id])
            cursor=next.contains(id) ? id : rows.first(where:{next.contains($0.id)})?.id
            anchor=cursor
            selected=next
        } else { selection=id }
    }
    func selectAll(_ rows:[HistoryGroup]) {
        anchor=rows.first?.id
        cursor=rows.last?.id
        selected=Set(rows.map(\.id))
    }
    func step(_ delta:Int,rows:[HistoryGroup],modifiers:NSEvent.ModifierFlags) {
        guard !rows.isEmpty else { return }
        let last=rows.count-1
        let edge=delta<0 ? 0 : last
        let start=rows.firstIndex { $0.id==cursor } ?? (delta<0 ? last+1 : -1)
        let index=modifiers.contains(.command) ? edge : min(last,max(0,start+delta))
        select(rows[index].id,in:rows,modifiers:modifiers.intersection(.shift))
        reveal=rows[index].id
    }

    private struct Trashed {
        let group:HistoryGroup
        let url:URL
        let favorite:Bool
        let pending:Bool
    }
    private var undoStack=[[Trashed]]()
    private var redoStack=[[HistoryGroup]]()
    var canUndo:Bool { !undoStack.isEmpty }
    var canRedo:Bool { !redoStack.isEmpty }
    static func moveToTrash(_ url:URL)throws->URL? {
        var result:NSURL?
        try FileManager.default.trashItem(at:url,resultingItemURL:&result)
        return result as URL?
    }
    func requestRedo() { removal=redoStack.last }

    // Freeze the confirmed IDs. Only successful moves change the list, favorites or queue.
    func trash(_ batch:[HistoryGroup],bridge:Bridge,
               move:(URL)throws->URL? = HistoryList.moveToTrash) {
        guard !bridge.busy,bridge.outgoing==nil,!batch.isEmpty else { return }
        let snapshot=Set(batch.map(\.id))
        let targets=groups.filter { snapshot.contains($0.id) && UUID(uuidString:$0.id.lastPathComponent) != nil }
        var moved=Set<URL>(),undo=[Trashed]()
        var failure:String?
        let rows=visible(bridge)
        let index=rows.firstIndex { snapshot.contains($0.id) } ?? 0
        for group in targets {
            do {
                if let url=try move(group.id) {
                    undo.append(Trashed(group:group,url:url,favorite:starred(group),pending:bridge.queued(group)))
                }
                moved.insert(group.id)
            } catch { failure=error.localizedDescription }
        }
        if !moved.isEmpty {
            generation += 1
            if redoStack.last?.map(\.id)==batch.map(\.id) { redoStack.removeLast() }
            else { redoStack.removeAll() }
            if !undo.isEmpty { undoStack.append(undo) }
            let keys=moved.map(\.lastPathComponent)
            favorites.subtract(keys)
            bridge.pending.subtract(keys)
            groups.removeAll { moved.contains($0.id) }
            let remaining=visible(bridge)
            let failed=remaining.filter { snapshot.contains($0.id) }
            if !failed.isEmpty { selectAll(failed) }
            else if !selected.isDisjoint(with:moved) {
                selection=remaining.isEmpty ? nil : remaining[min(index,remaining.count-1)].id
                reveal=selection
            }
        }
        let missed=snapshot.count-moved.count
        let hint=undo.isEmpty ? "" : L(" · ⌘Z 撤销"," · ⌘Z Undo")
        bridge.notice=L("已移到废纸篓 \(moved.count) 组","Moved to Trash · \(moved.count)")+hint+(missed>0 ? L("，\(missed) 组未移动 · "," · Failed to move \(missed) · ")+(failure ?? L("记录已变化","Records changed")) : "")
    }
    func undoTrash(_ bridge:Bridge) {
        guard !bridge.busy,bridge.outgoing==nil,let batch=undoStack.popLast() else { return }
        var restored=[HistoryGroup](),failed=[Trashed]()
        for entry in batch {
            let target=entry.group.id
            do {
                // moveItem refuses to overwrite a record restored elsewhere.
                try FileManager.default.moveItem(at:entry.url,to:target)
                if entry.favorite { favorites.insert(target.lastPathComponent) }
                if entry.pending { bridge.pending.insert(target.lastPathComponent) }
                restored.append(entry.group)
            } catch { failed.append(entry) }
        }
        if !failed.isEmpty { undoStack.append(failed) }
        if !restored.isEmpty {
            generation += 1
            redoStack.append(restored)
            groups=(groups+restored).sorted { $0.first.date>$1.first.date }
            let ids=Set(restored.map(\.id))
            let matches=visible(bridge).filter { ids.contains($0.id) }
            if !matches.isEmpty { selectAll(matches); reveal=matches.first?.id }
        }
        bridge.notice=L("已恢复 \(restored.count) 组","Restored · \(restored.count)")+(failed.isEmpty ? "" : L("，\(failed.count) 组无法恢复，请检查废纸篓与原目录。"," · Could not restore \(failed.count). Check the Trash and the original folder."))
    }
    @Published var query=""
    private var generation=0
    func refresh(_ store:Archive) {
        generation += 1
        let version=generation
        DispatchQueue.global(qos:.userInitiated).async { [self] in
            let groups=store.recent().map { HistoryGroup(id:$0.0,marks:store.read($0.0,first:$0.1)) }
            DispatchQueue.main.async {
                if self.generation == version { self.groups=groups }
            }
        }
    }
}


struct HomeView:View {
    @ObservedObject var prefs:Preferences
    @ObservedObject var history:HistoryList
    @ObservedObject var bridge:Bridge
    let capture:()->Void
    let practice:()->Void
    let records:()->Void
    @ViewState private var collapsed:Bool?
    @FocusState private var searching:Bool
    private var visible:[HistoryGroup] {
        history.visible(bridge)
    }
    private var chosen:[HistoryGroup] { history.chosen(in:visible) }
    private var current:HistoryGroup? { chosen.first { $0.id==history.selection } ?? chosen.first }

    private func entry(_ group:HistoryGroup,rows:[HistoryGroup])->some View {
        let date=group.first.date
        let chosen=history.selected.contains(group.id)
        return Button {
            searching=false
            history.select(group.id,in:rows,modifiers:history.clickModifiers)
        } label:{
            VStack(alignment:.leading,spacing:6) {
                HStack(spacing:5) {
                    Text(group.title).lineLimit(2).font(.system(size:14,weight:.medium)).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:2)
                    if history.starred(group) { Image(systemName:"star.fill").foregroundStyle(.orange).font(.caption) }
                    if bridge.queued(group) { Circle().fill(Color.accentColor).frame(width:6,height:6) }
                }
                HStack(spacing:4) {
                    Image(systemName:group.first.sourceApp=="练习" ? "graduationcap" : "macwindow").frame(width:16)
                    Text(group.sources+L(" · \(group.marks.count) 处"," · Marks \(group.marks.count)")).lineLimit(1).help(group.sources)
                    Spacer()
                    Text(date,style:.time).monospacedDigit()
                }.font(.caption).foregroundStyle(.secondary)
            }.padding(.horizontal,11).padding(.vertical,12).frame(maxWidth:.infinity,alignment:.leading)
                .background(chosen ? Color.accentColor.opacity(0.14) : .clear,in:RoundedRectangle(cornerRadius:9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .contextMenu { actions(group) }
    }
    @ViewBuilder private func actions(_ group:HistoryGroup)->some View {
        let batch=history.selected.contains(group.id) ? chosen : [group]
        Button(L("复制标注","Copy marks")) { bridge.copy(groups:batch) }.disabled(bridge.busy)
        Button(L("预览并编辑…","Preview & edit…")) { bridge.prepare(groups:batch) }.disabled(bridge.busy)
        Divider()
        if batch.count==1 {
            Button(history.starred(group) ? L("取消收藏","Remove from favorites") : L("收藏","Add to favorites")) { history.star(group) }
            Button(bridge.queued(group) ? L("移出稍后处理","Remove from Later") : L("加入稍后处理","Add to Later")) { bridge.toggle(group) }
        }
        Button(L("在 Finder 显示","Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting(batch.map(\.id)) }
        Divider()
        Button(L("移到废纸篓（\(batch.count) 组）…","Move to Trash (\(batch.count))…"),role:.destructive) { history.removal=batch }.disabled(bridge.busy)
    }
    private func heading(_ date:Date)->String {
        if Calendar.current.isDateInToday(date) { return L("今天","Today") }
        if Calendar.current.isDateInYesterday(date) { return L("昨天","Yesterday") }
        return date.formatted(.dateTime.year().month().day().locale(Language.locale))
    }
    private var timeline:some View {
        let matches=visible
        let days=Dictionary(grouping:matches) { Calendar.current.startOfDay(for:$0.first.date) }
        return VStack(spacing:0) {
            HStack {
                Text(history.filter.title).font(.system(size:18,weight:.semibold))
                Spacer()
                Text(history.selected.count>1 ? L("已选 \(history.selected.count) 组","\(history.selected.count) selected") : L("\(matches.count) 组","\(matches.count)")).foregroundStyle(.secondary).monospacedDigit()
            }.padding(.horizontal,18).frame(height:60)
            HStack(spacing:6) {
                Button { searching=true } label:{ Image(systemName:"magnifyingglass") }
                    .buttonStyle(.plain).keyboardShortcut("f").help(L("搜索标注 ⌘F","Search marks ⌘F"))
                TextField(L("搜索批注、原文、应用","Search notes, text, apps"),text:$history.query).textFieldStyle(.plain).focused($searching)
                    .onSubmit { searching=false }
                    .onChange(of:history.searchRequest) { searching=true }
                if !history.query.isEmpty {
                    Button { history.query="" } label:{ Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain).help(L("清空搜索","Clear search"))
                }
            }.padding(.horizontal,9).frame(height:31)
                .background(Color.secondary.opacity(0.09),in:RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).stroke(searching ? Color.accentColor : .clear))
                .padding(.horizontal,13).padding(.bottom,10)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:2) {
                        ForEach(days.keys.sorted(by:>),id:\.self) { day in
                            Text(heading(day)).font(.caption.bold()).foregroundStyle(.secondary)
                                .padding(.leading,10).padding(.top,10).padding(.bottom,5)
                            ForEach(days[day] ?? []) { group in entry(group,rows:matches).id(group.id) }
                        }
                        if matches.isEmpty {
                            Text(history.query.isEmpty ? L("暂无记录","No records yet") : L("没有匹配的记录","No matching records"))
                                .font(.callout).foregroundStyle(.secondary).frame(maxWidth:.infinity).padding(.top,24)
                        }
                    }.padding(.horizontal,9)
                }.id(history.filter)
                .onChange(of:history.reveal) {
                    if let id=history.reveal { proxy.scrollTo(id); history.reveal=nil }
                }
            }
        }.background(Color(nsColor:.controlBackgroundColor).opacity(0.55))
    }
    private func markRow(_ group:HistoryGroup,_ i:Int,showApp:Bool)->some View {
        let m=group.marks[i]
        let pin=history.pin(in:group)
        return Button { history.selectPin(i,in:group) } label:{
            HStack(alignment:.top,spacing:11) {
                Image(nsImage:RecordMark.badgeImage(m,index:i)).fixedSize()
                    .accessibilityLabel(L("标注 \(i+1)，\(m.count) 次","Mark \(i+1), count \(m.count)"))
                VStack(alignment:.leading,spacing:5) {
                    HStack(alignment:.firstTextBaseline,spacing:9) {
                        Text(m.intent?.displayName ?? SignalIntent.standard(m.signal).displayName).font(.headline)
                        Text(m.note.isEmpty ? m.selected.displayText : m.note).lineLimit(pin==i ? nil : 1)
                    }
                    if showApp {
                        Text(m.displayApp ?? L("未知应用","Unknown app")).font(.caption).foregroundStyle(.secondary)
                    }
                    if pin==i,let intent=m.intent,!intent.instruction.isEmpty {
                        Text(intent.displayInstruction).font(.callout).foregroundStyle(.secondary)
                    }
                }.padding(.top,2)
                Spacer()
            }.padding(10).background(Color.secondary.opacity(pin==i ? 0.08 : 0),in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func detail(_ group:HistoryGroup,height:CGFloat)->some View {
        let source=group.first.verifiedApp
        let showApp=group.marks.contains { $0.verifiedApp != source }
        return ScrollViewReader { proxy in
            VStack(alignment:.leading,spacing:15) {
                HStack {
                    Text(group.title).font(.system(size:22,weight:.semibold)).lineLimit(2).textSelection(.enabled)
                    Spacer(minLength:0)
                }
                RecordThumbnail(group:group,selected:history.pin(in:group),height:max(240,height*0.49),
                                visible:prefs.pane==nil) { index in
                    history.selectPin(index,in:group)
                    proxy.scrollTo(index)
                }
                HStack {
                    Text(L("标注","Marks")).font(.headline)
                    Text(L("\(group.marks.count) 处","\(group.marks.count)")).foregroundStyle(.secondary)
                }.padding(.top,4)
                VStack(spacing:2) {
                    ForEach(group.marks.indices,id:\.self) { i in markRow(group,i,showApp:showApp).id(i) }
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,26).padding(.bottom,16)
        }
    }
    private func footer(_ batch:[HistoryGroup],group:HistoryGroup)->some View {
        HStack(spacing:10) {
            if batch.count>1 {
                Button(L("取消多选","Deselect others")) { history.selection=group.id }
            }
            Spacer(minLength:4)
            Button(L("预览并编辑…","Preview & edit…")) { bridge.prepare(groups:batch) }
            Button(L("复制标注","Copy marks")) { bridge.copy(groups:batch) }
                .buttonStyle(.borderedProminent)
                .help(L("按照设置中的模式复制所选标注  ⌘C","Copy selected marks using your settings  ⌘C"))
        }.controlSize(.large).disabled(bridge.busy)
            .padding(.horizontal,24).frame(height:68)
    }
    @ViewBuilder private var empty:some View {
        VStack(spacing:14) {
            if !visible.isEmpty {
                Image(systemName:"rectangle.stack").font(.largeTitle).foregroundStyle(.secondary)
                Text(L("选择一组标注以查看详情","Select a record to view its marks")).font(.title3)
            } else if !history.query.isEmpty {
                Image(systemName:"magnifyingglass").font(.largeTitle).foregroundStyle(.secondary)
                Text(L("没有匹配的标注","No matching marks")).font(.title2.bold())
                Button(L("清空搜索","Clear search")) { history.query="" }
            } else if history.filter != .all {
                Image(systemName:history.onlyPending ? "clock" : "star").font(.largeTitle).foregroundStyle(.secondary)
                Text(history.onlyPending ? L("没有需要稍后处理的标注","Nothing saved for later") : L("还没有收藏的标注","No favorites yet")).font(.title2.bold())
                Button(L("浏览全部记录","Show all records")) { history.filter = .all }
            } else {
                Image(nsImage:prefs.appIcon.image).resizable().frame(width:86,height:86)
                Text("Point. Ping. Ask.").font(.system(size:30,weight:.bold,design:.rounded))
                Text(L("指到哪里，问到哪里。","Point anywhere. Ask anything.")).font(.title3).foregroundStyle(.secondary)
                Text(prefs.wheelActive ? L("拖动打 Ping，直接打字补充说明。","Drag to ping, then type a note.") : L("单击写批注，按住空格拖动框选。","Click to add a note. Hold Space and drag to select an area."))
                    .foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.top,8)
                Text(L("按 ","Press ")+prefs.finishKeys[Finish.copy.rawValue].name+L(" 复制标注，再到目标应用按 ⌘V 粘贴。"," to copy. Press ⌘V to paste in another app."))
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button(L("练习定格","Practice"),action:practice).buttonStyle(.borderedProminent).controlSize(.large)
                Text(L("练习使用示例画面，无需录屏权限。","Practice uses a sample screen and needs no recording access.")).font(.caption).foregroundStyle(.secondary)
            }
        }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    private func library(_ size:CGSize)->some View {
        let batch=chosen
        let group=current
        return HStack(spacing:0) {
            timeline.frame(width:size.width<1000 ? 224 : 258)
            Divider()
            VStack(spacing:0) {
                if let group {
                    HStack(spacing:10) {
                        Label(group.sources,systemImage:"macwindow").lineLimit(1).help(group.sources)
                        VStack(alignment:.leading,spacing:2) {
                            Text(group.first.date.formatted(.dateTime.year().month().day().hour().minute().locale(Language.locale)))
                            if batch.count==1,let name=group.first.preset?.displayName {
                                Text(L("记录预设 · ","Preset · ")+name).font(.caption).help(name)
                            }
                        }.foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength:4)
                        if batch.count==1 {
                            Button { history.star(group) } label:{
                                Image(systemName:history.starred(group) ? "star.fill" : "star")
                                    .foregroundStyle(history.starred(group) ? Color.orange : .primary)
                                    .frame(width:26,height:28).contentShape(Rectangle())
                            }.buttonStyle(.plain).help(history.starred(group) ? L("取消收藏","Remove from favorites") : L("收藏此组","Add to favorites"))
                        } else {
                            Text(L("已选 \(batch.count) 组","\(batch.count) selected")).font(.headline).fixedSize()
                        }
                        Button { history.removal=batch } label:{
                            Image(systemName:"trash").frame(width:26,height:28).contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(bridge.busy).help(L("移到废纸篓 ⌘⌫","Move to Trash ⌘⌫")).accessibilityLabel(L("移到废纸篓","Move to Trash"))
                        Menu { actions(group) } label:{ Image(systemName:"ellipsis.circle") }
                            .menuIndicator(.hidden).fixedSize().help(L("管理此组","Manage record"))
                    }.frame(height:60).padding(.horizontal,26)
                    ScrollView { detail(group,height:size.height) }.id(group.id)
                } else { empty }
                if !bridge.notice.isEmpty {
                    HStack {
                        if bridge.busy { ProgressView().controlSize(.small) }
                        Text(bridge.notice).lineLimit(3)
                        Spacer()
                        if !bridge.busy { Button { bridge.notice="" } label:{ Image(systemName:"xmark") }.buttonStyle(.plain) }
                    }.padding(12).background(Color.accentColor.opacity(0.09))
                }
                if let group {
                    Divider()
                    footer(batch,group:group)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }.onChange(of:group?.id) { history.resetPin() }
        .onChange(of:visible.map(\.id),initial:true) { _,ids in history.reconcile(ids) }
        .alert(L("将选中的 \(history.removal?.count ?? 0) 组记录移到废纸篓？","Move selection to Trash (\(history.removal?.count ?? 0))?"),
               isPresented:Binding(get:{history.removal != nil},set:{if !$0 { history.removal=nil }}),
               presenting:history.removal) { batch in
            Button(L("移到废纸篓","Move to Trash"),role:.destructive) { history.trash(batch,bridge:bridge) }
            Button(L("取消","Cancel"),role:.cancel) {}
        } message:{ batch in
            let names=batch.prefix(3).map { "「"+String($0.title.prefix(22))+"」" }.joined(separator:L("、",", "))
            Text(names+(batch.count>3 ? L("等"," and more") : "")+L("的整屏原图、窗口图、批注和导出图片将一起移走。之前复制的本机图片路径会失效。"," — Full screenshots, window images, notes and exports will move together. Copied image paths will stop working."))
        }
    }
    var body:some View {
        GeometryReader { geometry in
            let compact=collapsed ?? (geometry.size.width<1000)
            HStack(spacing:0) {
                NavigationRail(prefs:prefs,history:history,bridge:bridge,compact:compact,
                               toggle:{ collapsed = !compact },capture:capture,practice:practice)
                Divider()
                ZStack {
                    // Preserve the list and detail scroll positions while another pane is open.
                    library(geometry.size)
                        .opacity(prefs.pane==nil ? 1 : 0).disabled(prefs.pane != nil)
                        .allowsHitTesting(prefs.pane==nil).accessibilityHidden(prefs.pane != nil)
                    if let page=prefs.pane {
                        SettingsView(prefs:prefs,bridge:bridge,practice:practice,records:records,page:page)
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }.environment(\.locale,Language.locale)
            .frame(minWidth:865,minHeight:590).background(Color(nsColor:.windowBackgroundColor))
            .onChange(of:prefs.pane) { searching=false; prefs.stopRecording() }
            .sheet(item:$bridge.outgoing) { item in CopyReview(bridge:bridge,item:item) }
    }
}

private struct NavigationRail:View {
    @ObservedObject var prefs:Preferences
    @ObservedObject var history:HistoryList
    @ObservedObject var bridge:Bridge
    let compact:Bool
    let toggle:()->Void
    let capture:()->Void
    let practice:()->Void

    private func row(_ title:String,_ icon:String,selected:Bool=false,count:Int?=nil,
                     action:@escaping ()->Void)->some View {
        Button(action:action) {
            HStack(spacing:0) {
                Image(systemName:icon).font(.system(size:15,weight:.medium)).frame(width:42)
                if !compact {
                    Text(title).font(.system(size:14,weight:selected ? .semibold : .regular))
                    Spacer(minLength:2)
                    if let count {
                        Text(String(count)).monospacedDigit().font(.callout).foregroundStyle(.secondary).padding(.trailing,12)
                    }
                }
            }.frame(maxWidth:.infinity,alignment:.leading).frame(height:34)
                .foregroundStyle(selected ? Color.accentColor : Color.primary)
                .background(selected ? Color.accentColor.opacity(0.14) : .clear,in:RoundedRectangle(cornerRadius:9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(title).accessibilityLabel(title)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func section(_ name:String)->some View {
        HStack {
            if compact { Rectangle().fill(.separator).frame(width:24,height:1) }
            else { Text(name).font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary).padding(.leading,12); Spacer() }
        }.frame(height:23,alignment:.bottom).padding(.bottom,5)
    }
    private var presets:some View {
        let current=prefs.library.current
        return VStack(alignment:.leading,spacing:5) {
            if !compact {
                Text(L("当前预设","Current preset")).font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary)
                    .padding(.leading,12)
            }
            Menu {
                ForEach(prefs.library.items) { preset in
                    Button { prefs.library.select(preset.id) } label:{
                        if current.id==preset.id { Label(preset.displayName,systemImage:"checkmark") }
                        else { Text(preset.displayName) }
                    }
                }
                Divider()
                Button(L("管理轮盘预设…","Manage presets…")) { prefs.pane = .presets }
            } label:{
                if compact { Image(systemName:"circle.grid.2x2") }
                else { Text(current.displayName).lineLimit(1) }
            }.menuStyle(.borderlessButton).menuIndicator(compact ? .hidden : .visible)
                .padding(.horizontal,compact ? 0 : 10)
                .frame(maxWidth:.infinity).frame(height:32)
                .background(Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(.secondary.opacity(0.25)))
                .contentShape(Rectangle())
                .help(L("当前预设 · ","Current preset · ")+current.displayName+L("，点击切换"," · Click to switch"))
                .accessibilityLabel(L("切换轮盘预设","Switch preset")).accessibilityValue(current.displayName)
        }.frame(height:63,alignment:.bottom)
    }
    private var primary:some View {
        let label=prefs.granted ? L("新建定格","Freeze") : L("录屏授权","Allow capture")
        let shortcut=prefs.hotkey.current?.name ?? L("未绑定","Unassigned")
        return Button {
            if prefs.granted { capture() } else { prefs.pane = .privacy }
        } label:{
            HStack(spacing:0) {
                Image(systemName:prefs.granted ? "viewfinder" : "lock.open").font(.system(size:16,weight:.semibold)).frame(width:42)
                if !compact {
                    Text(label).font(.system(size:14,weight:.semibold))
                    Spacer(minLength:2)
                    if prefs.granted {
                        Text(shortcut).font(.system(size:11,weight:.medium)).lineLimit(1).minimumScaleFactor(0.7)
                            .padding(.vertical,3).padding(.horizontal,5).background(.white.opacity(0.16),in:RoundedRectangle(cornerRadius:5))
                            .padding(.trailing,9)
                    }
                }
            }.frame(maxWidth:.infinity,alignment:.leading).frame(height:39)
                .foregroundStyle(.white).background(Color.blue.gradient,in:RoundedRectangle(cornerRadius:10))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(prefs.granted ? label+"  "+shortcut : label).accessibilityLabel(label)
    }
    var body:some View {
        VStack(spacing:2) {
            HStack(spacing:0) {
                Button(action:toggle) {
                    Image(systemName:"sidebar.left").font(.system(size:16)).frame(width:42,height:36).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(.secondary)
                    .help(compact ? L("展开导航栏","Show sidebar") : L("收起导航栏","Hide sidebar")).accessibilityLabel(compact ? L("展开导航栏","Show sidebar") : L("收起导航栏","Hide sidebar"))
                if !compact {
                    Spacer()
                    Image(nsImage:prefs.appIcon.image).resizable().frame(width:33,height:33)
                    Text("Huh?").font(.system(size:21,weight:.bold,design:.rounded)).padding(.leading,5)
                    Spacer()
                }
            }.frame(height:61)
            primary
            presets
            section(L("标注库","Library"))
            row(L("全部记录","All records"),"tray.full",selected:prefs.pane==nil && history.filter == .all,count:history.groups.count) {
                history.filter = .all; prefs.pane=nil
            }
            row(L("我的收藏","Favorites"),"star",selected:prefs.pane==nil && history.filter == .favorites,count:history.groups.filter(history.starred).count) {
                history.filter = .favorites; prefs.pane=nil
            }
            row(L("稍后处理","Later"),"clock",selected:prefs.pane==nil && history.filter == .pending,count:history.groups.filter(bridge.queued).count) {
                history.filter = .pending; prefs.pane=nil
            }
            section(L("个性化","Customize"))
            row(L("我的轮盘","My wheels"),"circle.hexagongrid",selected:prefs.pane == .presets) { prefs.pane = .presets }
            row(L("意图库","Intents"),"text.bubble",selected:prefs.pane == .intents) { prefs.pane = .intents }
            row(L("素材库","Assets"),"square.grid.2x2",selected:prefs.pane == .packs) { prefs.pane = .packs }
            row(L("外观与反馈","Appearance"),"slider.horizontal.3",selected:prefs.pane == .sound) { prefs.pane = .sound }
            Spacer(minLength:10)
            row(L("练习定格","Practice"),"graduationcap",action:practice)
            row(L("设置","Settings"),"gearshape",selected:prefs.pane?.isSetting==true) {
                if prefs.pane?.isSetting != true { prefs.pane = .general }
            }.keyboardShortcut(",")
        }.padding(.horizontal,11).padding(.bottom,13).frame(width:compact ? 64 : 194)
            .background(.regularMaterial)
    }
}
