import Foundation

// The file vocabulary is stable across UI languages and local Codable changes.
private enum FileIntentRole:String,Codable,CaseIterable {
    case note, question, check, target, reference, keep, compare, avoid, bookmark

    var value:IntentRole {
        switch self {
        case .note: .note
        case .question: .question
        case .check: .check
        case .target: .target
        case .reference: .reference
        case .keep: .keep
        case .compare: .compare
        case .avoid: .avoid
        case .bookmark: .bookmark
        }
    }
}

private enum FileIntentImage:String,Codable,CaseIterable {
    case automatic, text, image

    var value:ImagePreference {
        switch self {
        case .automatic: .automatic
        case .text: .text
        case .image: .image
        }
    }
}

private struct IntentFile:Codable {
    struct Entry:Codable {
        var name:String
        let instruction:String
        let role:FileIntentRole
        let link:Bool
        let surrounding:Bool
        let image:FileIntentImage

        init(_ intent:SignalIntent) {
            name=IntentNames.trim(intent.name)
            instruction=intent.instruction
            role=FileIntentRole.allCases.first { $0.value == (intent.role ?? .note) } ?? .note
            link=intent.link ?? false
            surrounding=intent.surrounding ?? false
            image=FileIntentImage.allCases.first { $0.value == (intent.image ?? .automatic) } ?? .automatic
        }

        var value:SignalIntent {
            var intent=SignalIntent(name,instruction,role:role.value,link:link)
            intent.surrounding=surrounding
            intent.image=image.value
            return intent
        }
    }

    static let format="huh.intents"
    static let version=1
    static let limit=1_048_576
    let format:String
    let version:Int
    let intents:[Entry]

    init(_ templates:[IntentTemplate]) {
        format=Self.format
        version=Self.version
        intents=templates.map { Entry($0.value) }
    }

    static func read(_ url:URL)throws->[SignalIntent] {
        guard url.isFileURL,url.pathExtension.lowercased()=="json" else {
            throw BridgeError(L("请选择一个本机 JSON 意图文件。","Choose a local JSON intent file."))
        }
        let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile==true,info.isSymbolicLink==false else {
            throw BridgeError(L("请选择普通的 JSON 文件。","Choose a regular JSON file."))
        }
        guard (info.fileSize ?? 0)<=limit else { throw sizeError }
        let file=try FileHandle(forReadingFrom:url)
        defer { try? file.close() }
        let data=try file.read(upToCount:limit+1) ?? Data()
        guard data.count<=limit else { throw sizeError }
        struct Header:Decodable { let format:String; let version:Int }
        let decoder=JSONDecoder()
        guard let header=try? decoder.decode(Header.self,from:data),header.format==format else {
            throw BridgeError(L("无法识别文件。请选择 Huh? 意图 JSON 文件。","Choose a JSON file in the Huh? intent format."))
        }
        guard header.version==version else {
            throw BridgeError(L("意图文件版本 \(header.version) 不受支持，当前支持版本 \(version)。",
                                "Intent file version \(header.version) is unsupported. This app supports version \(version)."))
        }
        let document:Self
        do { document=try decoder.decode(Self.self,from:data) }
        catch {
            let row=rowNumber(for:error)
            throw BridgeError(row.map { L("第 \($0) 条意图字段缺失或无效。","Intent \($0) has missing or invalid fields.") }
                              ?? L("意图文件需要有效的 intents 数组。","The intent file needs a valid intents array."))
        }
        return try document.intents.enumerated().map { index,entry in
            let name=IntentNames.trim(entry.name)
            guard IntentNames.valid(name,original:entry.name),entry.instruction.count<=SignalIntent.instructionLimit else {
                throw BridgeError(L("第 \(index+1) 条意图名称或说明无效。名称须为 1–\(SignalIntent.nameLimit) 字，说明最多 \(SignalIntent.instructionLimit) 字。",
                                    "Check the name and instruction in intent \(index+1). Names need 1–\(SignalIntent.nameLimit) characters. Instructions allow up to \(SignalIntent.instructionLimit)."))
            }
            var value=entry.value
            value.name=name
            return value
        }
    }

    private static func rowNumber(for error:Error)->Int? {
        let path:[CodingKey]
        switch error {
        case DecodingError.keyNotFound(_,let context),DecodingError.typeMismatch(_,let context),
             DecodingError.valueNotFound(_,let context),DecodingError.dataCorrupted(let context):
            path=context.codingPath
        default: return nil
        }
        guard path.first?.stringValue=="intents",path.count>1 else { return nil }
        return path[1].intValue.map { $0+1 }
    }

