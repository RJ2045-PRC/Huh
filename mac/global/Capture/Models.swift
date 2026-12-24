import AppKit
import Vision
import CryptoKit

struct Target: Codable {
    let rect: CGRect
    let text: String
    var kind = "文字行"
}

struct Line {
    let target: Target
    let words: [Target]
    var fields = [Target]()
}

struct Cluster {
    var target: Target
    var lines: [Line]
    var fields = [Target]()
    var hasPanel = false

    static func group(_ lines: [Line], panels: [CGRect] = []) -> [Cluster] {
        let fieldGroups = FieldSelection.groups(in: lines, panels: panels)
        let claimed = Set(fieldGroups.flatMap { $0.1 })
        let remaining = lines.indices.filter { !claimed.contains($0) }.map { lines[$0] }
        return fieldGroups.map { $0.0 } + paragraphs(remaining)
    }

    fileprivate static func paragraphs(_ lines: [Line]) -> [Cluster] {
        var groups = [Cluster]()
        for line in lines.sorted(by: { $0.target.rect.minY < $1.target.rect.minY }) {
            let r = line.target.rect
            let near = groups.lastIndex { group in
                let b = group.target.rect
                let gap = r.minY - b.maxY
                return group.lines.count < 8 && gap >= -2 && gap < min(24, r.height * 0.88)
                    && abs(b.minX - r.minX) < 22 && max(b.minX,r.minX) < min(b.maxX,r.maxX)
            }
            if let i = near {
                let previous = groups[i].target
                groups[i].target = Target(rect: previous.rect.union(r),
                    text: previous.text + "\n" + line.target.text, kind: "文字块")
                groups[i].lines.append(line)
            } else {
                groups.append(Cluster(target: line.target, lines: [line]))
            }
        }
        return groups
    }

    func levels(at point: CGPoint) -> [Target] {
        if lines.isEmpty { return [target] }
        let line = lines.first { $0.target.rect.insetBy(dx: -2, dy: -2).contains(point) }
        guard let line else { return hasPanel ? [target] : [] }
        let matchingFields = (fields + line.fields).filter { $0.rect.insetBy(dx: -2, dy: -2).contains(point) }
        var choices = [target, line.target] + matchingFields
        if let word = line.words.first(where: { $0.rect.contains(point) }) { choices.append(word) }
        // Scroll through actual changes in bounds. A field outranks an equal-sized line or block.
        choices.sort { $0.rect.width * $0.rect.height > $1.rect.width * $1.rect.height }
        for field in matchingFields {
            choices.removeAll { $0.rect == field.rect && $0.kind != FieldSelection.kind }
        }
        var unique = Set<CGRect>()
        choices = choices.filter { unique.insert($0.rect).inserted }
        return choices
    }

    func defaultIndex(in choices: [Target]) -> Int {
        choices.firstIndex { $0.kind == FieldSelection.kind } ??
            choices.firstIndex { $0.kind == "文字行" } ?? 0
    }

    var anchorTargets: [Target] {
        lines.flatMap { [$0.target] + $0.words + $0.fields } + fields +
            (target.kind == "文字块" ? [target] : [])
    }
}

enum Recognition {
    static func screenRect(_ b: CGRect, size: CGSize) -> CGRect {
        CGRect(x:b.minX * size.width, y:(1-b.maxY) * size.height,
               width:b.width * size.width, height:b.height * size.height).integral
            .intersection(CGRect(origin:.zero, size:size))
    }

    static func recognize(_ image: CGImage, size: CGSize) throws -> [Cluster] {
        let text = VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        text.recognitionLanguages = ["zh-Hans","en-US"]
        text.usesLanguageCorrection = false
        let panels = VNDetectRectanglesRequest()
        panels.maximumObservations = 24
        panels.minimumSize = 0.06
        panels.minimumAspectRatio = 0.15
        panels.minimumConfidence = 0.65
        try VNImageRequestHandler(cgImage:image).perform([text, panels])
        let lines: [Line] = (text.results ?? []).compactMap { observation in
            guard let result = observation.topCandidates(1).first, result.confidence >= 0.25 else { return nil }
            let s = result.string, box = screenRect(observation.boundingBox, size:size)
            guard !s.isEmpty, !box.isEmpty else { return nil }
            var words = [Target]()
            s.enumerateSubstrings(in: s.startIndex..<s.endIndex, options: [.byWords]) { value, range, _, _ in
                guard let value, value != s, let segment = try? result.boundingBox(for: range) else { return }
                let r = screenRect(segment.boundingBox, size:size).intersection(box)
                if !r.isEmpty && r.width < box.width * 0.96 {
                    words.append(Target(rect:r, text:value, kind:"词语"))
                }
            }
            let target = Target(rect:box, text:s)
            let fields = FieldSelection.inline(in: target) { range in
                guard let segment = try? result.boundingBox(for: range) else { return nil }
                return screenRect(segment.boundingBox, size:size).intersection(box)
            }
            return Line(target:target, words:words, fields:fields)
        }
        let rectangles = (panels.results ?? []).compactMap { panel -> CGRect? in
            let r = screenRect(panel.boundingBox, size:size)
            // Vision can mistake individual digits and punctuation for panels.
            let insideText = lines.contains {
                let line=$0.target.rect
                // OCR and rectangle detection may disagree by a few pixels on the
                // same label. Treating the glyph box as a panel splits its value off.
                return line.insetBy(dx:-5,dy:-5).contains(r) ||
                    (r.insetBy(dx:-2,dy:-2).contains(line) && r.width<=line.width+12 && r.height<=line.height+12)
            }
            return !r.isEmpty && !insideText && r.width*r.height < size.width*size.height*0.8 ? r : nil
        }.sorted { $0.width * $0.height < $1.width * $1.height }
        var groups = Cluster.group(lines, panels: rectangles)
        let claimed = Set(groups.map(\.target.rect))
        for rect in rectangles where !claimed.contains(rect) {
            groups.append(Cluster(target:Target(rect:rect, text:"画面区域", kind:"区域"), lines:[]))
        }
        return groups.sorted {
            if $0.lines.isEmpty != $1.lines.isEmpty { return !$0.lines.isEmpty }
            return $0.target.rect.width * $0.target.rect.height < $1.target.rect.width * $1.target.rect.height
        }
    }
}

