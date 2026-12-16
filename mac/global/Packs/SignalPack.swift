import AppKit
import AVFoundation

enum PingEffect:String,Decodable { case ripple, rise, pulse }

struct PackLocation:Codable,Equatable {
    let manifest:URL
    let directory:URL
}

// Packs are data only. The manifest never specifies an absolute resource root.
final class SignalPack {
    static func validID(_ id:String)->Bool {
        id.utf8.count<=48 && id.range(of:"^[a-z][a-z0-9-]{0,47}\\z",options:.regularExpression) != nil
    }
    struct Entry:Decodable {
        let label:String
        let icon:String?
        let sound:String?
        let effect:PingEffect?
        let preset:String?
    }
    struct Manifest:Decodable {
        let version:Int
        let id:String
        let name:String
        let source:String
        let wheel:[String]
        let signals:[String:Entry]
        let tick:String?
        var style:SignalStyle {
            let extras=signals.keys.filter { !wheel.contains($0) }.sorted()
            return SignalStyle(rawValue:id,name:name,slots:wheel,catalog:wheel+extras,labels:signals.mapValues(\.label),presets:signals.compactMapValues(\.preset))
        }
        func validate() throws {
            guard version==1, SignalPack.validID(id), id != "native", !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                  name.count<=40, !source.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                  [4,8].contains(wheel.count), Set(wheel).count==wheel.count, signals.count<=64,
                  Set(wheel).isSubset(of:signals.keys) else { throw BridgeError(L("请检查素材包版本、ID、名称、来源和四向或八向布局。","Check the pack version, ID, name, source and four- or eight-way layout.")) }
            for (key,e) in signals {
                if let preset=e.preset,SignalIntent.presets[preset]==nil { throw BridgeError(L("未知意图预设 · ","Unknown intent preset · ")+preset) }
                guard SignalPack.validID(key), (1...8).contains(e.label.count), !e.label.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                      e.label.rangeOfCharacter(from:.controlCharacters)==nil, e.icon != nil || e.sound != nil
                else { throw BridgeError(L("请检查信号 \(key) 的 ID、名称和素材。","Check the ID, label and assets of signal \(key).")) }
            }
        }
    }
    let location:PackLocation
    let manifest:Manifest
    let style:SignalStyle
    private(set) var icons=[String:NSImage]()
    private var sounds=[String:NSSound]()
    var tick:NSSound? { manifest.tick.flatMap { sounds[$0] } }
    func sound(for id:String)->NSSound? {
        manifest.signals[SignalStyle.nativeIDs[id] ?? id]?.sound.flatMap { sounds[$0] }
    }
    func effect(for id:String)->PingEffect { manifest.signals[id]?.effect ?? .ripple }

