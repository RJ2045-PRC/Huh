import Foundation

// Only presentation is localized. Existing enum raw values, OCR, notes and
// exchange files stay in their original form.
enum Language:String {
    case chinese="zh-Hans", english="en"

    enum Interface:String,CaseIterable {
        case system, chinese="zh-Hans", english="en"
        var title:String {
            switch self {
            case .system: return L("跟随系统","System")
            case .chinese: return "简体中文"
            case .english: return "English"
            }
        }
    }
    enum Output:String,CaseIterable {
        case followUI, chinese="zh-Hans", english="en"
        var title:String {
            switch self {
            case .followUI: return L("跟随界面","Follow UI")
            case .chinese: return "简体中文"
            case .english: return "English"
            }
        }
    }
    static let interfaceKey="language.interface"
    static let outputKey="language.output"
    static private(set) var interface:Interface = .system
    static private(set) var outputChoice:Output = .followUI
    static func setInterface(_ value:Interface) { interface=value }
    static func setOutput(_ value:Output) { outputChoice=value }
    static func load(_ store:UserDefaults) {
        setInterface(Interface(rawValue:store.string(forKey:interfaceKey) ?? "") ?? .system)
        setOutput(Output(rawValue:store.string(forKey:outputKey) ?? "") ?? .followUI)
    }
    static func system(_ preferred:[String])->Language {
        for id in preferred {
            switch Locale.Language(identifier:id).languageCode?.identifier {
            case "zh": return .chinese
            case "en": return .english
            default: continue
            }
        }
        return .english
    }
    private static let systemLanguage=system(Locale.preferredLanguages)
    static var ui:Language { Language(rawValue:interface.rawValue) ?? systemLanguage }
    static var output:Language { Language(rawValue:outputChoice.rawValue) ?? ui }
    static var locale:Locale { Locale(identifier:ui.rawValue) }
}

func L(_ chinese:String,_ english:String)->String { Language.ui == .english ? english : chinese }
func A(_ chinese:String,_ english:String)->String { Language.output == .english ? english : chinese }

extension IntentRole {
    var english:String {
        switch self {
        case .note: return "Note"
        case .question: return "Question"
        case .check: return "Check"
        case .target: return "Target"
        case .reference: return "Reference"
        case .keep: return "Keep"
        case .compare: return "Compare"
        case .avoid: return "Avoid"
        case .bookmark: return "Bookmark"
        }
    }
    var title:String { L(rawValue,english) }
    var outputTitle:String { A(rawValue,english) }
}

extension ImagePreference {
    var title:String {
        switch self {
        case .automatic: return L(rawValue,"Auto")
        case .text: return L(rawValue,"Prefer text")
        case .image: return L(rawValue,"Prefer images")
        }
    }
}

extension Scope {
    var english:String {
        switch self {
        case .full: return "Full screen"
        case .window: return "App window"
        case .regions: return "Marked areas"
        case .text: return "Text only"
        }
    }
    var title:String { L(rawValue,english) }
}

extension ContextMode {
    var title:String {
        switch self {
        case .compact: return L(rawValue,"Brief")
        case .balanced: return L(rawValue,"Balanced")
        case .detailed: return L(rawValue,"Detailed")
        }
    }
}

extension CopyMode {
    var title:String { self == .standard ? L(rawValue,"Direct copy") : L(rawValue,"Codex plugin") }
}

extension AttachmentPolicy {
    var title:String {
        switch self {
        case .auto: return L(rawValue,"Auto")
        case .window: return Scope.window.title
        case .regions: return Scope.regions.title
        case .text: return Scope.text.title
        }
    }
}

extension WheelEffect {
    var title:String {
        switch self {
        case .ripple: return L(rawValue,"Ripple")
        case .rise: return L(rawValue,"Rise")
        case .pulse: return L(rawValue,"Pulse")
        case .off: return L(rawValue,"Off")
        }
    }
}

extension SignalStyle {
    var displayName:String { self == .native ? L(name,"Huh? Native") : name }
}

extension HandoffPolicy {
    var displayName:String {
        switch name {
        case "日常使用": return L(name,"Everyday")
        case "UI 设计": return L(name,"UI Design")
        case "论文阅读": return L(name,"Paper Reading")
        case "软件开发": return L(name,"Development")
        case "混合预设": return L(name,"Mixed presets")
        default: return name
        }
    }
}
extension WorkPreset {
    var displayName:String { policy.displayName }
}

extension Target {
    var displayText:String {
        switch (kind,text) {
        case ("位置","画面位置"): return L(text,"Screen position")
        case ("区域","手动框选"): return L(text,"Manual selection")
        case ("区域","画面区域"): return L(text,"Screen area")
        default: return text
        }
    }
}