struct Mark: Codable {
    let date: Date
    let screen: CGSize
    let point: CGPoint
    let selected: Target
    let context: String
    let signal: String
    var note: String
    var fingerprint: String
    struct Stamp: Codable {
        let point: CGPoint
        let date: Date
    }
    var repeats: [Stamp]?
    var windowID: String?
    var sourceApp: String?
    var intent: SignalIntent?
    var preset:HandoffPolicy?
    var iconPNG:Data?
    // Bounds in the original frozen display, only for a verified, fully visible window.
    var windowRect:CGRect?
    var windowFragment:WindowFragment?
    var snapshotNumber:Int?
    var sourceAppVerified:Bool?
    var source:CapturedSource?
    var captureID:UUID?
    var capturedAt:Date?
    var markID:UUID?
    var presetID:UUID?
    var sourceEvidence:CapturedSource? {
        guard verifiedApp != nil, let source, source.hasDetails else { return nil }
        return source
    }
    // Pre-window records tagged the entire frame with the frontmost app.
    var verifiedApp:String? {
        guard sourceAppVerified == true,let name=sourceApp?.trimmingCharacters(in:.whitespacesAndNewlines),
              !name.isEmpty else { return nil }
        return name
    }
    var count: Int { 1 + (repeats?.count ?? 0) }
    var summary: String {
        let label: String
        if let intent, intent.name != SignalIntent.standard(signal).name {
            label = SignalStyle.native.catalog.contains(signal) ? signal+" "+intent.displayName : intent.displayName
        } else { label = signal=="标注" ? L("标注","Note") : signal }
        return label + (count > 1 ? " ×\(count)" : "")
    }

    // Re-anchor text only when one matching context contains exactly one match.
    func located(hash: String, size: CGSize, window: String?, clusters: [Cluster]) -> Mark? {
        if !hash.isEmpty && fingerprint == hash && size == screen { return self }
        guard let window, window == windowID, !context.isEmpty, context.count >= 5,
              ["文字行","文字块","词语",FieldSelection.kind].contains(selected.kind) else { return nil }
        var matches = clusters.filter { !$0.lines.isEmpty && $0.target.text == context }
        if matches.isEmpty && selected.kind != FieldSelection.kind {
            // Older records used only the original paragraph grouping.
            matches = Cluster.paragraphs(clusters.flatMap(\.lines)).filter { $0.target.text == context }
        }
        guard matches.count == 1, let cluster = matches.first else { return nil }
        let hits = cluster.anchorTargets.filter { $0.kind == selected.kind && $0.text == selected.text }
        guard hits.count == 1, let hit = hits.first else { return nil }
        let center = CGPoint(x:hit.rect.midX, y:hit.rect.midY)
        let offset = CGPoint(x: center.x - selected.rect.midX, y: center.y - selected.rect.midY)
        let relocated = CGPoint(x: point.x + offset.x, y: point.y + offset.y)
        let movedStamps = repeats?.map {
            Stamp(point: CGPoint(x: $0.point.x + offset.x, y: $0.point.y + offset.y), date: $0.date)
        }
        return Mark(date:date, screen:size, point:hit.rect.insetBy(dx: -2, dy: -2).contains(relocated) ? relocated : center,
                    selected:hit, context:context, signal:signal, note:note, fingerprint:hash,
                    repeats:movedStamps, windowID:window, sourceApp:sourceApp, intent:intent, preset:preset,
                    iconPNG:iconPNG,sourceAppVerified:sourceAppVerified)
    }
}

