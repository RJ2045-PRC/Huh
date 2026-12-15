import AppKit

func checkFieldSelection() {
    func line(_ text: String, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat = 18) -> Line {
        Line(target: Target(rect: CGRect(x: x, y: y, width: w, height: h), text: text), words: [])
    }

    func select(_ point: CGPoint, in groups: [Cluster]) -> Target? {
        for group in groups where group.target.rect.contains(point) {
            let choices = group.levels(at: point)
            if !choices.isEmpty { return choices[group.defaultIndex(in: choices)] }
        }
        return nil
    }

    let size = CGSize(width: 1200, height: 800)
    let practice = try! Recognition.recognize(sampleScreen(size), size: size)
    let point = CGPoint(x: 688, y: 435)
    let card = practice.first { $0.target.rect.contains(point) && !$0.lines.isEmpty }!
    let choices = card.levels(at: point)
    let field = choices[card.defaultIndex(in: choices)]
    precondition(field.kind == "字段" && field.text == "退款率 3.8%" && field.rect.contains(point))
    precondition(card.target.rect.contains(field.rect) && card.target.rect != field.rect)
    precondition(card.target.text.contains("1.7%") && !card.target.text.contains("成交金额"))
    precondition(!choices.contains { $0.text.contains("86,400") })
    let change = card.lines.first { $0.target.text.contains("1.7%") }!.target
    precondition(!field.rect.intersects(change.rect))
    precondition(choices.contains { $0.text == "3.8%" && field.rect.contains($0.rect) })

    let tempLabel = line("温度：", x: 20, y: 20, w: 51)
    let tempValue = line("−12.5 °C", x: 79, y: 20, w: 68)
    let otherColumn = line("压力", x: 163, y: 20, w: 38)
    let horizontal = Cluster.group([otherColumn, tempLabel, tempValue])
    let temp = select(CGPoint(x: 90, y: 25), in: horizontal)!
    precondition(temp.kind == "字段" && temp.text == "温度： −12.5 °C")
    precondition(temp.rect == tempLabel.target.rect.union(tempValue.target.rect))
    precondition(!temp.rect.intersects(otherColumn.target.rect))

    let speed = Cluster.group([line("扫描速度", x: 20, y: 20, w: 76),
                               line("800 mm/s", x: 20, y: 48, w: 92)])
    let speedField = select(CGPoint(x: 30, y: 55), in: speed)
    precondition(speedField?.kind == "字段" && speedField?.text == "扫描速度 800 mm/s")

    let inline = line("订单编号 A-0482", x: 20, y: 60, w: 130).target
    let ids = FieldSelection.inline(in: inline) { _ in nil }
    precondition(ids.count == 1 && ids.first?.text == inline.text && ids.first?.rect == inline.rect)
    let beside = line("退款率 3.8% | 总额 ￥86,400", x: 20, y: 60, w: 250).target
    let separated = FieldSelection.inline(in: beside) { range in
        String(beside.text[range]).hasPrefix("退款率")
            ? CGRect(x: 20, y: 60, width: 98, height: 18)
            : CGRect(x: 141, y: 60, width: 129, height: 18)
    }
    precondition(separated.map(\.text) == ["退款率 3.8%", "总额 ￥86,400"])
    precondition(!separated[0].rect.intersects(separated[1].rect))
    let row = Line(target: beside, words: [], fields: separated)
    let rowGroups = Cluster.group([row])
    precondition(select(CGPoint(x: 195, y: 68), in: rowGroups)?.text == "总额 ￥86,400")
    precondition(FieldSelection.inline(in: beside) { _ in beside.rect }.isEmpty)
    let collapsed = line("退款率3.8% 转化率9.4%", x: 20, y: 60, w: 250).target
    let collapsedFields = FieldSelection.inline(in: collapsed) { range in
        String(collapsed.text[range]).hasPrefix("退款率")
            ? CGRect(x: 20, y: 60, width: 98, height: 18)
            : CGRect(x: 141, y: 60, width: 129, height: 18)
    }
    precondition(collapsedFields.map(\.text) == ["退款率3.8%", "转化率9.4%"])

    let heading = line("销售额", x: 100, y: 90, w: 60)
    let nearbyLabel = line("退款率", x: 32, y: 122, w: 61)
    let rate = line("3.8%", x: 100, y: 122, w: 55)
    let ratePoint = CGPoint(x: 120, y: 130)
    let ambiguous = Cluster.group([heading, nearbyLabel, rate])
    precondition(select(ratePoint, in: ambiguous)?.kind == "文字行")
    let divided = Cluster.group([heading, rate], panels: [
        CGRect(x: 95, y: 85, width: 72, height: 26),
        CGRect(x: 95, y: 118, width: 72, height: 26)
    ])
    precondition(select(ratePoint, in: divided)?.kind == "文字行")
    let text = line("Today we verified the results.", x: 20, y: 180, w: 220)
    let next = line("They are ready for publication.", x: 21, y: 207, w: 222)
    let firstWord = Target(rect: CGRect(x: 20, y: 180, width: 46, height: 18), text: "Today", kind: "词语")
    let paragraph = Cluster.group([Line(target: text.target, words: [firstWord]), next])
    precondition(select(CGPoint(x: 36, y: 188), in: paragraph)?.text == text.target.text)

    let mark = Mark(date: Date(), screen: size, point: point, selected: field, context: card.target.text,
                    signal: "?", note: "", fingerprint: "before", windowID: "test", sourceApp: "fixture")
    let decoded = try! JSONDecoder().decode(Mark.self, from: JSONEncoder().encode(mark))
    precondition(decoded.point == point && decoded.selected.text == field.text)
    precondition(decoded.located(hash: "before", size: size, window: nil, clusters: [])?.point == point)
    var moved = card
    let newField = Target(rect: field.rect.offsetBy(dx: -20, dy: 15), text: field.text, kind: field.kind)
    moved.fields = [newField]
    let restored = decoded.located(hash: "later", size: size, window: "test", clusters: [moved])
    precondition(restored?.point == CGPoint(x: point.x - 20, y: point.y + 15) && restored?.sourceApp == "fixture")
    precondition(decoded.located(hash: "later", size: size, window: "other", clusters: [moved]) == nil)
    precondition(decoded.located(hash: "later", size: size, window: "test", clusters: [moved, moved]) == nil)
    moved.fields.append(newField)
    precondition(decoded.located(hash: "later", size: size, window: "test", clusters: [moved]) == nil)
    let beforeLabel = line("Refund rate", x: 20, y: 60, w: 80)
    let beforeValue = line("3.8%", x: 20, y: 85, w: 50)
    let beforeChange = line("+1.7% 较上期", x: 20, y: 119, w: 100)
    let valuePoint = CGPoint(x: 38, y: 92)
    let old = Mark(date: Date(), screen: size, point: valuePoint, selected: beforeValue.target,
                   context: "Refund rate\n3.8%", signal: "?", note: "", fingerprint: "before", windowID: "test")
    let regrouped = Cluster.group([beforeLabel, beforeValue, beforeChange])
    precondition(regrouped.count == 1 && regrouped[0].target.text.contains("较上期"))
    precondition(old.located(hash: "later", size: size, window: "test", clusters: regrouped)?.point == valuePoint)
    checkFieldDashboard()
    print("Fields: practice OCR, card bounds, signed units, identifiers, columns and anchors OK")
}