    private static func file(_ url:URL,limit:Int=1_048_576) throws -> Data {
        let name=url.lastPathComponent
        guard url.isFileURL else { throw BridgeError(L("需要本机文件 · ","Local file required · ")+name) }
        do {
            let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
            guard info.isRegularFile==true,info.isSymbolicLink==false else {
                throw BridgeError(L("请选择普通文件，不能使用符号链接 · ","Choose a regular file without symbolic links · ")+name)
            }
            let tooLarge=BridgeError(L("文件超过 ","File exceeds ")+String(limit/1024)+" KiB · "+name)
            if let size=info.fileSize,size>limit { throw tooLarge }
            let data=try Data(contentsOf:url)
            guard data.count<=limit else { throw tooLarge }
            guard !data.isEmpty else { throw BridgeError(L("文件为空 · ","Empty file · ")+name) }
            return data
        } catch let error as BridgeError { throw error }
        catch let error as CocoaError where [.fileNoSuchFile,.fileReadNoSuchFile].contains(error.code) {
            throw BridgeError(L("找不到文件 · ","File not found · ")+name)
        } catch let error as CocoaError where error.code == .fileReadNoPermission {
            throw BridgeError(L("没有读取权限 · ","Read access denied · ")+name)
        } catch { throw BridgeError(L("无法读取 ","Cannot read ")+name+" · "+error.localizedDescription) }
    }
    // JSONDecoder accepts duplicate keys and trailing commas. Inspect the original
    // tokens before decoding loses that information, including escaped key names.
    private static func checkKeys(_ data:Data)throws {
        let bytes=Array(data)
        guard !bytes.contains(0),String(data:data,encoding:.utf8) != nil else { throw BridgeError(L("请将 pack.json 保存为 UTF-8。","Save pack.json in UTF-8.")) }
        var objects=[Set<String>](), i=0
        func skipSpace() {
            while i<bytes.count && [9,10,13,32].contains(bytes[i]) { i+=1 }
        }
        while i<bytes.count {
            let start=i
            i+=1
            switch bytes[start] {
            case 123: objects.append([])
            case 125: _=objects.popLast()
            case 44:
                skipSpace()
                if i<bytes.count && (bytes[i]==125 || bytes[i]==93) { throw BridgeError(L("请删除 pack.json 中的尾逗号。","Remove trailing commas from pack.json.")) }
            case 34:
                while i<bytes.count && bytes[i] != 34 { i += bytes[i]==92 ? 2 : 1 }
                guard i<bytes.count else { return } // malformed JSON is rejected by the decoder
                i+=1
                let end=i
                skipSpace()
                if i<bytes.count,bytes[i]==58,!objects.isEmpty,
                   let key=try? JSONDecoder().decode(String.self,from:data[start..<end]),
                   !objects[objects.count-1].insert(key).inserted {
                    throw BridgeError(L("清单字段重复 · ","Duplicate manifest field · ")+String(key.prefix(48)))
                }
            default: break
            }
        }
    }
    static func read(_ url:URL)throws->Manifest {
        let data=try file(url,limit:65536)
        try checkKeys(data)
        guard let value=try? JSONDecoder().decode(Manifest.self,from:data) else {
            throw BridgeError(L("无法解析 pack.json，请检查必填字段和动效名称。","Cannot parse pack.json. Check required fields and effect names."))
        }
        try value.validate()
        return value
    }
    init(_ location:PackLocation)throws {
        self.location=location
        manifest=try Self.read(location.manifest)
        style=manifest.style
        let root=location.directory.resolvingSymlinksInPath()
        func resource(_ path:String,icon:Bool)throws->(URL,Data) {
            let pattern=icon ? "^textures/[A-Za-z0-9_-]+\\.png\\z" : "^sounds/[A-Za-z0-9_-]+\\.wav\\z"
            guard path.range(of:pattern,options:.regularExpression) != nil else { throw BridgeError(L("素材路径无效 · ","Invalid asset path · ")+path) }
            let url=root.appendingPathComponent(path), parent=url.deletingLastPathComponent()
            guard (try? parent.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink)==false,
                  (try? FileManager.default.contentsOfDirectory(atPath:parent.path))?.contains(url.lastPathComponent)==true
            else { throw BridgeError(L("找不到素材或目录不可用 · ","Missing asset or unavailable directory · ")+path) }
            return (url,try Self.file(url))
        }
        func sound(_ path:String)throws {
            if sounds[path] != nil { return }
            let (url,bytes)=try resource(path,icon:false)
            guard bytes.starts(with:"RIFF".utf8),bytes.dropFirst(8).starts(with:"WAVE".utf8),
                  let file=try? AVAudioFile(forReading:url),file.fileFormat.commonFormat == .pcmFormatInt16,
                  [1,2].contains(file.fileFormat.channelCount),[44100,48000].contains(file.fileFormat.sampleRate),
                  let cue=NSSound(data:bytes),cue.duration>0,cue.duration<=3 else { throw BridgeError(L("无效 WAV · ","Invalid WAV · ")+path) }
            sounds[path]=cue
        }
        if let tick=manifest.tick { try sound(tick) }
        for (id,e) in manifest.signals {
            do {
                if let path=e.icon {
                    let (_,bytes)=try resource(path,icon:true)
                    guard bytes.count>25,bytes.starts(with:[137,80,78,71,13,10,26,10]),bytes[24]==8,bytes[25]==6,
                          [128,256,512].contains(bytes[16..<20].reduce(0){ $0*256+Int($1) }),
                          bytes[16..<20]==bytes[20..<24],let source=CGImageSourceCreateWithData(bytes as CFData,nil),
                          CGImageSourceGetCount(source)==1,let cg=CGImageSourceCreateImageAtIndex(source,0,nil)
                    else { throw BridgeError(L("无效 PNG · ","Invalid PNG · ")+path) }
                    icons[id]=NSImage(cgImage:cg,size:NSSize(width:48,height:48))
                }
                if let path=e.sound { try sound(path) }
            } catch { throw BridgeError(e.label+" · "+error.localizedDescription) }
        }
    }
}
