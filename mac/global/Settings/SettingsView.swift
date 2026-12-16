import AppKit
import ServiceManagement
import SwiftUI

enum Pane:String,CaseIterable {
    case presets="我的轮盘", intents="意图库", packs="素材库"
    case general="通用", keys="快捷键", sound="外观与反馈", copying="复制与插件", privacy="隐私与存储", about="关于"
    static let settings:[Pane]=[.general,.keys,.copying,.privacy,.about]
    var title:String {
        switch self {
        case .presets: return L("我的轮盘","My wheels")
        case .intents: return L("意图库","Intents")
        case .packs: return L("素材库","Assets")
        case .general: return L("通用","General")
        case .keys: return L("快捷键","Shortcuts")
        case .sound: return L("外观与反馈","Appearance")
        case .copying: return L("复制与插件","Copy & Plugin")
        case .privacy: return L("隐私与存储","Privacy")
        case .about: return L("关于","About")
        }
    }
    var isSetting:Bool { Self.settings.contains(self) }
}

struct SettingsView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var bridge: Bridge
    let practice: ()->Void
    let records: ()->Void
    @ViewState private var login=false
    let page:Pane
    @ViewState private var removing:SignalStyle?
    @ViewState private var addedPack:String?
    @ViewState private var importing=false
    @ViewState private var pluginStatus=""
    @ViewState private var accessibility=AXIsProcessTrusted()
    private func block<Rows:View>(_ title:String,@ViewBuilder rows:()->Rows)->some View {
        VStack(alignment:.leading,spacing:9) {
            Text(title).font(.headline).padding(.leading,4)
            VStack(spacing:0) { rows() }.padding(.horizontal,15)
                .background(Color.secondary.opacity(0.055),in:RoundedRectangle(cornerRadius:12))
                .overlay(RoundedRectangle(cornerRadius:12).stroke(.secondary.opacity(0.14)))
        }
    }
    private func row<Control:View>(_ title:String,_ detail:String="",@ViewBuilder control:()->Control)->some View {
        HStack(spacing:12) {
            VStack(alignment:.leading,spacing:4) {
                Text(title)
                if !detail.isEmpty { Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true) }
            }
            Spacer()
            control().labelsHidden()
        }.padding(.vertical,12).frame(minHeight:52)
    }
    private func stylePicker(_ title:String,_ selection:Binding<SignalStyle>)->some View {
        Picker(title,selection:selection) {
            ForEach(prefs.styles,id:\.rawValue) { style in Text(style.displayName).tag(style) }
        }.labelsHidden().frame(width:185)
    }
    private var iconPicker:some View {
        block(L("程序坞图标","Dock icon")) {
            HStack(spacing:5) {
                ForEach(AppIcon.allCases,id:\.self) { icon in
                    let selected=prefs.appIcon==icon
                    Button { prefs.appIcon=icon } label:{
                        VStack(spacing:5) {
                            Image(nsImage:icon.image).resizable().frame(width:56,height:56)
                            Text(icon.title).font(.callout).lineLimit(1)
                            Text(icon == .classic ? L("原版","Original") : icon.rawValue).font(.caption).foregroundStyle(.secondary)
                        }.padding(.vertical,9).frame(maxWidth:.infinity)
                            .background(Color.accentColor.opacity(selected ? 0.09 : 0),in:RoundedRectangle(cornerRadius:10))
                            .overlay(RoundedRectangle(cornerRadius:10).stroke(Color.accentColor.opacity(selected ? 1 : 0),lineWidth:1.5))
                            .overlay(alignment:.topTrailing) {
                                if selected {
                                    Image(systemName:"checkmark.circle.fill").font(.system(size:14,weight:.semibold))
                                        .symbolRenderingMode(.palette).foregroundStyle(.white,Color.accentColor)
                                        .padding(5).accessibilityHidden(true)
                                }
                            }
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.padding(.vertical,12)
            Text(prefs.quiet ? L("已开启「仅保留菜单栏」，关闭后程序坞会显示所选图标。","Turn off Menu bar only to see the selected icon in the Dock.") : L("同步更改应用内图标。Finder 中的应用文件始终显示 F4 蓝莓。","Also changes the in-app icon. Finder always shows F4 Blueberry."))
                .font(.callout).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading).padding(.bottom,12)
        }
    }
    private var general:some View {
        Group {
            iconPicker
            block(L("语言","Language")) {
                row(L("界面语言","Interface language")) {
                    Picker(L("界面语言","Interface language"),selection:$prefs.interfaceLanguage) {
                        ForEach(Language.Interface.allCases,id:\.self) { Text($0.title).tag($0) }
                    }.frame(width:170)
                }
                Divider()
                row(L("AI 输出语言","AI output language"),
                    L("控制复制给 AI 的说明语言。保留原文、批注和自定义内容。","Choose the language of instructions copied for AI. Source text, notes and custom content stay unchanged.")) {
                    Picker(L("AI 输出语言","AI output language"),selection:$prefs.outputLanguage) {
                        ForEach(Language.Output.allCases,id:\.self) { Text($0.title).tag($0) }
                    }.frame(width:170)
                }
            }
            block(L("启动与窗口","Startup & windows")) {
                row(L("登录时启动 Huh?","Open Huh? at login")) {
                    Toggle(L("登录启动","Open at login"),isOn:Binding(get:{ login },set:{ value in
                        do {
                            if value { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            login=SMAppService.mainApp.status == .enabled
                            if value && !login { SMAppService.openSystemSettingsLoginItems() }
                        } catch { prefs.issue=error.localizedDescription }
                    })).onAppear { login=SMAppService.mainApp.status == .enabled }
                }
                Divider()
                row(L("仅保留菜单栏","Menu bar only"),L("隐藏程序坞图标，启动时不打开标注库。","Hide the Dock icon and keep the library closed at launch.")) { Toggle(L("仅菜单栏","Menu bar only"),isOn:$prefs.quiet) }
            }
            block(L("定格与标注","Freeze & mark")) {
                row(L("使用轮盘","Use wheel"),L("关闭后仍可选区和写文字。","You can still select areas and add notes when the wheel is off.")) { Toggle(L("使用轮盘","Use wheel"),isOn:$prefs.wheel) }
                Divider()
                row(L("短暂显示落点","Show pins briefly"),L("退出后显示标注图标 3 秒，滚动时收起。","Show marks for 3 seconds after saving. Scroll to hide them.")) { Toggle(L("显示落点","Show pins"),isOn:$prefs.pins) }
            }
        }
    }
    private func record(_ i:Int)->some View {
        Button(prefs.recording && prefs.keyIndex==i ? L("请按组合键…","Press keys…") : i==0 ? prefs.shortcut.name : prefs.finishKeys[i-1].name) {
            prefs.record(i)
        }.frame(minWidth:90).accessibilityLabel(i==0 ? L("录制定格快捷键","Record freeze shortcut") : L("录制","Record ")+Finish.allCases[i-1].title)
    }
    private var keys:some View {
        Group {
            block(L("全局","Global")) { row(L("定格屏幕","Freeze screen"),L("在其他应用中也可以使用。","Works across apps.")) { record(0) } }
            block(L("定格时","While frozen")) {
                ForEach([Finish.copy,.save],id:\.self) { action in
                    if action != .copy { Divider() }
                    row(action.title,action == .copy ? L("完成后复制到剪贴板。编辑框中的回车只确认这一条。","Finish and copy to the clipboard. Return in an editor confirms just that note.") : L("把整组保存在标注库。","Save the entire record to the library.")) {
                        record(action.rawValue+1)
                    }
                }
            }
            HStack {
                Text(prefs.recording ? L("按下新组合，Esc 取消。","Press a new shortcut. Esc cancels. ")+prefs.status : prefs.status).foregroundStyle(.secondary)
                Spacer()
                Button(L("恢复默认","Reset"),action:prefs.resetKeys)
            }
        }
    }
    private var audio:some View {
        Group {
            block(L("轮盘外观","Wheel appearance")) {
                row(L("定格外观","Wheel style"),L("对所有预设生效。练习时可按 C 或 D 临时切换。","Applies to all presets. Press C or D in practice to try both.")) {
                    Picker(L("定格外观","Wheel style"),selection:$prefs.wheelAppearance) {
                        ForEach(WheelAppearance.allCases,id:\.self) { look in Text(look.title).tag(look) }
                    }.pickerStyle(.segmented).frame(width:202)
                }
                Divider()
                row(L("轮盘大小","Wheel size"),L("适用于所有预设，定格时会根据屏幕大小自动适配。","Scales to your screen for all presets.")) {
                    WheelSizeControl(step:$prefs.wheelSizeStep).frame(width:248,height:48)
                }
                Divider()
                row(L("落点动效","Ping effects"),L("打 Ping 后显示涟漪、浮升或脉冲。关闭后仍保留编号与选框。","Show a ripple, rise or pulse. Numbers and outlines stay visible when off.")) {
                    Toggle(L("落点动效","Ping effects"),isOn:$prefs.effects)
                }
                Divider()
                row(L("动效方案","Effects"),L("动效跟随轮盘标签。可在素材包中逐个试看。","Effects follow each signal. Preview them in Assets.")) {
                    Button(L("打开素材库","Open Assets")) { prefs.pane = .packs }
                }
            }
            block(L("轮盘与原生图标","Wheel & native icons")) {
                row(L("原生图标","Native icons"),L("原生方案中符号的画法。素材包使用自带图标，不受影响。","Choose how native symbols are drawn. Packs use their own icons.")) {
                    Picker(L("原生图标","Native icons"),selection:$prefs.nativeGlyph) {
                        ForEach(NativeGlyph.allCases,id:\.self) { glyph in Text(glyph.title).tag(glyph) }
                    }.labelsHidden().pickerStyle(.segmented).frame(width:230)
                }
                Divider()
                row(L("轮盘动效","Wheel motion"),L("灵动时悬浮按钮依次弹出，玻璃圆盘回弹展开，选中的图标重新画出。","Lively animates each floating button, adds a bounce to the glass wheel and redraws the selected icon.")) {
                    Picker(L("轮盘动效","Wheel motion"),selection:$prefs.wheelMotion) {
                        ForEach(WheelMotion.allCases,id:\.self) { motion in Text(motion.title).tag(motion) }
                    }.labelsHidden().pickerStyle(.segmented).frame(width:150)
                }
            }
            block(L("提示音","Sounds")) {
                row(L("开启声音","Enable sound")) { Toggle(L("声音","Sound"),isOn:$prefs.audio) }
                Divider()
                row(L("默认音效","Default sound"),L("仅用于跟随全局声音的预设和标签。","For presets and signals that follow the global sound.")) { stylePicker(L("音效","Sound"),$prefs.audioStyle) }
                Divider()
                row(L("音量","Volume")) {
                    Slider(value:$prefs.volume,in:0...1).frame(width:190)
                    Text(prefs.volume,format:.percent.precision(.fractionLength(0))).monospacedDigit().frame(width:45)
                }
            }
            block(L("声音反馈","Sound feedback")) {
                row(L("切换方向","Switch direction")) { Button(L("试听","Play")) { prefs.tick() }.disabled(!prefs.audio) }
                Divider()
                row(L("打出信号","Ping")) { Button(L("试听","Play")) { prefs.playSignal(prefs.profile.firstSignal ?? "?") }.disabled(!prefs.audio) }
                Divider()
                row(L("外部素材","External assets"),prefs.audioPack?.location.directory.path ?? L("在素材库预览和导入声音，再选为默认音效。","Preview and import sounds in Assets before choosing a default.")) {
                    Button(L("打开素材库","Open Assets")) { prefs.pane = .packs }
                }
            }
        }
    }
    private var scope:some View {
        row(L("自动配图上限","Automatic image limit"),L("两种模式共用。应用窗口可包含被遮住的内容。若单窗截图不可用，只保留可见部分。无法确认归属时仅显示标注区域。","Applies to both modes. App window can include hidden content. If window capture fails, only visible areas are included. Unknown windows use marked areas only.")) {
            Picker(L("范围","Scope"),selection:$bridge.scope) { ForEach(Scope.allCases,id:\.self){ Text($0.title) } }.frame(width:148)
        }
    }
    private var copying:some View {
        Group {
            block(L("剪贴板","Clipboard")) {
                row(L("复制模式","Copy mode"),bridge.copyMode == .standard
                    ? L("复制结构化批注和所选标注图的本机路径。在目标软件中自行粘贴。","Copy structured notes and local paths to selected images. Paste them into another app.")
                    : L("复制本机引用。在已安装 Huh? 插件的 Codex 中自行粘贴。","Copy a local reference. Paste into Codex with the Huh? plugin installed.")) {
                    Picker(L("复制模式","Copy mode"),selection:$bridge.copyMode) {
                        Text(CopyMode.standard.title).tag(CopyMode.standard)
                        Text(CopyMode.plugin.title).tag(CopyMode.plugin)
                    }.frame(width:148)
                }
                Divider()
                scope
                Divider()
                row(L("原始来源","Original sources"),L("包括原件路径、网址、窗口标题和控件名称。与配图范围分开设置，不会遮盖截图中的内容。","Includes file paths, page URLs, window titles and control names. This does not redact images.")) {
                    Picker(L("来源分享","Share sources"),selection:$bridge.sourceSharing) {
                        ForEach(SourceSharing.allCases,id:\.self) { Text($0.title).tag($0) }
                    }.frame(width:148)
                }
                Divider()
                row(L("附上选区 OCR","Include selection OCR"),L("识别文字可能有误。关闭时仍可用 OCR 选取，自动配图优先保留画面。","Recognition may be inaccurate. Selection still works when off. Auto images preserve the marked area.")) {
                    Toggle(L("附上选区 OCR","Include selection OCR"),isOn:$bridge.includeOCR)
                }
            }
            block(L("Codex 插件","Codex plugin")) {
                row(L("本机插件","Local plugin"),L("安装后可粘贴引用码，让 Codex 读取这次标注。引用码 10 分钟后失效。","Install the plugin and paste a reference code to let Codex read this share. Codes expire in 10 minutes.")) {
                    Button(L("撤销引用","Revoke")) {
                        do { try PluginShare.local.revoke(); pluginStatus=L("当前没有可读取的引用。","No active reference.") }
                        catch { pluginStatus=error.localizedDescription }
                    }
                    Button(L("导出插件…","Export plugin…")) {
                        let panel=NSOpenPanel()
                        panel.canChooseDirectories=true; panel.canChooseFiles=false
                        panel.message=L("新建 Huh-Codex 文件夹，绑定当前应用位置。不会自动安装插件。","Create a Huh-Codex folder linked to the current app location. Install the plugin separately.")
                        guard panel.runModal() == .OK,let folder=panel.url,let exe=Bundle.main.executableURL else { return }
                        do {
                            let root=try PluginShare.exportPlugin(to:folder,executable:exe)
                            NSWorkspace.shared.activateFileViewerSelecting([root])
                            pluginStatus=L("已导出。请在终端进入 Huh-Codex，依次运行 codex plugin marketplace add . 和 codex plugin add huh@huh-local，然后重启 Codex。","Exported. In Terminal, enter the Huh-Codex folder, run “codex plugin marketplace add .” and then “codex plugin add huh@huh-local”. Restart Codex.")
                        } catch { pluginStatus=error.localizedDescription }
                    }
                }
                if !pluginStatus.isEmpty { Text(pluginStatus).textSelection(.enabled).foregroundStyle(.secondary) }
            }
        }
    }
    private var privacy:some View {
        Group {
            block(L("屏幕录制","Screen Recording")) {
                row(L("录屏权限","Capture access"),L("定格时截取当前屏幕。按窗口配图时，可能补截目标窗口被遮住或移出屏幕的部分。","Freezing captures the current display. Window images may include hidden or offscreen parts of the target window.")) {
                    if prefs.granted { Label(L("已授权","Allowed"),systemImage:"checkmark.circle.fill").foregroundStyle(.green) }
                    else { Button(L("申请授权","Request access"),action:prefs.permissions) }
                }
            }
            block(L("本机归档","Local storage")) {
                row(L("记录原始来源","Record original sources"),L("仅查询标注所在窗口，尽量保存文档路径、网址和控件线索。关闭不清除历史。分享在「复制与插件」设置。","Check only the marked window for a file, page or control. Turning this off keeps existing records. Manage sharing in Copy & Plugin.")) {
                    Toggle(L("记录原始来源","Record original sources"),isOn:$bridge.recordSources)
                }
                if bridge.recordSources {
                    Divider()
                    row(L("辅助功能","Accessibility"),L("可选。未授权时保留截图和可用的窗口信息。","Optional. Without it, screenshots and available window details still work.")) {
                        if accessibility { Label(L("已授权","Allowed"),systemImage:"checkmark.circle.fill").foregroundStyle(.green) }
                        else {
                            Button(L("申请授权","Request access")) {
                                let key=kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                                accessibility=AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
                            }
                        }
                    }.onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in
                        accessibility=AXIsProcessTrusted()
                    }
                }
                Divider()
                row(L("保存内容","Saved content")) { Text(L("整屏原图、标注及可选的窗口图","Full screenshots, notes and optional window images")).foregroundStyle(.secondary) }
                Divider()
                row(L("记录位置","Record folder")) { Button(L("在 Finder 显示","Show in Finder"),action:records) }
            }
        }
    }
    private var packages:some View {
        VStack(alignment:.leading,spacing:20) {
            Text(L("轮盘仅用于当前预设「","The wheel applies to “")+prefs.library.current.displayName+L("」。默认音效供未单独指定声音的预设和标签使用。","” only. Default sounds apply to presets and signals without a custom sound.")).foregroundStyle(.secondary)
            if let id=addedPack,let pack=prefs.packs[id] {
                Label(L("已加入「","Added “")+pack.style.displayName+L("」。可在下方试听、试看或应用。","”. Preview or apply below."),systemImage:"checkmark.circle").foregroundStyle(.secondary)
            }
            ForEach(prefs.unavailablePacks.keys.sorted(),id:\.self) { id in
                row((id=="league" ? L("八向素材包","Eight-way pack") : id)+L(" · 连接已断开"," · Disconnected"),prefs.unavailablePacks[id] ?? "") {
                    Button(L("重新连接…","Reconnect…")) { prefs.chooseAssets(reconnecting:id) }
                }
                Divider()
            }
            ForEach(prefs.styles.sorted { $0.rawValue == addedPack && $1.rawValue != addedPack },id:\.rawValue) { style in
                PackagePanel(prefs:prefs,style:style,pack:prefs.packs[style.rawValue],remove:{ removing=style })
                    .id(prefs.packs[style.rawValue].map(ObjectIdentifier.init))
            }
        }.alert(L("移除素材包连接？","Disconnect this pack?"),isPresented:Binding(get:{ removing != nil },set:{ if !$0 { removing=nil } }),presenting:removing) { style in
            Button(L("移除连接","Disconnect"),role:.destructive) { prefs.disconnect(style.rawValue) }
            Button(L("取消","Cancel"),role:.cancel) {}
        } message:{ style in
            Text(L("保留「\(style.displayName)」的文件和自定义布局。正在使用的轮盘或声音将回到原生方案。","Files and layouts for “\(style.displayName)” are kept. Active wheels and sounds revert to native defaults."))
        }
    }
    @ViewBuilder private var content:some View {
        switch page {
        case .general: general
        case .keys: keys
        case .presets: PresetGallery(prefs:prefs)
        case .intents: IntentManager(prefs:prefs).id(prefs.wheelStyle.rawValue)
        case .packs: packages
        case .sound: audio
        case .copying: copying
        case .privacy: privacy
        case .about:
            VStack(spacing:12) {
                Image(nsImage:prefs.appIcon.image).resizable().frame(width:92,height:92)
                Text("Huh? for macOS").font(.title.bold())
                Text("Point. Ping. Ask.").font(.system(size:18,weight:.semibold,design:.rounded))
                Text(L("指到哪里，问到哪里。","Point anywhere. Ask anything."))
                Text(["CFBundleShortVersionString","HuhBuildUTC"].compactMap { Bundle.main.infoDictionary?[$0] as? String }.joined(separator:L(" · 构建 "," · Build "))).foregroundStyle(.secondary)
                Button(L("练习定格","Practice"),action:practice)
            }.frame(maxWidth:.infinity).padding(.top,70)
        }
    }
    var body:some View {
        let columnWidth:CGFloat = page == .presets ? 800 : 760
        VStack(spacing:0) {
            HStack {
                Text(page.isSetting ? L("设置","Settings") : page.title).font(.system(size:23,weight:.bold))
                Spacer()
                if page.isSetting {
                    Picker(L("设置","Settings"),selection:Binding(get:{ page },set:{ prefs.pane=$0 })) {
                        ForEach(Pane.settings,id:\.self) { tab in Text(tab.title).tag(tab) }
                    }.pickerStyle(.segmented).labelsHidden().frame(width:446)
                } else if page == .packs {
                    PackLibraryActions(prefs:prefs) { addedPack=$0 }
                } else if page == .presets {
                    Button(L("导入…","Import…")) { importing=true }.controlSize(.large)
                        .accessibilityIdentifier("preset-import")
                    Button(L("试用当前预设","Try preset"),action:practice).controlSize(.large)
                        .help(L("用示例画面练习当前预设，包括纯文字标注","Practice the active preset on a sample screen, including text-only notes"))
                    Button { prefs.editingPreset=prefs.library.current.duplicate() } label:{
                        Label(L("新建预设…","New preset…"),systemImage:"plus")
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                }
            }.frame(maxWidth:columnWidth).padding(.horizontal,22).frame(height:70)
            ScrollView {
                VStack(alignment:.leading,spacing:22) {
                    if !prefs.issue.isEmpty {
                        HStack { Text(prefs.issue).foregroundStyle(.orange); Spacer(); Button(L("关闭","Close")){ prefs.issue="" } }
                    }
                    if page == .packs || page == .sound,!prefs.packError.isEmpty {
                        HStack {
                            Text(prefs.packError).foregroundStyle(.orange)
                            Spacer()
                            Button(L("关闭","Close")) { prefs.packError="" }
                        }
                    }
                    if page == .sound,let id=prefs.missingAudioID {
                        row(L("音效素材已断开，暂用系统提示音。","Sound pack disconnected. Using system sounds.")) {
                            Button(L("重新连接…","Reconnect…")) { prefs.chooseAssets(reconnecting:id) }
                        }
                    }
                    content
                }.frame(maxWidth:columnWidth,alignment:.leading).frame(maxWidth:.infinity)
                    .padding(.horizontal,22).padding(.top,10).padding(.bottom,24)
            }.id(page)
        }.frame(maxWidth:.infinity,maxHeight:.infinity).toggleStyle(.switch)
        .sheet(isPresented:$importing) { PresetImportSheet(prefs:prefs) }
    }
}
