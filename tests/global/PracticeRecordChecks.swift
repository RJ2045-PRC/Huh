import AppKit

struct PracticeRecords {
    let size: CGSize
    let image: CGImage
    let point: CGPoint
    let group: Cluster
    let first: Target
    let second: Target
    let groups: [Cluster]
    let archive: Archive
    let hash: String
    let selected: Target
    let mark: Mark
    let folder: URL
    let saved: [(URL, Mark)]
}

struct DraftRecords {
    let question: Mark
    let anchor: Mark
    let edge: Pick
    let batchDir: URL
    let batch: [Mark]
}

func checkPracticeArchive(size: CGSize, image: CGImage, directory: URL) throws -> PracticeRecords {
    let point = CGPoint(x: 688, y: 435)
    let regions = try Recognition.recognize(image, size: size)
    let group = regions.first { $0.target.rect.contains(point) }!
    let levels = group.levels(at: point)
    print("Practice:", regions.count, "regions,", levels.map { $0.text })
    precondition(levels.contains { $0.text.contains("3.8") })
    precondition(!levels.contains { $0.text.contains("86,400") })
    let first = Target(rect: CGRect(x: 5,y: 5,width: 120,height: 20), text: "Hello world")
    let word = Target(rect: CGRect(x: 5,y: 5,width: 52,height: 20), text: "Hello", kind: "词语")
    let second = Target(rect: CGRect(x: 6,y: 32,width: 100,height: 20), text: "Next line")
    let groups = Cluster.group([Line(target:second, words:[]),Line(target:first, words:[word])])
    precondition(groups.count == 1)
    precondition(groups[0].levels(at: CGPoint(x:25,y:15)).map { $0.kind } == ["文字块","文字行","词语"])
    precondition(groups[0].levels(at: CGPoint(x:25,y:36)).last?.text == "Next line")
    let archive = Archive(directory: directory)
    let hash = Archive.fingerprint(image)
    precondition(!hash.isEmpty && archive.recent().isEmpty)
    let selected = levels.first { $0.text.contains("3.8") && !$0.text.contains("\n") }!
    let mark = Mark(date:Date(),screen:size,point:point,selected:selected,context:group.target.text,
                    signal:"⚑",note:"核对退款率",fingerprint:hash)
    let folder = try archive.save([mark],image:image)
    let saved = archive.recent()
    precondition(saved.count == 1 && saved[0].0 == folder && saved[0].1.selected.rect == mark.selected.rect && saved[0].1.point == point)
    precondition(saved[0].1.fingerprint == hash && saved[0].1.note == mark.note)
    let png = NSBitmapImageRep(data:try Data(contentsOf:folder.appendingPathComponent("screen.png")))!
    precondition(png.pixelsWide == image.width && png.pixelsHigh == image.height)
    print("Archive: original PNG, selection, point and note OK")
    return PracticeRecords(size: size, image: image, point: point, group: group, first: first, second: second, groups: groups,
                           archive: archive, hash: hash, selected: selected, mark: mark, folder: folder, saved: saved)
}

extension PracticeRecords {
    func checkDraftAndAnchors() throws -> DraftRecords {
        var draft = Draft()
        let question = Mark(date:Date(),screen:size,point:point,selected:selected,context:group.target.text,
                            signal:"?",note:"",fingerprint:hash,windowID:"practice")
        draft.add(question)
        draft.add(question)
        draft.add(question)
        precondition(draft.marks.count == 1 && draft.marks[0].count == 3)
        draft.undo()
        draft.edit(0,note:"临时文字")
        draft.undo()
        precondition(draft.marks[0].count == 2 && draft.marks[0].note.isEmpty)
        draft.edit(0,note:"为什么变高？")
        draft.add(mark)
        precondition(draft.marks.count == 2 && draft.lastSignal == "⚑")
        draft.add(question)
        precondition(draft.lastSignal == "?")
        draft.undo()
        precondition(draft.lastSignal == "⚑")
        let batchDir = try archive.save(draft.marks,image:image)
        let allRecords = archive.recent()
        precondition(allRecords.count == 2)
        let firstSaved = allRecords.first { $0.0.lastPathComponent == batchDir.lastPathComponent }!.1
        let batch = archive.read(batchDir,first:firstSaved)
        precondition(batch.count == 2 && batch[0].count == 2 && batch[0].note == "为什么变高？")
        precondition(batch[1].signal == "⚑" && archive.read(folder,first:saved[0].1).count == 1)
        let files = try FileManager.default.contentsOfDirectory(atPath:batchDir.path)
        precondition(files.filter { $0.hasSuffix(".png") }.count == 1)
        print("Draft: repeat, undo, group note, multiple signals, shared image and old single record OK")

        let anchor = Mark(date:Date(),screen:size,point:CGPoint(x:25,y:15),selected:first,context:groups[0].target.text,
                          signal:"?",note:"测试",fingerprint:"before",windowID:"win")
        var moved = groups[0]
        moved.target = Target(rect:groups[0].target.rect.offsetBy(dx:0,dy:60),text:groups[0].target.text,kind:"文字块")
        moved.lines[0] = Line(target:Target(rect:first.rect.offsetBy(dx:0,dy:60),text:first.text),words:[])
        precondition(anchor.located(hash:"after",size:size,window:"win",clusters:[moved])?.point.y == 75)
        precondition(anchor.located(hash:"after",size:size,window:"other",clusters:[moved]) == nil)
        precondition(anchor.located(hash:"after",size:size,window:"win",clusters:[moved,moved]) == nil)
        precondition(anchor.located(hash:"before",size:size,window:nil,clusters:[])?.point == anchor.point)
        precondition(WindowAnchor.at(point,in:[WindowAnchor(id:"top",rect:selected.rect),WindowAnchor(id:"back",rect:selected.rect)]) == "top")
        print("Anchors: exact frame, moved text, ambiguous text, switched and overlapping windows OK")

        let edge=Pick(target:selected,context:"",point:CGPoint(x:5,y:5),signal:"标注")
        precondition(SignalStyle.native.direction(from:edge.point,to:SignalStyle.native.center(for:edge.point,in:size),in:size) == nil)
        precondition(SignalStyle.native.direction(from:edge.point,to:edge.point,in:size) == nil)
        let normal=Pick(target:selected,context:"",point:point,signal:"标注")
        for (i,delta) in [CGPoint(x:0,y:-55),CGPoint(x:55,y:0),CGPoint(x:0,y:55),CGPoint(x:-55,y:0)].enumerated() {
            precondition(SignalStyle.native.direction(from:normal.point,to:CGPoint(x:point.x+delta.x,y:point.y+delta.y),in:size) == i)
        }
        draft.add(question)
        draft.add(Mark(date:Date(),screen:size,point:point,selected:second,context:"",signal:"标注",note:"文字",fingerprint:hash))
        precondition(draft.lastSignal == "?")
        print("Wheel: four signals, center cancellation near edges and repeat after a note OK")
        return DraftRecords(question: question, anchor: anchor, edge: edge, batchDir: batchDir, batch: batch)
    }
}