    func data()throws->Data {
        guard intents.allSatisfy({ IntentNames.valid($0.name) && $0.instruction.count<=SignalIntent.instructionLimit }) else {
            throw BridgeError(L("意图名称或说明不符合导出要求。","Check the intent names and instruction lengths before exporting."))
        }
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
        var data=try encoder.encode(self)
        data.append(0x0A)
        guard data.count<=Self.limit else { throw Self.sizeError }
        return data
    }

    private static var sizeError:BridgeError {
        BridgeError(L("意图文件不能超过 1 MiB。","Intent files are limited to 1 MiB."))
    }
}

enum IntentNames {
    static func trim(_ name:String)->String { name.trimmingCharacters(in:.whitespacesAndNewlines) }

    static func key(_ name:String)->String {
        trim(name).folding(options:.caseInsensitive,locale:Locale(identifier:"en_US_POSIX"))
    }

    static func valid(_ name:String,original:String?=nil)->Bool {
        !name.isEmpty && name.count<=SignalIntent.nameLimit &&
            (original ?? name).rangeOfCharacter(from:.controlCharacters)==nil
    }
}

struct IntentImport {
    struct Row:Equatable {
        enum Action { case add, rename, skip }
        let sourceName:String
        let value:SignalIntent
        let action:Action
    }

    let filename:String
    fileprivate let values:[SignalIntent]
    let rows:[Row]
    var addedCount:Int { rows.count-skippedCount }
    var skippedCount:Int { rows.filter { $0.action == .skip }.count }
    var renamedCount:Int { rows.filter { $0.action == .rename }.count }

    fileprivate init(filename:String,values:[SignalIntent],templates:[IntentTemplate]) {
        self.filename=filename
        self.values=values
        var byName=[String:[SignalIntent]]()
        for template in templates {
            let intent=template.value
            byName[IntentNames.key(intent.name),default:[]].append(intent)
            let displayed=IntentNames.key(intent.displayName)
            if displayed != IntentNames.key(intent.name) { byName[displayed,default:[]].append(intent) }
        }
        func matches(_ old:SignalIntent,_ incoming:SignalIntent)->Bool {
            old.instruction==incoming.instruction && (old.role ?? .note)==incoming.role &&
                (old.link ?? false)==incoming.link && (old.surrounding ?? false)==incoming.surrounding &&
                (old.image ?? .automatic)==incoming.image
        }

        // Reserve authored names in the incoming file before choosing any suffixes.
        let incomingNames=Set(values.map { IntentNames.key($0.name) })
        var planned=[Row]()
        for original in values {
            var value=original
            var suffix=2
            var action=Row.Action.add
            while let existing=byName[IntentNames.key(value.name)] {
                if existing.contains(where:{ matches($0,value) }) {
                    action = .skip
                    break
                }
                repeat {
                    let ending=" (\(suffix))"
                    value.name=IntentNames.trim(String(original.name.prefix(SignalIntent.nameLimit-ending.count)))+ending
                    suffix+=1
                } while incomingNames.contains(IntentNames.key(value.name))
                action = .rename
            }
            if action != .skip {
                byName[IntentNames.key(value.name),default:[]].append(value)
            }
            planned.append(Row(sourceName:original.name,value:value,action:action))
        }
        rows=planned
    }
}

extension Preferences {
    func exportIntents(_ templates:[IntentTemplate],to url:URL)throws {
        guard url.isFileURL else { throw BridgeError(L("请选择本机文件位置。","Choose a local file location.")) }
        try IntentFile(templates).data().write(to:url,options:.atomic)
    }

    func prepareIntentImport(from url:URL)throws->IntentImport {
        let values=try IntentFile.read(url)
        return IntentImport(filename:url.lastPathComponent,values:values,templates:templates)
    }

    func refreshedIntentImport(_ request:IntentImport)->IntentImport {
        IntentImport(filename:request.filename,values:request.values,templates:templates)
    }

    func addImportedIntents(_ request:IntentImport)throws {
        guard refreshedIntentImport(request).rows==request.rows else {
            throw BridgeError(L("意图库已变化，请核对更新后的预览。","The library changed. Review the updated preview."))
        }
        let added=request.rows.filter { $0.action != .skip }.map { IntentTemplate(value:$0.value) }
        if !added.isEmpty { saveTemplates(templates+added) }
    }
}
