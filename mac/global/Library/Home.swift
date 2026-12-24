import SwiftUI

struct HistoryGroup: Identifiable {
    let id: URL
    let marks: [Mark]
    // Supplied only for the immediate copy. The history list never retains a full screen.
    var frozenImage:CGImage?
    let capture:Mark
    let revision:UUID?
    // Present only for an outgoing subset. Never persist a slice as a whole record.
    var numbers:[Int]?
    let exportID=UUID()
    func slice(_ indices:[Int])->HistoryGroup {
        var part=HistoryGroup(id:id,marks:indices.map { marks[$0] },frozenImage:frozenImage,capture:capture,revision:revision)
        if indices != Array(marks.indices) { part.numbers=indices.map { $0+1 } }
        return part
    }
    func key(_ index:Int)->String {
        let m=marks[index]
        let token=m.markID?.uuidString ?? "\(m.date.timeIntervalSinceReferenceDate.bitPattern)-\(m.point.x)-\(m.point.y)-\(m.signal)"
        return id.lastPathComponent+"/"+token
    }
    init(id:URL,marks:[Mark],frozenImage:CGImage?=nil,capture:Mark?=nil,revision:UUID?=nil) {
        self.id=id
        self.marks=marks
        self.frozenImage=frozenImage
        self.capture=capture ?? marks[0]
        self.revision=revision
    }
    var first: Mark { marks.first ?? capture }
    var sources:String {
        if marks.isEmpty { return L("无标注","No marks") }
        var seen=Set<String>()
        return marks.map { $0.displayApp ?? L("未知应用","Unknown app") }.filter { seen.insert($0).inserted }.joined(separator:L("、",", "))
    }
    var title: String {
        guard let mark=marks.first else { return L("未标注的截图","Unmarked screenshot") }
        let text=mark.note.isEmpty ? mark.selected.displayText : mark.note
        return text.isEmpty ? mark.summary : text.replacingOccurrences(of:"\n",with:" ")
    }
    func matches(_ query:String) -> Bool {
        query.isEmpty || marks.indices.contains { matches(query,at:$0) }
    }
    func matches(_ query:String,at i:Int)->Bool {
        if query.isEmpty { return true }
        let mark=marks[i]
        return [mark.note,mark.selected.text,mark.sourceApp ?? "",mark.preset?.name ?? "",mark.signal,mark.summary,mark.intent?.name ?? "",mark.intent?.instruction ?? "",
             mark.preset?.displayName ?? "",mark.intent?.displayName ?? "",mark.intent?.displayInstruction ?? "",mark.selected.displayText]
                .contains { $0.localizedCaseInsensitiveContains(query) }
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
            if cursor != newValue { resetPin() }
            cursor=newValue; anchor=newValue
            selected=newValue.map { [$0] } ?? []
        }
    }
    let dragSession=UUID()
    @Published var checked=Set<String>()
    var lastChecked:String?
    @Published var destination:UUID? {
        didSet { store.set(destination?.uuidString,forKey:"captureTask") }
    }
    @Published private var overrides:[String:String] {
        didSet { store.set(overrides,forKey:"markTasks") }
    }
    var destinations:[RecordTask] { [.workspace]+tasks }
    var destinationName:String { tasks.first { $0.id==destination }?.name ?? RecordTask.workspace.name }
    // Snapshot the filing rules before handing archive I/O to a background thread.
    func captureFolders()->(String)->Bool {
        let assigned=Set(tasks.flatMap(\.records))
        let own=tasks.first { $0.id==destination }?.records
        let key=destination?.uuidString ?? "-"
        let extra=Set(overrides.compactMap { $0.value==key ? String($0.key.prefix(while:{$0 != "/"})) : nil })
        return { extra.contains($0) || (own?.contains($0) ?? !assigned.contains($0)) }
    }
    func captureScope()->(HistoryGroup,Int)->Bool {
        let byMark=overrides,folders=tasks.first { $0.id==destination }?.records
        let assigned=destination==nil ? Set(tasks.flatMap(\.records)) : []
        let key=destination?.uuidString ?? "-"
        return { group,i in
            if let value=byMark[group.key(i)] { return value==key }
            let folder=group.id.lastPathComponent
            return folders?.contains(folder) ?? !assigned.contains(folder)
        }
    }
    func owner(_ group:HistoryGroup,_ i:Int)->UUID? {
        if let value=overrides[group.key(i)] { return UUID(uuidString:value) }
        return tasks.first { $0.records.contains(group.id.lastPathComponent) }?.id
    }
    func assignMarks(_ keys:Set<String>,to task:UUID?) {
        guard task==nil || tasks.contains(where:{$0.id==task}) else { return }
        var next=overrides
        for key in keys { next[key]=task?.uuidString ?? "-" }
        overrides=next
    }
    func indices(_ group:HistoryGroup)->[Int] {
        group.marks.indices.filter { i in
            if case .task(let id)=filter, owner(group,i) != RecordTask.assignment(id) { return false }
            return group.matches(query,at:i)
        }
    }
    func batch(_ rows:[HistoryGroup])->[HistoryGroup] {
        if !checked.isEmpty {
            return groups.compactMap { group in
                let ids=group.marks.indices.filter { checked.contains(group.key($0)) }
                return ids.isEmpty ? nil : group.slice(ids)
            }
        }
        let frames=chosen(in:rows)
        return frames.map { group in
            let ids=indices(group)
            if frames.count==1, let activeMark,activeMark.group==group.id,ids.contains(activeMark.index) {
                return group.slice([activeMark.index])
            }
            return group.slice(ids)
        }
    }
    func toggle(_ keys:[String]) {
        if checked.isSuperset(of:keys) { checked.subtract(keys) } else { checked.formUnion(keys) }
        lastChecked=keys.last
    }
    func focus(_ group:HistoryGroup,_ i:Int,rows:[HistoryGroup],modifiers:NSEvent.ModifierFlags=[]) {
        let key=group.key(i)
        if modifiers.contains(.shift),let lastChecked {
            let ordered=rows.flatMap { row in indices(row).map { row.key($0) } }
            if let a=ordered.firstIndex(of:lastChecked),let b=ordered.firstIndex(of:key) {
                checked.formUnion(ordered[min(a,b)...max(a,b)])
            } else { toggle([key]) }
        } else if modifiers.contains(.command) {
            if checked.isEmpty,let activeMark,let prev=rows.first(where:{$0.id==activeMark.group}),
               indices(prev).contains(activeMark.index),prev.key(activeMark.index) != key {
                checked.insert(prev.key(activeMark.index))
            }
            toggle([key])
        }
        selection=group.id
        selectPin(i,in:group)
        lastChecked=key
    }
    func clearChecked() { checked.removeAll(); lastChecked=nil; selection=cursor }
    @Published private var activeMark:(group:URL,index:Int)?
    func pin(in group:HistoryGroup)->Int {
        guard let activeMark,activeMark.group==group.id,group.marks.indices.contains(activeMark.index),indices(group).contains(activeMark.index) else { return indices(group).first ?? -1 }
        return activeMark.index
    }
    func selectPin(_ index:Int,in group:HistoryGroup) {
        guard group.marks.indices.contains(index) else { return }
        if activeMark?.group != group.id || activeMark?.index != index { activeMark=(group.id,index) }
    }
    func resetPin() {
        if activeMark != nil { activeMark=nil }
    }
    @Published var removal:[HistoryGroup]?
    @Published var reveal:URL?
    @Published var searchRequest=0
    enum Filter:Hashable { case all,favorites,pending,task(UUID) }
    var filterTitle:String {
        switch filter {
        case .all: return L("全部记录","All records")
        case .favorites: return L("我的收藏","Favorites")
        case .pending: return L("稍后处理","Later")
        case .task: return activeTask?.name ?? L("任务","Tasks")
        }
    }
    @Published var taskForm:TaskForm?
    @Published var deletingTask:RecordTask?
    @Published private(set) var tasks:[RecordTask] {
        didSet { store.set(try? JSONEncoder().encode(tasks),forKey:"recordTasks") }
    }
    var activeTask:RecordTask? {
        guard case .task(let id)=filter else { return nil }
        return destinations.first { $0.id==id }
    }
    func captureDestination(practice:Bool,pane:Pane?)->UUID? {
        practice ? nil : destination
    }
    func didSave(_ folder:URL,task:UUID?) {
        if let task { assign([folder],to:task) }
        selection=folder
    }
    func openTask(_ id:UUID?) {
        query=""
        filter=id.map(Filter.task) ?? .all
    }
    func saveTask(_ form:TaskForm,name:String) {
        let name=name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty,!destinations.contains(where:{
            $0.id != form.task?.id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
        }) else { return }
        if let task=form.task {
            if let i=tasks.firstIndex(where:{ $0.id==task.id }) { tasks[i].name=name }
        } else {
            let task=RecordTask(id:UUID(),name:name)
            tasks.insert(task,at:0)
            if form.keys.isEmpty && form.records.isEmpty { destination=task.id } else { assignMarks(form.keys,to:task.id) }
            assign(form.records,to:task.id)
            openTask(task.id)
        }
    }
    func deleteTask(_ task:RecordTask) {
        if destination==task.id { destination=nil }
        overrides=overrides.mapValues { $0==task.id.uuidString ? "-" : $0 }
        if activeTask?.id==task.id { openTask(nil) }
        tasks.removeAll { $0.id==task.id }
    }
    func assign(_ ids:[URL],to taskID:UUID?) {
        guard !ids.isEmpty,taskID==nil || tasks.contains(where:{ $0.id==taskID }) else { return }
        let keys=Set(ids.map(\.lastPathComponent))
        if taskID != nil { overrides=overrides.filter { !keys.contains(String($0.key.prefix(while:{ $0 != "/" }))) } }
        var next=tasks
        for i in next.indices {
            if next[i].id==taskID { next[i].records.formUnion(keys) }
            else { next[i].records.subtract(keys) }
        }
        tasks=next
    }
    @Published var filter:Filter = .all
    var onlyPending:Bool { filter == .pending }
    private let store:UserDefaults
    @Published private var favorites:Set<String> { didSet { store.set(Array(favorites),forKey:"favorites") } }
    init(store:UserDefaults) {
        self.store=store
        tasks=store.data(forKey:"recordTasks").flatMap { try? JSONDecoder().decode([RecordTask].self,from:$0) } ?? []
        overrides=store.dictionary(forKey:"markTasks") as? [String:String] ?? [:]
        destination=store.string(forKey:"captureTask").flatMap(UUID.init(uuidString:))
        favorites=Set(store.stringArray(forKey:"favorites") ?? [])
        if !tasks.contains(where:{ $0.id==destination }) { destination=nil }
    }
    func starred(_ group:HistoryGroup)->Bool { favorites.contains(group.id.lastPathComponent) }
    func star(_ group:HistoryGroup) { favorites.formSymmetricDifference([group.id.lastPathComponent]) }
    func visible(_ bridge:Bridge)->[HistoryGroup] {
        return groups.filter { group in
            guard group.matches(query) else { return false }
            switch filter {
            case .all: return true
            case .favorites: return starred(group)
            case .pending: return bridge.queued(group)
            case .task: return !indices(group).isEmpty
            }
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
        resetPin()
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
        let task:UUID?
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
                    undo.append(Trashed(group:group,url:url,favorite:starred(group),pending:bridge.queued(group),
                                        task:tasks.first { $0.records.contains(group.id.lastPathComponent) }?.id))
                }
                checked.subtract(group.marks.indices.map(group.key))
                moved.insert(group.id)
            } catch { failure=error.localizedDescription }
        }
        if !moved.isEmpty {
            refreshing=nil
            generation += 1
            if redoStack.last?.map(\.id)==batch.map(\.id) { redoStack.removeLast() }
            else { redoStack.removeAll() }
            if !undo.isEmpty { undoStack.append(undo) }
            let keys=moved.map(\.lastPathComponent)
            assign(Array(moved),to:nil)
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
                if let task=entry.task,let i=tasks.firstIndex(where:{ $0.id==task }) { tasks[i].records.insert(target.lastPathComponent) }
                restored.append(entry.group)
            } catch { failed.append(entry) }
        }
        if !failed.isEmpty { undoStack.append(failed) }
        if !restored.isEmpty {
            refreshing=nil
            generation += 1
            redoStack.append(restored)
            groups=(groups+restored).sorted { $0.capture.date>$1.capture.date }
            let ids=Set(restored.map(\.id))
            let matches=visible(bridge).filter { ids.contains($0.id) }
            if !matches.isEmpty { selectAll(matches); reveal=matches.first?.id }
        }
        bridge.notice=L("已恢复 \(restored.count) 组","Restored · \(restored.count)")+(failed.isEmpty ? "" : L("，\(failed.count) 组无法恢复，请检查废纸篓与原目录。"," · Could not restore \(failed.count). Check the Trash and the original folder."))
    }
    @Published private(set) var unreadable=0
    @Published var query=""
    private var generation=0
    private var refreshing:Archive?
    func commit(_ group:HistoryGroup) { commit(group,addingTo:activeTask?.id) }
    func commit(_ group:HistoryGroup,addingTo task:UUID?) {
        if let index=groups.firstIndex(where:{ $0.id==group.id }) {
            let old=groups[index]
            let before=Set(old.marks.indices.map(old.key))
            let after=Set(group.marks.indices.map(group.key))
            checked.subtract(before.subtracting(after))
            if let task {
                let fresh=after.subtracting(before).filter { overrides[$0]==nil }
                if !fresh.isEmpty { assignMarks(fresh,to:RecordTask.assignment(task)) }
            }
            groups[index]=group
        }
        if let refreshing { refresh(refreshing) }
    }
    func refresh(_ store:Archive) {
        refreshing=store
        generation += 1
        let version=generation
        DispatchQueue.global(qos:.userInitiated).async { [self] in
            let records=store.recent()
            let groups=records.compactMap { try? store.record($0.0,first:$0.1) }
            DispatchQueue.main.async {
                guard self.generation==version else { return }
                self.refreshing=nil
                self.unreadable=records.count-groups.count
                self.groups=groups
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
    private var chosen:[HistoryGroup] { history.batch(visible) }
    private var current:HistoryGroup? { visible.first { $0.id==history.selection } }
    @ViewState private var expanded=Set<URL>()
    @ViewState private var showSelected=false

    private func tick(_ keys:[String])->some View {
        let all=history.checked.isSuperset(of:keys)
        let someChecked = !history.checked.isDisjoint(with:keys)
        return Button { history.toggle(keys) } label:{
            Image(systemName:all ? "checkmark.square.fill" : (someChecked ? "minus.square.fill" : "square"))
                .foregroundStyle(someChecked ? Color.accentColor : Color.secondary.opacity(0.65))
                .frame(width:20,height:22).contentShape(Rectangle())
        }.buttonStyle(.plain).help(all ? L("取消勾选","Uncheck") : L("勾选，可跨任务多选","Check across tasks"))
    }
    private func line(_ group:HistoryGroup,_ index:Int,rows:[HistoryGroup])->some View {
        let mark=group.marks[index]
        let key=group.key(index)
        let active=history.selection==group.id && history.pin(in:group)==index
        let text=mark.note.isEmpty ? mark.selected.displayText : mark.note
        return HStack(spacing:3) {
            tick([key])
            Button {
                searching=false
                history.focus(group,index,rows:rows,modifiers:history.clickModifiers)
            } label:{
                HStack(spacing:4) {
                    Text("\(index+1)").font(.caption.monospacedDigit().bold())
                        .foregroundStyle(active ? Color.accentColor : Color.secondary)
                    Text(text.isEmpty ? mark.summary : text)
                        .font(.system(size:13,weight:active ? .medium : .regular))
                        .foregroundStyle(mark.note.isEmpty ? Color.secondary : Color.primary)
                        .lineLimit(1).frame(maxWidth:.infinity,alignment:.leading)
                }.frame(height:25).contentShape(Rectangle())
            }.buttonStyle(.plain).help(text)
        }.padding(.horizontal,3)
            .background(active ? Color.accentColor.opacity(0.17) : Color.clear,in:RoundedRectangle(cornerRadius:6))
            .taskDragSource(MarkTransfer(session:history.dragSession,keys:[key]))
            .contextMenu { actions(group,indices:[index]) }
    }
    private func entry(_ group:HistoryGroup,rows:[HistoryGroup])->some View {
        let ids=history.indices(group)
        let open=expanded.contains(group.id) || !history.query.isEmpty
        let keys=ids.map(group.key)
        let selected=history.selection==group.id
        return VStack(alignment:.leading,spacing:5) {
            HStack(spacing:5) {
                if !keys.isEmpty { tick(keys) }
                Button {
                    searching=false
                    history.resetPin()
                    history.select(group.id,in:rows,modifiers:history.clickModifiers)
                } label:{
                    HStack(spacing:4) {
                        Text(group.sources).lineLimit(1).font(.callout.weight(.semibold))
                        Spacer(minLength:0)
                        if history.starred(group) { Image(systemName:"star.fill").foregroundStyle(.orange) }
                        if bridge.queued(group) { Circle().fill(Color.accentColor).frame(width:6,height:6) }
                        Text(group.capture.date,style:.time).monospacedDigit().foregroundStyle(.secondary)
                    }.font(.caption).frame(height:22).contentShape(Rectangle())
                }.buttonStyle(.plain).help(group.sources)
                Menu { actions(group,indices:ids) } label:{ Image(systemName:"ellipsis") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help(L("管理画面","Manage frame"))
            }
            HStack(alignment:.top,spacing:6) {
                Button {
                    searching=false
                    history.resetPin()
                    history.select(group.id,in:rows,modifiers:history.clickModifiers)
                } label:{ Miniature(group:group) }.buttonStyle(.plain).help(L("选择此画面","Select frame"))
                    .taskDragSource(MarkTransfer(session:history.dragSession,keys:Set(keys)))
                VStack(alignment:.leading,spacing:1) {
                    if ids.isEmpty { Text(group.title).font(.caption).foregroundStyle(.secondary) }
                    ForEach(Array(ids.prefix(open ? ids.count : 3)),id:\.self) { i in line(group,i,rows:rows) }
                    if ids.count>3 && history.query.isEmpty {
                        Button(open ? L("收起","Collapse") : L("展开其余 \(ids.count-3) 条","Show \(ids.count-3) more")) {
                            expanded.formSymmetricDifference([group.id])
                        }.buttonStyle(.link).font(.caption)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
        }.padding(8).frame(maxWidth:.infinity,alignment:.leading)
            .background(selected ? Color.accentColor.opacity(0.07) : Color.clear,in:RoundedRectangle(cornerRadius:10))
            .contextMenu { actions(group,indices:ids) }
    }
    private func actions(_ group:HistoryGroup,indices:[Int])->some View {
        let keys=Set(indices.map(group.key))
        let useChecks = !keys.isEmpty && history.checked.isSuperset(of:keys)
        let batch=useChecks ? chosen : [group.slice(indices)]
        let moveKeys=useChecks ? history.checked : keys
        let canCopy = !moveKeys.isEmpty && !bridge.busy
        return Group {
            Button(L("复制 \(moveKeys.count) 条","Copy \(moveKeys.count)")) { bridge.copy(groups:batch) }.disabled(!canCopy)
            Button(L("预览并编辑…","Preview & edit…")) { bridge.prepare(groups:batch) }.disabled(!canCopy)
            moveMenu(moveKeys)
            Divider()
            Button(history.starred(group) ? L("取消整组收藏","Unfavorite frame") : L("收藏整组","Favorite frame")) { history.star(group) }
            Button(bridge.queued(group) ? L("整组移出稍后处理","Remove frame from Later") : L("整组加入稍后处理","Add frame to Later")) { bridge.toggle(group) }
            Button(L("在 Finder 显示","Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([group.id]) }
            if indices.count==group.marks.count && history.checked.isEmpty {
                Divider()
                Button(L("整组移到废纸篓…","Move entire frame to Trash…"),role:.destructive) { history.removal=[group] }.disabled(bridge.busy)
            }
        }
    }
    private func moveMenu(_ keys:Set<String>)->some View {
        Menu(L("移到任务","Move to task")) {
            Button(L("新建任务…","New task…")) { history.taskForm=TaskForm(keys:keys) }
            Divider()
            ForEach(history.tasks) { task in
                Button(task.name) { history.assignMarks(keys,to:task.id) }
            }
            Button(L("移出任务","Remove from task")) { history.assignMarks(keys,to:nil) }
        }.disabled(keys.isEmpty)
    }
    private func heading(_ date:Date)->String {
        if Calendar.current.isDateInToday(date) { return L("今天","Today") }
        if Calendar.current.isDateInYesterday(date) { return L("昨天","Yesterday") }
        return date.formatted(.dateTime.year().month().day().locale(Language.locale))
    }
    private var timeline:some View {
        let matches=visible
        let days=Dictionary(grouping:matches) { Calendar.current.startOfDay(for:$0.capture.date) }
        return VStack(spacing:0) {
            HStack {
                Text(history.filterTitle).font(.system(size:18,weight:.semibold)).lineLimit(1).help(history.filterTitle)
                Spacer()
                Text(!history.checked.isEmpty ? L("已选 \(history.checked.count) 条","\(history.checked.count) checked") : L("\(matches.count) 组","\(matches.count)")).foregroundStyle(.secondary).monospacedDigit()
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
            if history.unreadable>0 {
                Text(L("有 \(history.unreadable) 组批注无法读取，请检查归档。","Cannot read \(history.unreadable) records. Check the archive."))
                    .font(.caption).foregroundStyle(.orange).padding(.horizontal,12)
            }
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
    private func detail(_ group:HistoryGroup)->some View {
        RecordThumbnail(group:group,visible:prefs.pane==nil,allowed:Set(history.indices(group)),selected:history.pin(in:group))
            .id(group.id).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    private func footer(_ batch:[HistoryGroup])->some View {
        let count=batch.reduce(0) { $0+$1.marks.count }
        return HStack(spacing:9) {
            if !history.checked.isEmpty {
                Button(L("已选 \(count) 条","\(count) checked")) { showSelected.toggle() }
                    .popover(isPresented:$showSelected) {
                        ScrollView {
                            VStack(alignment:.leading,spacing:6) {
                                ForEach(batch) { part in
                                    Text(part.sources).font(.headline)
                                    ForEach(part.marks.indices,id:\.self) { i in
                                        let mark=part.marks[i]
                                        HStack {
                                            Text("#\(part.numbers?[i] ?? i+1)  "+(mark.note.isEmpty ? mark.selected.displayText : mark.note)).lineLimit(3)
                                            Spacer()
                                            Button { history.toggle([part.key(i)]) } label:{ Image(systemName:"xmark") }
                                                .help(L("取消勾选","Uncheck"))
                                        }
                                    }
                                }
                            }.padding(14)
                        }.frame(width:310,height:240)
                    }
                Button { history.clearChecked() } label:{ Image(systemName:"xmark.circle") }.buttonStyle(.plain).help(L("清空勾选","Clear checks"))
                moveMenu(history.checked).fixedSize()
            }
            Spacer(minLength:0)
            Button { bridge.prepare(groups:batch) } label:{ Image(systemName:"doc.text.magnifyingglass") }
                .help(L("预览并编辑…","Preview & edit…")).disabled(bridge.busy || count==0)
            Button(L("复制 \(count) 条","Copy \(count)")) { bridge.copy(groups:batch) }
                .buttonStyle(.borderedProminent).disabled(bridge.busy || count==0)
                .help(L("复制所选标注  ⌘C","Copy selected marks  ⌘C"))
        }.padding(.horizontal,14).frame(height:55)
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
            } else if history.activeTask != nil {
                Image(systemName:"folder").font(.largeTitle).foregroundStyle(.secondary)
                Text(L("任务中还没有记录","This task has no records")).font(.title2.bold())
                Text(L("点靶心设置保存位置，也可从全部记录拖入标注。","Use the target to set the destination or drag marks from All records."))
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button(L("浏览全部记录","Show all records")) { history.openTask(nil) }
            } else if history.filter != .all {
                Image(systemName:history.onlyPending ? "clock" : "star").font(.largeTitle).foregroundStyle(.secondary)
                Text(history.onlyPending ? L("没有需要稍后处理的标注","Nothing saved for later") : L("还没有收藏的标注","No favorites yet")).font(.title2.bold())
                Button(L("浏览全部记录","Show all records")) { history.filter = .all }
            } else {
                Image(nsImage:prefs.appIcon.image).resizable().frame(width:86,height:86)
                Text("Point. Ping. Ask.").font(.system(size:30,weight:.bold,design:.rounded))
                Text(L("指到哪里，问到哪里。","Point anywhere. Ask anything.")).font(.title3).foregroundStyle(.secondary)
                Text(prefs.wheelActive ? L("拖动打 Ping，直接打字补充说明。","Drag to ping, then type a note.") : L("单击标注，按住空格拖动框选。","Click to mark. Hold Space and drag to select an area."))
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
            timeline.frame(width:size.width<1000 ? 252 : 295)
            Divider()
            VStack(spacing:0) {
                if let group { detail(group) } else { empty }
                if !bridge.notice.isEmpty {
                    HStack {
                        if bridge.busy { ProgressView().controlSize(.small) }
                        Text(bridge.notice).lineLimit(3)
                        Spacer()
                        if !bridge.busy { Button { bridge.notice="" } label:{ Image(systemName:"xmark") }.buttonStyle(.plain) }
                    }.padding(12).background(Color.accentColor.opacity(0.09))
                }
                if group != nil || !history.checked.isEmpty {
                    Divider()
                    footer(batch)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }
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
        }.taskDragArea { value,id in
            if history.accept([value],into:id),let task=history.destinations.first(where:{$0.id==id}) {
                bridge.notice=L("已移入「\(task.name)」\(value.keys.count) 条","Moved \(value.keys.count) to \(task.name)")
            }
        }.environment(\.locale,Language.locale)
            .frame(minWidth:865,minHeight:590).background(Color(nsColor:.windowBackgroundColor))
            .onChange(of:prefs.pane) { searching=false; prefs.stopRecording() }
            .sheet(item:$history.taskForm) { form in TaskEditor(history:history,form:form) }
            .alert(L("删除任务？","Delete task?"),isPresented:Binding(get:{history.deletingTask != nil},set:{if !$0 { history.deletingTask=nil }}),presenting:history.deletingTask) { task in
                Button(L("删除任务","Delete task"),role:.destructive) { history.deleteTask(task) }
                Button(L("取消","Cancel"),role:.cancel) {}
            } message:{ task in
                Text(L("删除「\(task.name)」后，截图和批注仍保留在全部记录中。","Deleting “\(task.name)” keeps the screenshots and marks in All records."))
            }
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
        }.buttonStyle(.plain).help(prefs.granted ? label+" → "+history.destinationName+"  "+shortcut : label).accessibilityLabel(label)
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
            row(L("全部记录","All records"),"tray.full",selected:prefs.pane==nil && history.filter == .all,count:history.groups.count) {
                history.filter = .all; prefs.pane=nil
            }
            row(L("我的收藏","Favorites"),"star",selected:prefs.pane==nil && history.filter == .favorites,count:history.groups.filter(history.starred).count) {
                history.filter = .favorites; prefs.pane=nil
            }
            row(L("稍后处理","Later"),"clock",selected:prefs.pane==nil && history.filter == .pending,count:history.groups.filter(bridge.queued).count) {
                history.filter = .pending; prefs.pane=nil
            }
            TaskSection(history:history,prefs:prefs,compact:compact)
            section(L("个性化","Customize"))
            row(L("我的轮盘","My wheels"),"circle.hexagongrid",selected:prefs.pane == .presets) { prefs.pane = .presets }
            row(L("意图库","Intents"),"text.bubble",selected:prefs.pane == .intents) { prefs.pane = .intents }
            row(L("素材库","Assets"),"square.grid.2x2",selected:prefs.pane == .packs) { prefs.pane = .packs }
            row(L("外观与反馈","Appearance"),"slider.horizontal.3",selected:prefs.pane == .sound) { prefs.pane = .sound }
            row(L("练习定格","Practice"),"graduationcap",action:practice)
            row(L("设置","Settings"),"gearshape",selected:prefs.pane?.isSetting==true) {
                if prefs.pane?.isSetting != true { prefs.pane = .general }
            }.keyboardShortcut(",")
        }.padding(.horizontal,11).padding(.bottom,13).frame(width:compact ? 64 : 194)
            .background(.regularMaterial)
    }
}

struct Miniature:View {
    let group:HistoryGroup
    @ViewState private var image:CGImage?
    var body:some View {
        RoundedRectangle(cornerRadius:5).fill(Color.secondary.opacity(0.12))
            .frame(width:63,height:43)
            .overlay {
                if let image { Image(decorative:image,scale:1).resizable().scaledToFit() }
            }.clipShape(RoundedRectangle(cornerRadius:5))
            .overlay(RoundedRectangle(cornerRadius:5).strokeBorder(Color.secondary.opacity(0.18)))
            .task(id:group.id) {
                let raster=await RecordPictures.load(RecordPictures.source(group),thumbnail:true)
                guard !Task.isCancelled,let raster else { return }
                let ratio=min(150/CGFloat(raster.width),100/CGFloat(raster.height))
                if let context=CGContext(data:nil,width:max(1,Int(CGFloat(raster.width)*ratio)),height:max(1,Int(CGFloat(raster.height)*ratio)),bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) {
                    context.draw(raster,in:CGRect(x:0,y:0,width:context.width,height:context.height))
                    image=context.makeImage()
                }
            }
    }
}