extension SignalIntent {
    // Match both original fields. A customized instruction with a familiar name
    // must never be substituted with the bundled text.
    private static let translations:[String:(name:String,title:String,prompt:String)]=[
        "解释选中内容的含义。":("提问","Ask","Explain the selected content."),
        "检查这里是否存在问题，并说明依据。":("注意","Review","Check for problems here and explain the evidence."),
        "保留这个方案，后续沿用。":("确认","Confirm","Keep using this approach."),
        "把这里列为后续需要回看的重点。":("标记","Flag","Flag this for later review."),
        "把这部分加入收藏。":("收藏","Favorite","Add this to favorites."),
        "换一种思路重新处理。":("重做","Redo","Try a different approach."),
        "补上缺少的细节。":("补充","Add","Fill in the missing details."),
        "检查这部分能否删去。":("删除","Remove","Check whether this can be removed."),
        "按批注修改此处。":("修改","Edit","Edit this according to the note."),
        "只参考批注指定的部分。":("参考","Reference","Use only the parts identified in the note as references."),
        "避免沿用此处的做法。":("避免","Avoid","Avoid the approach shown here."),
        "解释概念、物理机制及其在研究中的作用。":("解释","Explain","Explain the concept, physical mechanism and role in the study."),
        "核查结论的依据、假设和局限。":("质疑","Question","Examine the evidence, assumptions and limitations of the conclusion."),
        "追溯原文和证据，无法确认时注明。":("查证","Verify","Trace the original source and evidence. Flag anything that cannot be verified."),
        "列为后续阅读重点。":("文献标记","Bookmark","Flag this for further reading."),
        "定位触发条件和根因，提出最小修复方案。":("修复","Fix","Identify the trigger and root cause, then propose a minimal fix."),
        "分析原因并给出验证步骤。":("排查","Diagnose","Analyze the cause and provide verification steps."),
        "保留现有行为。":("保持不变","Keep","Preserve the existing behavior."),
        "在保持行为的前提下简化实现。":("重构","Refactor","Simplify the implementation while preserving behavior."),
        "参考布局，保留目标原有设计语言。":("参考布局","Layout reference","Use this layout as a reference while preserving the target’s design language."),
        "核对单位、计算口径和依据。":("核对数据","Check data","Check the units, calculation basis and supporting evidence.")
    ]
    private static let packInstructions=[
        "记录这个位置。":"Record this location.",
        "识别这里可能误导判断的内容。":"Identify anything misleading here.",
        "暂缓处理，回到上一步。":"Pause and go back one step.",
        "认可这个处理方式。":"Approve this approach.",
        "记录这个阶段的成果。":"Record the results of this stage.",
        "这里已经核查完毕。":"This has been verified.",
        "从相反的角度重新审视这个问题。":"Reconsider the issue from the opposite perspective.",
        "指出这里可能的风险及影响。":"Identify potential risks and their impact.",
        "给出下一步的具体建议。":"Recommend specific next steps.",
        "标记我正在处理的内容。":"Mark what I am working on.",
        "优先分析这个问题，给出解决方案。":"Prioritize this issue and propose a solution.",
        "帮我梳理这里遇到的困难。":"Help me clarify the difficulties here.",
        "列出还需补充的信息和证据。":"List the missing information and evidence.",
        "解释这个结果，检查是否有遗漏。":"Explain this result and check for omissions.",
        "核对这里的来源和潜在误导。":"Check the source and any potentially misleading content."
    ]
    private var english:(title:String,prompt:String) {
        if name=="标注",instruction.isEmpty { return ("Note","") }
        if instruction=="保留此处的位置和行为。",name=="保留" || name=="保持不变" {
            return (name=="保留" ? "Keep" : "Keep unchanged","Preserve the position and behavior here.")
        }
        if let text=Self.translations[instruction],name==text.name { return (text.title,text.prompt) }
        return (name,Self.packInstructions[instruction] ?? instruction)
    }
    var displayName:String { L(name,english.title) }
    var displayInstruction:String { L(instruction,english.prompt) }
    var outputName:String { A(name,english.title) }
    var outputInstruction:String { A(instruction,english.prompt) }
    var editableCopy:Self {
        var copy=self
        copy.name=displayName
        copy.instruction=displayInstruction
        return copy
    }
}

extension Mark {
    var displayApp:String? { windowID=="practice" && verifiedApp=="练习" ? L("练习","Practice") : verifiedApp }
    var outputApp:String? { windowID=="practice" && verifiedApp=="练习" ? A("练习","Practice") : verifiedApp }
}

extension AppIcon {
    var title:String {
        switch self {
        case .midnight: return L("极夜","Midnight")
        case .cream: return L("奶油","Cream")
        case .mint: return L("薄荷","Mint")
        case .blueberry: return L("蓝莓","Blueberry")
        case .macintosh: return "Macintosh"
        case .glacier: return L("冰川","Glacier")
        case .classic: return L("经典","Classic")
        }
    }
}