struct Draft {
    private(set) var marks = [Mark]()
    private(set) var selection: Int?
    private enum Change {
        case insert
        case repeatPing(Int, Int)
        case edit(Int, String)
        case remove(Int, Mark, Int)
    }
    private var changes = [(change: Change, previousSelection: Int?)]()
    // Operation order also handles clocks moving backwards and equal timestamps.
    private var pingOrder = [Int]()
    init(marks:[Mark]=[]) {
        self.marks=marks
        pingOrder=marks.map { $0.signal=="标注" ? -1 : 0 }
    }
    var canUndo: Bool { !changes.isEmpty }
    var lastSignal: String? {
        guard let i = pingOrder.indices.max(by: { pingOrder[$0] < pingOrder[$1] }),
              pingOrder[i] >= 0 else { return nil }
        return marks[i].signal
    }
    mutating func select(_ index: Int?) {
        selection = index.flatMap { marks.indices.contains($0) ? $0 : nil }
    }
    mutating func add(_ mark: Mark) {
        if mark.signal != "标注", let i = marks.lastIndex(where: {
            $0.windowID == mark.windowID && $0.signal == mark.signal && (($0.selected.rect == mark.selected.rect &&
                $0.selected.kind == mark.selected.kind && $0.selected.text == mark.selected.text) ||
                ($0.selected.kind == "位置" && mark.selected.kind == "位置" &&
                 hypot($0.point.x-mark.point.x, $0.point.y-mark.point.y) <= 18))
        }) {
            changes.append((.repeatPing(i, pingOrder[i]), selection))
            pingOrder[i] = changes.count
            if marks[i].repeats == nil { marks[i].repeats = [] }
            marks[i].repeats?.append(.init(point:mark.point,date:mark.date))
            selection = i
        } else {
            changes.append((.insert, selection))
            pingOrder.append(mark.signal == "标注" ? -1 : changes.count)
            marks.append(mark)
            selection = marks.count-1
        }
    }
    mutating func edit(_ index: Int, note: String) {
        guard marks.indices.contains(index), marks[index].note != note else { return }
        changes.append((.edit(index,marks[index].note), selection))
        marks[index].note = note
        selection = index
    }
    mutating func removeSelected() {
        guard let i = selection else { return }
        changes.append((.remove(i, marks.remove(at:i), pingOrder.remove(at:i)), i))
        selection = nil
    }
    mutating func undo() {
        guard let entry = changes.popLast() else { return }
        switch entry.change {
        case .insert:
            marks.removeLast()
            pingOrder.removeLast()
        case .repeatPing(let i, let previous):
            marks[i].repeats?.removeLast()
            pingOrder[i] = previous
        case .edit(let i, let text): marks[i].note = text
        case .remove(let i, let mark, let order):
            marks.insert(mark, at:i)
            pingOrder.insert(order, at:i)
        }
        selection = entry.previousSelection
    }
}

struct Archive {
    let directory: URL
    static func fingerprint(_ image: CGImage) -> String {
        guard let bytes = image.dataProvider?.data else { return "" }
        return Data(SHA256.hash(data: bytes as Data)).base64EncodedString()
    }
    func recent(inScope:((String)->Bool)?=nil) -> [(URL, Mark)] {
        let folders = (try? FileManager.default.contentsOfDirectory(at:directory, includingPropertiesForKeys:nil, options:.skipsHiddenFiles)) ?? []
        return folders.compactMap { path -> (URL,Mark)? in
            guard inScope?(path.lastPathComponent) != false,let data = try? Data(contentsOf:path.appendingPathComponent("mark.json")),
                  let mark = try? JSONDecoder().decode(Mark.self, from:data) else { return nil }
            return (path,mark)
        }.sorted { $0.1.date > $1.1.date }
    }
    func read(_ folder: URL, first: Mark) -> [Mark] {
        (try? record(folder,first:first).marks) ?? []
    }
    @discardableResult func save(_ marks: [Mark], image: CGImage, windows: [Int:Data] = [:]) throws -> URL {
        guard let mark = marks.first else { throw CocoaError(.fileWriteUnknown) }
        let fm = FileManager.default
        let id = UUID().uuidString
        let tmp = directory.appendingPathComponent("."+id)
        let folder = directory.appendingPathComponent(id,isDirectory:true)
        try fm.createDirectory(at:directory, withIntermediateDirectories:true, attributes:[.posixPermissions:0o700])
        try fm.createDirectory(at:tmp, withIntermediateDirectories:false, attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:tmp) }
        guard let png = NSBitmapImageRep(cgImage:image).representation(using:.png, properties:[:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to:tmp.appendingPathComponent("screen.png"))
        // Optional snapshots belong to this record. A failed supplement must
        // not prevent the frozen screen and the annotations from being saved.
        for (number, data) in windows {
            try? data.write(to:WindowSnapshot.file(in:tmp,number:number),options:.atomic)
        }
        try JSONEncoder().encode(mark).write(to:tmp.appendingPathComponent("mark.json"))
        if marks.count > 1 {
            try JSONEncoder().encode(Array(marks.dropFirst())).write(to:tmp.appendingPathComponent("others.json"))
        }
        try fm.moveItem(at:tmp, to:folder)
        return folder
    }
}
