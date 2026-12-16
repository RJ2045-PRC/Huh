import Foundation

enum FieldSelection {
    static let kind = "字段"
    private static let separator = try! NSRegularExpression(pattern: #"[|｜;；]"#)
    private static let spacing = try! NSRegularExpression(pattern: #"\h+"#)
    private static let label = try! NSRegularExpression(pattern: #"\A[\p{L}][\p{L} .·/()（）-]{0,21}\z"#)
    private static let value: NSRegularExpression = {
        let amount = #"[+\-−±＋－]?\h*[$¥￥€£]?\h*[+\-−＋－]?\h*(?:\p{Nd}{1,3}(?:[,，]\p{Nd}{3})+|\p{Nd}+)(?:[.．]\p{Nd}+)?"#
        let units = #"[%％‰]|°[CF]?|℃|℉|元|万元|亿元|元/件|万|亿|个|件|人|次|天|小时|分钟|秒|毫秒|千克|公斤|公里|米|毫升|升|吨|pp|bps|ms|s|min|h|(?:mm|cm|km|m|μm|µm)(?:/s)?|km/h|m²|m³|kg|mg|g|mL|L|Hz|kHz|MHz|W|kW|V|A|N[·⋅.]m|B|KB|MB|GB|TB|USD|CNY|RMB"#
        let identifier = #"#?(?=[A-Za-z0-9./-]*[0-9])(?=[A-Za-z0-9./-]*[A-Za-z./-])[A-Za-z0-9]+(?:[./-][A-Za-z0-9]+)*|#\p{Nd}+"#
        return try! NSRegularExpression(pattern: #"\A(?:"# + amount + #"(?:\h*(?:"# + units + #"))?|"# + identifier + #")\z"#)
    }()
    private static let change = try! NSRegularExpression(pattern:
        #"\A(?:[+\-−＋－↑↓]\h*\p{Nd}|较上期|同比|环比|vs\.?\h)"#,
        options: .caseInsensitive)

    private static func matches(_ pattern: NSRegularExpression, _ text: String) -> Bool {
        pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isLabel(_ text: String) -> Bool {
        let name = clean(clean(text).trimmingCharacters(in: CharacterSet(charactersIn: ":：=")))
        return matches(label, name) && !matches(value, name) &&
            name.split(whereSeparator: \.isWhitespace).count <= 4
    }

    private static func isValue(_ text: String) -> Bool {
        matches(value, clean(text))
    }

    static func inline(in target: Target, bounds: (Range<String.Index>) -> CGRect?) -> [Target] {
        let text = target.text
        let splits = separator.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text) }
        var ranges = [Range<String.Index>]()
        var start = text.startIndex
        for split in splits {
            ranges.append(start..<split.lowerBound)
            start = split.upperBound
        }
        ranges.append(start..<text.endIndex)
        let spans = ranges.flatMap { fieldSpans(in: text, range: $0) }
        let fields = spans.compactMap { span -> Target? in
            let entireLine = span == text.startIndex..<text.endIndex
            guard let rect = entireLine ? target.rect : bounds(span),
                  !rect.isEmpty, entireLine || rect.width < target.rect.width * 0.97 else { return nil }
            return Target(rect: rect, text: String(text[span]), kind: kind)
        }
        guard fields.count == spans.count, fields.indices.allSatisfy({ index in
            fields[..<index].allSatisfy { !$0.rect.insetBy(dx: 1, dy: 0).intersects(fields[index].rect) }
        }) else { return [] }
        return fields
    }

    private static func fieldSpans(in text: String, range: Range<String.Index>) -> [Range<String.Index>] {
        guard let first = text[range].firstIndex(where: { !$0.isWhitespace }),
              let last = text[range].lastIndex(where: { !$0.isWhitespace }),
              text[range].count < 90 else { return [] }
        let end = text.index(after: last)
        let gaps = spacing.matches(in: text, range: NSRange(first..<end, in: text))
            .compactMap { Range($0.range, in: text) }
        var start = first
        var spans = [Range<String.Index>]()
        // Vision can collapse wider visual spacing. Accept a split only if every part is a field.
        while !inlinePair(String(text[start..<end])) {
            guard let gap = gaps.last(where: {
                $0.lowerBound > start && inlinePair(String(text[start..<$0.lowerBound]))
            }) else { return [] }
            spans.append(start..<gap.lowerBound)
            start = gap.upperBound
        }
        spans.append(start..<end)
        return spans
    }

    private static func inlinePair(_ text: String) -> Bool {
        if let delimiter = text.firstIndex(where: { ":：=".contains($0) }) {
            return isLabel(String(text[..<delimiter])) && isValue(String(text[text.index(after: delimiter)...]))
        }
        // Spacing or a transition from a Han label to a value is needed for implicit fields.
        for index in text.indices.dropFirst() {
            let previous = text[text.index(before: index)]
            if previous.isWhitespace ||
                (previous.unicodeScalars.first.map { (0x3400...0x9FFF).contains($0.value) } == true &&
                 ("+−-±＋－¥￥$€£#".contains(text[index]) || text[index].isNumber)) {
                if isLabel(String(text[..<index])) && isValue(String(text[index...])) { return true }
            }
        }
        return false
    }

    static func groups(in lines: [Line], panels: [CGRect]) -> [(Cluster, [Int])] {
        let boxes = lines.map(\.target.rect)
        let panelIDs = boxes.map { box in panels.firstIndex { $0.insetBy(dx: -2, dy: -2).contains(box) } }
        let labels = lines.indices.filter { isLabel(lines[$0].target.text) }
        let values = lines.indices.filter { isValue(lines[$0].target.text) }
        var pairs = [(label: Int, value: Int)]()
        for value in values {
            let candidates = labels.filter { label in
                label != value && panelIDs[label] == panelIDs[value] &&
                    adjacent(label: boxes[label], value: boxes[value]) &&
                    clear(boxes[label].union(boxes[value]), except: [label, value], boxes: boxes)
            }
            if candidates.count == 1 { pairs.append((candidates[0], value)) }
        }
        let counts = Dictionary(grouping: pairs, by: \.label)
        var groups = [(Cluster, [Int])]()
        var used = Set<Int>()
        func addGroup(_ initial: [Int], fields: [Target], allowBare: Bool) {
            let value = initial[initial.count - 1]
            let initialBounds = initial.reduce(CGRect.null) { $0.union(boxes[$1]) }
            var members = initial
            let nearbyChanges = lines.indices.filter { index in
                !initial.contains(index) && !used.contains(index) && panelIDs[index] == panelIDs[value] &&
                    (panelIDs[index] != nil || !values.contains(index)) && matches(change, clean(lines[index].target.text)) &&
                    below(initialBounds, boxes[index]) &&
                    clear(initialBounds.union(boxes[index]), except: members + [index], boxes: boxes)
            }
            if nearbyChanges.count == 1 { members.append(nearbyChanges[0]) }
            let membersLines = members.map { lines[$0] }
            let bounds = members.reduce(CGRect.null) { $0.union(boxes[$1]) }
            let panel = panelIDs[value].map { panels[$0] }
                .flatMap { clear($0, except: members, boxes: boxes) ? $0.union(bounds) : nil }
            guard allowBare || panel != nil || members.count > 1 else { return }
            used.formUnion(members)
            let text = membersLines.map(\.target.text).joined(separator: "\n")
            groups.append((Cluster(target: Target(rect: panel ?? bounds, text: text, kind: "文字块"),
                                   lines: membersLines, fields: fields, hasPanel: panel != nil), members))
        }
        for pair in pairs where counts[pair.label]?.count == 1 && !used.contains(pair.value) {
            let label = lines[pair.label].target, value = lines[pair.value].target
            let field = Target(rect: label.rect.union(value.rect), text: clean(label.text) + " " + clean(value.text), kind: kind)
            addGroup([pair.label, pair.value], fields: [field], allowBare: true)
        }
        for index in lines.indices where !lines[index].fields.isEmpty && !used.contains(index) {
            addGroup([index], fields: [], allowBare: false)
        }
        return groups
    }

    private static func adjacent(label: CGRect, value: CGRect) -> Bool {
        let gap = value.minX - label.maxX
        let overlapY = min(label.maxY, value.maxY) - max(label.minY, value.minY)
        let sameRow = overlapY >= min(label.height, value.height) * 0.55 &&
            gap >= -2 && gap <= min(28, max(label.height, value.height) * 1.1)
        return sameRow || below(label, value)
    }

    private static func below(_ upper: CGRect, _ lower: CGRect) -> Bool {
        let gap = lower.minY - upper.maxY
        let overlap = min(upper.maxX, lower.maxX) - max(upper.minX, lower.minX)
        let aligned = abs(upper.minX - lower.minX) <= min(14, lower.height * 0.6) ||
            abs(upper.midX - lower.midX) <= min(10, lower.height * 0.45)
        return aligned && overlap >= min(upper.width, lower.width) * 0.65 &&
            gap >= -2 && gap <= min(34, max(upper.height, lower.height) * 0.95)
    }

    private static func clear(_ rect: CGRect, except: [Int], boxes: [CGRect]) -> Bool {
        boxes.indices.allSatisfy { except.contains($0) || !boxes[$0].insetBy(dx: 2, dy: 2).intersects(rect) }
    }
}
