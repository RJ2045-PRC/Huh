import SwiftUI

struct RecordTask:Identifiable,Codable {
    // A view identity only. On disk unassigned marks still use nil.
    static var workspace:RecordTask { RecordTask(id:UUID(uuidString:"00000000-0000-0000-0000-000000000000")!,name:L("默认工作区","Default workspace")) }
    static func assignment(_ id:UUID)->UUID? { id==workspace.id ? nil : id }
    let id:UUID
    var name:String
    var records:Set<String>=[]
}

struct TaskForm:Identifiable {
    let id=UUID()
    var task:RecordTask?
    var records=[URL]()
    var keys=Set<String>()
}

struct TaskEditor:View {
    @ObservedObject var history:HistoryList
    let form:TaskForm
    @Environment(\.dismiss) private var dismiss
    @ViewState private var name=""
    @FocusState private var focused:Bool
    var body:some View {
        let title=form.task==nil ? L("新建任务","New task") : L("重命名任务","Rename task")
        let clean=name.trimmingCharacters(in:.whitespacesAndNewlines)
        let duplicate=history.destinations.contains { $0.id != form.task?.id && $0.name.localizedCaseInsensitiveCompare(clean) == .orderedSame }
        VStack(alignment:.leading,spacing:12) {
            Text(title).font(.headline)
            TextField(L("任务名称","Task name"),text:$name).focused($focused)
            if duplicate { Text(L("已有同名任务","This name is already in use")).foregroundStyle(.red) }
            else if form.task==nil {
                Text(L("新任务可在定格时切换。浏览任务不会改变新标注的去向。","Switch destinations in Freeze. Browsing a task won’t redirect new captures."))
                    .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            HStack {
                Spacer()
                Button(L("取消","Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("完成","Done")) {
                    history.saveTask(form,name:clean)
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(clean.isEmpty || duplicate)
            }
        }.frame(width:340).padding(22).onAppear { name=form.task?.name ?? ""; focused=true }
    }
}

// Internal moves never need a system pasteboard. Keep the drag and its valid
// targets in the same window, including when the two lists scroll independently.
struct MarkTransfer {
    let session:UUID
    let keys:Set<String>
}
private final class TaskDrag:ObservableObject {
    @Published var location:CGPoint?
    @Published var count=0
    var rows=[UUID:CGRect]()
    var viewport=CGRect.zero
    var move:((MarkTransfer,UUID)->Void)?
    func target(_ point:CGPoint)->UUID? {
        guard viewport.contains(point) else { return nil }
        return rows.first { $0.value.contains(point) }?.key
    }
}
private struct TaskDragArea:ViewModifier {
    @StateObject private var drag=TaskDrag()
    let move:(MarkTransfer,UUID)->Void
    func body(content:Content)->some View {
        content.environmentObject(drag)
            .overlay(alignment:.topLeading) {
                if let p=drag.location {
                    Label(L("\(drag.count) 条","\(drag.count) marks"),systemImage:"folder")
                        .font(.callout).padding(7).background(.regularMaterial,in:Capsule())
                        .offset(x:max(0,p.x-42),y:max(0,p.y-40)).allowsHitTesting(false)
                }
            }.coordinateSpace(name:"taskFiling")
            .onAppear { drag.move=move }
            .onDisappear { drag.move=nil; drag.location=nil }
    }
}
private struct TaskDragSource:ViewModifier {
    @EnvironmentObject var drag:TaskDrag
    @GestureState private var moving=false
    let value:MarkTransfer
    func body(content:Content)->some View {
        content.simultaneousGesture(DragGesture(minimumDistance:5,coordinateSpace:.named("taskFiling"))
            .updating($moving) { _,active,_ in active=true }
            .onChanged { state in
                guard !value.keys.isEmpty else { return }
                drag.count=value.keys.count
                drag.location=state.location
            }
            .onEnded { state in
                drag.location=nil
                if let id=drag.target(state.location) { drag.move?(value,id) }
            })
            .onChange(of:moving) { if !moving { drag.location=nil } }
    }
}
private struct TaskViewport:ViewModifier {
    @EnvironmentObject var drag:TaskDrag
    func body(content:Content)->some View {
        content.onGeometryChange(for:CGRect.self) { $0.frame(in:.named("taskFiling")) } action:{ drag.viewport=$0 }
    }
}
extension View {
    func taskDragArea(_ move:@escaping (MarkTransfer,UUID)->Void)->some View { modifier(TaskDragArea(move:move)) }
    func taskDragSource(_ value:MarkTransfer)->some View { modifier(TaskDragSource(value:value)) }
    func taskViewport()->some View { modifier(TaskViewport()) }
}

extension HistoryList {
    @discardableResult func accept(_ drops:[MarkTransfer],into task:UUID)->Bool {
        guard destinations.contains(where:{$0.id==task}),!drops.isEmpty,
              drops.allSatisfy({ $0.session==dragSession }) else { return false }
        let keys=Set(drops.flatMap(\.keys))
        guard !keys.isEmpty,keys.isSubset(of:Set(groups.flatMap { $0.marks.indices.map($0.key) })) else { return false }
        assignMarks(keys,to:RecordTask.assignment(task))
        return true
    }
}

struct TaskDropRow:View {
    let task:RecordTask
    let active:Bool
    let destination:Bool
    let open:()->Void
    var activate:(()->Void)?=nil
    @EnvironmentObject private var drag:TaskDrag
    var body:some View {
        let targeted=drag.location.flatMap(drag.target)==task.id
        HStack(spacing:0) {
            Button(action:open) {
                HStack(spacing:8) {
                    Image(systemName:targeted ? "folder.badge.plus" : "folder").frame(width:19)
                    Text(task.name).lineLimit(1)
                    Spacer(minLength:0)
                }.padding(.horizontal,9).frame(height:28).contentShape(Rectangle())
            }.buttonStyle(.plain).help(task.name)
            if let activate {
                Button(action:activate) {
                    Image(systemName:destination ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(destination ? Color.accentColor : Color.secondary)
                        .frame(width:28,height:28).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .help(destination ? L("当前工作任务","Current destination") : L("新标注保存到这里","Save new marks here"))
                    .accessibilityLabel(L("新标注保存到","Save new marks to")+" "+task.name)
                    .accessibilityAddTraits(destination ? .isSelected : [])
            }
        }
            .foregroundStyle(active ? Color.accentColor : Color.primary)
            .background(Color.accentColor.opacity(targeted ? 0.27 : active ? 0.13 : 0),in:RoundedRectangle(cornerRadius:7))
            .onGeometryChange(for:CGRect.self) { $0.frame(in:.named("taskFiling")) } action:{ drag.rows[task.id]=$0 }
            .onDisappear { drag.rows[task.id]=nil }
    }
}

struct TaskSection:View {
    @ObservedObject var history:HistoryList
    @ObservedObject var prefs:Preferences
    let compact:Bool
    private func create() { prefs.pane=nil; history.taskForm=TaskForm() }
    private func browse(_ task:RecordTask) { prefs.pane=nil; history.openTask(task.id) }
    @ViewBuilder private func options(_ task:RecordTask)->some View {
        if task.id==RecordTask.workspace.id {
            Button(L("新标注保存到这里","Save new marks here")) { history.destination=nil }
        } else {
            if history.destination==task.id {
                Button(L("改为默认工作区","Switch to Default workspace")) { history.destination=nil }
            } else {
                Button(L("新标注保存到这里","Save new marks here")) { history.destination=task.id }
            }
            Button(L("重命名…","Rename…")) { prefs.pane=nil; history.taskForm=TaskForm(task:task) }
            Button(L("删除任务…","Delete task…"),role:.destructive) { prefs.pane=nil; history.deletingTask=task }
        }
    }
    var body:some View {
        VStack(spacing:2) {
            HStack {
                if !compact {
                    Text(L("任务","Tasks")).font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Button(action:create) { Image(systemName:"plus").frame(width:22,height:26) }
                        .buttonStyle(.plain).help(L("新建任务","New task"))
                }
                Menu {
                    Button(L("新建任务…","New task…"),action:create)
                    if compact {
                        ForEach(history.destinations) { task in Button(task.name) { browse(task) } }
                    }
                    Section(L("新标注保存到","Save new marks to")) { DestinationOptions(history:history) }
                    if let active=history.activeTask { Section(active.name) { options(active) } }
                } label:{ Image(systemName:compact ? "folder" : "ellipsis").frame(width:compact ? 36 : 22,height:26) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help(L("任务","Tasks")).accessibilityLabel(L("任务","Tasks"))
            }.padding(.leading,compact ? 0 : 12).padding(.trailing,compact ? 0 : 6)
            if !compact {
                ScrollView {
                    VStack(spacing:2) {
                        ForEach(history.destinations) { task in
                            TaskDropRow(task:task,active:history.activeTask?.id==task.id && prefs.pane==nil,
                                        destination:history.destination==RecordTask.assignment(task.id),open:{ browse(task) },
                                        activate:{ history.destination=RecordTask.assignment(task.id) })
                                .contextMenu { options(task) }
                        }
                    }
                }.taskViewport()
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top).padding(.top,5)
    }
}

struct DestinationOptions:View {
    @ObservedObject var history:HistoryList
    var body:some View {
        Button { history.destination=nil } label:{
            if history.destination==nil { Label(RecordTask.workspace.name,systemImage:"checkmark") }
            else { Text(RecordTask.workspace.name) }
        }
        ForEach(history.tasks) { task in
            Button { history.destination=task.id } label:{
                if task.id==history.destination { Label(task.name,systemImage:"checkmark") }
                else { Text(task.name) }
            }
        }
    }
}

struct CaptureTaskPicker:View {
    @ObservedObject var history:HistoryList
    var body:some View {
        let name=history.tasks.first { $0.id==history.destination }?.name ?? RecordTask.workspace.name
        Menu {
            Button(L("新建任务","New task")) {
                let base=Date().formatted(.dateTime.month().day().hour().minute().locale(Language.locale))
                var title=base, suffix=2
                while history.tasks.contains(where:{$0.name==title}) { title=base+" (\(suffix))"; suffix+=1 }
                history.saveTask(TaskForm(),name:title)
            }
            Divider()
            DestinationOptions(history:history)
        } label:{
            Label(name,systemImage:"folder").lineLimit(1)
        }.menuStyle(.borderlessButton).frame(width:148).help(name)
    }
}
