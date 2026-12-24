import SwiftUI

// The reader has its own browsing scope. Opening a page cannot redirect captures
// or change which marks have been checked for delivery.
@MainActor final class PictureReader:ObservableObject {
    let history:HistoryList
    weak var viewer:RecordPictureWindow?
    @Published private(set) var task:UUID?
    @Published private(set) var current:URL
    @Published private(set) var oldestFirst=false
    @Published var feedback=""
    init(history:HistoryList,viewer:RecordPictureWindow) {
        self.history=history
        self.viewer=viewer
        current=viewer.recordID
        task=history.activeTask?.id
    }
    func indices(_ group:HistoryGroup)->[Int] {
        group.marks.indices.filter { task==nil || history.owner(group,$0)==task.flatMap(RecordTask.assignment) }
    }
    var pages:[HistoryGroup] {
        let rows=history.groups.filter { task==nil || !indices($0).isEmpty }
        return oldestFirst ? Array(rows.reversed()) : rows
    }
    var position:Int? { pages.firstIndex { $0.id==current } }
    func filterMarks() {
        guard let viewer else { return }
        viewer.editor.filter(task==nil ? nil : Set(indices(viewer.group)))
    }
    func commit(_ group:HistoryGroup) {
        history.commit(group,addingTo:task)
        if task != nil && indices(group).isEmpty {
            // Keep the edited screenshot and its undo available even after deletion.
            task=nil
        }
        filterMarks()
    }
    func go(_ id:URL) {
        guard let viewer,viewer.editor.finishTyping(),let group=pages.first(where:{$0.id==id}) else { return }
        feedback=""
        current=group.id
        viewer.showPage(group)
    }
    func step(_ offset:Int) {
        let list=pages
        guard let i=position,list.indices.contains(i+offset) else { return }
        go(list[i+offset].id)
    }
    func browse(_ id:UUID?) {
        guard let viewer,viewer.editor.finishTyping() else { return }
        if let id,!containsPages(id) {
            feedback=L("此任务还没有批注","No marks in this task")
            return
        }
        task=id
        feedback=""
        guard let page=pages.first(where:{$0.id==current}) ?? pages.first else { return }
        current=page.id
        viewer.showPage(page,reset:true)
    }
    func reverse() { oldestFirst.toggle() }
    func containsPages(_ id:UUID)->Bool {
        history.groups.contains { group in group.marks.indices.contains { history.owner(group,$0)==RecordTask.assignment(id) } }
    }
    func move(_ values:[MarkTransfer],into target:RecordTask)->Bool {
        guard let viewer,viewer.canChange(),viewer.editor.finishTyping() else { return false }
        let index=position ?? 0
        guard history.accept(values,into:target.id) else { return false }
        // If the last mark leaves a filtered page, advance to its nearest neighbour.
        if position==nil {
            if !pages.isEmpty { go(pages[min(index,pages.count-1)].id) }
            else { browse(nil) }
        } else { filterMarks() }
        let n=Set(values.flatMap(\.keys)).count
        feedback=L("已移入「\(target.name)」\(n) 条","Moved \(n) to \(target.name)")
        return true
    }
}

