import AppKit

// Keep the original capture intact. A single atomic replacement also covers
// deleting the first or last mark, with no partial mark.json / others.json pair.
private struct RecordEdits:Codable {
    let revision:UUID
    let marks:[Mark]
}

extension Archive {
    private func edits(_ folder:URL)throws->RecordEdits? {
        let url=folder.appendingPathComponent("edits.json")
        do { return try JSONDecoder().decode(RecordEdits.self,from:Data(contentsOf:url)) }
        catch CocoaError.fileReadNoSuchFile { return nil }
    }

    func record(_ folder:URL,first:Mark)throws->HistoryGroup {
        if let current=try edits(folder) {
            return HistoryGroup(id:folder,marks:current.marks,capture:first,revision:current.revision)
        }
        let others=folder.appendingPathComponent("others.json")
        var marks=[first]
        do { marks += try JSONDecoder().decode([Mark].self,from:Data(contentsOf:others)) }
        catch CocoaError.fileReadNoSuchFile {}
        // A window supplement belongs to the first original mark in that window.
        // Display numbers can change after a deletion, including across launches.
        var numbers=[String:Int]()
        for i in marks.indices where marks[i].windowFragment != nil {
            guard let id=marks[i].windowID else { continue }
            if numbers[id]==nil { numbers[id]=i+1 }
            marks[i].snapshotNumber=numbers[id]
        }
        return HistoryGroup(id:folder,marks:marks,capture:first)
    }

    func saveEdits(_ marks:[Mark],to group:HistoryGroup)throws->HistoryGroup {
        guard try edits(group.id)?.revision==group.revision,
              FileManager.default.fileExists(atPath:RecordPictures.source(group).path) else {
            throw BridgeError(L("记录已变化，请重新打开。","The record changed. Reopen it."))
        }
        let next=RecordEdits(revision:UUID(),marks:marks)
        try JSONEncoder().encode(next).write(to:group.id.appendingPathComponent("edits.json"),options:.atomic)
        return HistoryGroup(id:group.id,marks:marks,capture:group.capture,revision:next.revision)
    }
}