private func checkFieldDashboard() {
    let size = CGSize(width: 1024, height: 640)
    let image = NSImage(size: size, flipped: true) { bounds in
        NSColor(srgbRed: 0.91, green: 0.94, blue: 0.97, alpha: 1).setFill()
        bounds.fill()
        NSColor.white.setFill()
        for rect in [
            CGRect(x: 30, y: 75, width: 265, height: 172),
            CGRect(x: 320, y: 75, width: 305, height: 172),
            CGRect(x: 650, y: 75, width: 344, height: 172),
            CGRect(x: 30, y: 278, width: 964, height: 326),
        ] { rect.fill() }
        func draw(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat = 21, bold: Bool = false) {
            paintText(text, at: CGPoint(x: x, y: y), size: size, color: .black, weight: bold ? .bold : .regular)
        }
        draw("生产监控 Production Overview", 34, 24, 27, bold: true)
        draw("扫描速度", 50, 96)
        draw("800 mm/s", 50, 133, 34, bold: true)
        draw("+2.1% 较上期", 50, 189, 16)
        draw("Laser Power", 342, 96)
        draw("250 W", 342, 133, 34, bold: true)
        draw("Ambient Temp −12.5 °C", 342, 195, 17)
        draw("订单编号 A-0482", 674, 100)
        draw("退款率 3.8%   转化率 9.4%", 674, 155, 18)
        draw("Delay: 8 ms | Errors: 42", 674, 195, 16)
        draw("样件", 53, 300, 17, bold: true)
        draw("Samples", 238, 300, 17, bold: true)
        draw("成品率", 420, 300, 17, bold: true)
        draw("每批净重", 603, 300, 17, bold: true)
        for (y, row) in [(344.0, ["Batch A-04", "128", "96.2%", "3.6 kg"]),
                         (382.0, ["Batch B-08", "96", "94.0%", "2.9 kg"])] {
            for (x, value) in zip([53.0, 238.0, 420.0, 603.0], row) { draw(value, x, y, 17) }
        }
        draw("采样备注：备用设备的结果仅供对照。", 53, 449, 18)
        draw("Torque: 5 N·m", 53, 511, 13)
        draw("Status: READY", 238, 511, 13)
        return true
    }
    let imageRef = image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
    let groups = try! Recognition.recognize(imageRef, size: size)
    let probes: [(point: CGPoint, text: String, field: Bool, column: ClosedRange<CGFloat>)] = [
        (CGPoint(x: 80, y: 155), "扫描速度 800 mm/s", true, 30...295),
        (CGPoint(x: 369, y: 155), "Laser Power 250 W", true, 320...625),
        (CGPoint(x: 477, y: 204), "Ambient Temp -12.5 °C", true, 320...625),
        (CGPoint(x: 776, y: 113), "订单编号 A-0482", true, 650...994),
        (CGPoint(x: 742, y: 165), "退款率 3.8%", true, 650...994),
        (CGPoint(x: 840, y: 165), "转化率 9.4%", true, 650...994),
        (CGPoint(x: 734, y: 203), "Delay: 8 ms", true, 650...994),
        (CGPoint(x: 818, y: 203), "Errors: 42", true, 650...994),
        (CGPoint(x: 249, y: 353), "Samples 128", true, 195...380),
        (CGPoint(x: 441, y: 353), "成品率 96.2%", true, 380...560),
        (CGPoint(x: 617, y: 353), "每批净重 3.6 kg", true, 560...994),
        (CGPoint(x: 247, y: 391), "96", false, 195...380),
        (CGPoint(x: 441, y: 391), "94.0%", false, 380...560),
        (CGPoint(x: 617, y: 391), "2.9 kg", false, 560...994),
        (CGPoint(x: 101, y: 518), "Torque: 5 N.m", true, 30...195),
        (CGPoint(x: 299, y: 518), "Status: READY", false, 195...380),
    ]
    func normalize(_ text: String) -> String {
        text.filter { !$0.isWhitespace }
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: "·", with: ".")
            .replacingOccurrences(of: "⋅", with: ".")
            .replacingOccurrences(of: "：", with: ":")
    }
    for probe in probes {
        let group = groups.first {
            $0.target.rect.insetBy(dx: -2, dy: -2).contains(probe.point) && !$0.levels(at: probe.point).isEmpty
        }!
        let choices = group.levels(at: probe.point)
        let selected = choices[group.defaultIndex(in: choices)]
        precondition(normalize(selected.text) == normalize(probe.text),
                     "Dashboard expected \(probe.text), got \(selected.text)")
        precondition(selected.kind == (probe.field ? FieldSelection.kind : "文字行"))
        precondition(selected.rect.contains(probe.point))
        precondition(probe.column.contains(selected.rect.minX) && probe.column.contains(selected.rect.maxX),
                     "Dashboard \(probe.text) selection \(selected.rect) extends beyond its column")
        if probe.point.y == 353 { precondition(selected.rect.maxY < 382) }
        if probe.point.y == 391 { precondition(selected.rect.minY > 370) }
        if probe.text == "扫描速度 800 mm/s" {
            precondition(choices.first?.text.contains("较上期") == true)
            precondition(!choices.contains { $0.text.contains("250") })
        }
    }
    print("Dashboard OCR: \(probes.count) points, \(probes.filter(\.field).count) fields, \(probes.filter { !$0.field }.count) whole-line fallbacks, no cross-column or cross-row selection")
}