struct ReaderControls:View {
    @ObservedObject var book:PictureReader
    @ObservedObject var history:HistoryList
    var body:some View {
        let count=book.pages.count
        let i=book.position
        let title=history.destinations.first { $0.id==book.task }?.name ?? L("全部记录","All records")
        HStack(spacing:7) {
            Button { book.viewer?.toggleSidebar() } label:{ Image(systemName:"sidebar.left").frame(width:24,height:26) }
                .help(L("缩略图与任务 · 拖动归档","Thumbnails and tasks · Drag to file"))
            Button { book.step(-1) } label:{ Image(systemName:"chevron.left").frame(width:18,height:26) }
                .disabled((i ?? 0)==0).help(L("上一页 ←","Previous page ←"))
            Text("\(i.map { $0+1 } ?? 0) / \(count)").font(.callout.monospacedDigit())
            Button { book.step(1) } label:{ Image(systemName:"chevron.right").frame(width:18,height:26) }
                .disabled(i==nil || (i ?? 0)+1>=count).help(L("下一页 →","Next page →"))
            Menu {
                Button(L("全部记录","All records")) { book.browse(nil) }
                ForEach(history.destinations) { task in
                    Button(task.name) { book.browse(task.id) }
                        .disabled(!book.containsPages(task.id))
                }
                Divider()
                Button(book.oldestFirst ? L("最新在前","Newest first") : L("最早在前","Oldest first")) { book.reverse() }
            } label:{ Label(title,systemImage:book.oldestFirst ? "arrow.up" : "arrow.down").lineLimit(1) }
                .menuStyle(.borderlessButton).frame(width:120).help(title)
        }.buttonStyle(.plain).fixedSize()
        .onChange(of:history.destinations.map(\.id)) { _,ids in
            if let id=book.task,!ids.contains(id) { book.browse(nil) }
        }
    }
}

struct ReaderSidebar:View {
    @ObservedObject var book:PictureReader
    @ObservedObject var history:HistoryList
    private func transfer(_ g:HistoryGroup,_ indices:[Int])->MarkTransfer {
        MarkTransfer(session:history.dragSession,keys:Set(indices.map(g.key)))
    }
    var body:some View {
        VStack(spacing:5) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing:7) {
                        ForEach(book.pages) { group in
                            let ids=book.indices(group)
                            VStack(alignment:.leading,spacing:4) {
                                Button { book.go(group.id) } label:{
                                    HStack {
                                        Miniature(group:group)
                                        VStack(alignment:.leading) {
                                            Text(group.sources).lineLimit(1)
                                            Text(group.capture.date,style:.time).font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer(minLength:0)
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                    .taskDragSource(transfer(group,ids))
                                    .help(L("拖到任务以移动本页可见批注","Drag to move the visible marks on this page"))
                                if group.id==book.current {
                                    ForEach(ids,id:\.self) { i in
                                        let mark=group.marks[i]
                                        HStack {
                                            Text("\(i+1)").monospacedDigit().foregroundStyle(.secondary)
                                            Text(mark.note.isEmpty ? mark.selected.displayText : mark.note).lineLimit(1)
                                            Spacer(minLength:0)
                                            Image(systemName:"line.3.horizontal").foregroundStyle(.secondary)
                                        }.font(.callout).frame(height:22).contentShape(Rectangle())
                                            .taskDragSource(transfer(group,[i])).help(L("拖动此条到任务","Drag this mark to a task"))
                                    }
                                }
                            }.padding(7).background(group.id==book.current ? Color.accentColor.opacity(0.14) : Color.clear,in:RoundedRectangle(cornerRadius:8))
                                .id(group.id)
                        }
                    }.padding(7)
                }.onChange(of:book.current,initial:true) { _,id in proxy.scrollTo(id,anchor:.center) }
            }
            Divider()
            Text(book.feedback.isEmpty ? L("拖动截图或单条批注到任务","Drag a page or mark to a task") : book.feedback)
                .font(.caption).foregroundStyle(.secondary).lineLimit(2).padding(.horizontal,7)
            ScrollView {
                VStack(spacing:2) {
                    Button { book.browse(nil) } label:{ Label(L("全部记录","All records"),systemImage:"tray.full").frame(maxWidth:.infinity,alignment:.leading) }
                        .buttonStyle(.plain).padding(7)
                    ForEach(history.destinations) { task in
                        TaskDropRow(task:task,active:book.task==task.id,destination:false,open:{book.browse(task.id)})
                    }
                }.padding(.horizontal,7)
            }.frame(minHeight:65,idealHeight:140,maxHeight:185).taskViewport()
        }.frame(width:194).background(.regularMaterial)
            .taskDragArea { value,id in
                if let task=history.destinations.first(where:{$0.id==id}) { _=book.move([value],into:task) }
            }
    }
}
