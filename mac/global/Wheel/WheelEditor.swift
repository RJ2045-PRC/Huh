import SwiftUI

// Command Line Tools ship the State property wrapper without the SwiftUI macro plugin.
typealias ViewState<Value> = SwiftUI.State<Value>

struct SignalIcon: View {
    let signal: String
    let pack: SignalPack?
    var side: CGFloat = 30
    var glyph=NativeGlyph.stored()
    var body: some View {
        Group {
            if let icon=pack?.icons[signal] {
                Image(nsImage:icon).resizable().scaledToFit()
            } else if signal.isEmpty {
                Image(systemName:"circle.dashed").foregroundStyle(.white.opacity(0.32))
            } else if pack == nil,glyph != .classic,GlyphShape.all[signal] != nil {
                Canvas { context,size in
                    context.withCGContext { cg in
                        glyph.draw(signal,in:CGRect(origin:.zero,size:size).insetBy(dx:size.width*0.06,dy:size.height*0.06),
                                   color:.white,context:cg)
                    }
                }
            } else {
                Text(String((pack?.style.labels[signal] ?? signal).prefix(2))).font(.system(size:side*(pack == nil ? 0.8 : 0.43),weight:.bold)).foregroundStyle(Color.white)
            }
        }.frame(width:side,height:side)
    }
}

private enum WheelField:String,CaseIterable {
    case icon="图标", sound="音效", intent="意图", effect="动效"
    var title:String {
        switch self {
        case .icon: return L("图标","Icon")
        case .sound: return L("音效","Sound")
        case .intent: return L("意图","Intent")
        case .effect: return L("动效","Effect")
        }
    }
    var symbol:String {
        switch self {
        case .icon: return "photo"
        case .sound: return "speaker.wave.2"
        case .intent: return "text.bubble"
        case .effect: return "dot.radiowaves.left.and.right"
        }
    }
}

struct WheelEditor:View {
    @ObservedObject var prefs:Preferences
    @Binding var preset:WorkPreset
    @Binding var selected:String
    var audition:((SignalAsset)->Void)?=nil
    @ViewState private var previous:WorkPreset?
    @ViewState private var field=WheelField.icon
    @ViewState private var source=""
    @ViewState private var drag:Drag?
    @ViewState private var sequence=0
    @ViewState private var editing:SignalIntent?
    @ViewState private var trial=false
    @ViewState private var previewOnly=false

    private struct Drag {
        let id:String
        let asset:SignalAsset?
        let point:CGPoint
    }
    private var style:SignalStyle { prefs.style(for:preset) }
    private var profile:WheelProfile { preset.profile(style) }
    private var position:Int? { profile.order.firstIndex(of:selected) }
    private var current:SignalAsset { profile.mix.icons[selected] ?? profile.defaultAsset(selected) }
    private var available:Bool { style.rawValue==preset.styleID }
    private var muted:Bool { !prefs.audio || preset.soundBank==WorkPreset.mute }
    private var bankLabel:String {
        guard let id=preset.soundBank else { return L("跟随全局","Global") }
        return id==WorkPreset.mute ? L("本预设静音","Mute preset") : prefs.styles.first { $0.rawValue==id }?.displayName ?? L("素材未连接","Disconnected")
    }
    private func assetTitle(_ asset:SignalAsset)->String {
        if asset.packID=="native" { return Preferences.tones[asset.signal] ?? SignalIntent.standard(asset.signal).displayName }
        return prefs.packs[asset.packID]?.style.labels[asset.signal] ?? L("素材未连接","Disconnected")
    }
    private func auditionSignal(_ key:String,wheel:WheelProfile) {
        if let asset=prefs.soundChoice(key,profile:wheel,bank:preset.soundBank) {
            if let audition { audition(asset) } else { prefs.play(asset.signal,bank:prefs.packs[asset.packID]) }
        }
    }
    private func update(select key:String?=nil,play:Bool=false,_ change:(inout WheelProfile)->Void) {
        var next=profile
        change(&next)
        guard next.isValid(for:style) else { return }
        if next != profile {
            previous=preset
            preset.profiles[style.rawValue]=next
        }
        let target=key ?? selected
        selected=next.catalog.contains(target) ? target : next.firstSignal ?? style.question
        if play {
            sequence += 1
            auditionSignal(selected,wheel:next)
        } else { sequence=0 }
    }
    private func useStyle(_ base:SignalStyle,whole:Bool) {
        previous=preset
        preset.styleID=base.rawValue
        if whole {
            preset.profiles[base.rawValue]=WheelProfile(base)
            preset.soundBank=base.rawValue
        }
        selected=preset.profile(base).firstSignal ?? base.question
        source=base.rawValue
        sequence=0
    }
    private func applyIcons(_ base:SignalStyle) {
        update { next in
            let options=base.catalog.filter { base == .native || prefs.packs[base.rawValue]?.icons[$0] != nil }
            guard !options.isEmpty else { return }
            for (i,key) in next.order.enumerated() where !key.isEmpty {
                let index=options.count>=8 && base.slots.count==8 && next.order.count==4 ? i*2 : i
                let asset=SignalAsset(packID:base.rawValue,signal:options[index%options.count])
                next.mix.icons[key]=asset==next.defaultAsset(key) ? nil : asset
            }
        }
        source=base.rawValue
    }
    private func chooseBank(_ id:String?) {
        if preset.soundBank != id { previous=preset; preset.soundBank=id }
    }
    private var toolbar:some View {
        HStack(spacing:10) {
            Picker(L("方向数","Directions"),selection:Binding(get:{profile.order.count},set:{ n in update { $0.resize(n) } })) {
                Text(L("四向","4-way")).tag(4)
                Text(L("八向","8-way")).tag(8)
            }.labelsHidden().pickerStyle(.segmented).frame(width:Language.ui == .english ? 132 : 102).disabled(!available)
            Menu(L("套用方案…","Apply…")) {
                Section(L("切换布局 · 保留各自配置","Switch layout · Keep settings")) {
                    ForEach(prefs.styles,id:\.rawValue) { base in
                        Button { useStyle(base,whole:false) } label:{
                            if base==style && available { Label(base.displayName,systemImage:"checkmark") } else { Text(base.displayName) }
                        }
                    }
                }
                Menu(L("套用整包 · 重置该布局","Use full pack · Reset layout")) {
                    ForEach(prefs.styles,id:\.rawValue) { base in Button(base.displayName) { useStyle(base,whole:true) } }
                }
                Menu(L("仅替换图标","Replace icons only")) {
                    ForEach(prefs.styles,id:\.rawValue) { base in
                        Button(base.displayName) { applyIcons(base) }.disabled(base != .native && prefs.packs[base.rawValue]?.icons.isEmpty != false)
                    }
                }.disabled(!available)
            }.fixedSize()
            Spacer()
            Text(muted ? L("已静音","Muted") : L("预设音效","Preset sound")).foregroundStyle(.secondary)
            Menu {
                Button(L("跟随全局","Global")) { chooseBank(nil) }
                ForEach(prefs.styles,id:\.rawValue) { base in Button(base.displayName) { chooseBank(base.rawValue) } }
                Button(L("本预设静音","Mute preset")) { chooseBank(WorkPreset.mute) }
            } label:{ Text(bankLabel).lineLimit(1) }.frame(width:121)
            Button {
                trial.toggle()
                if trial { update(select:position == nil ? profile.firstSignal : selected,play:true) { _ in } }
            } label:{ Label(trial ? L("结束","Stop") : L("试用","Try"),systemImage:trial ? "stop.fill" : "play.fill") }
                .disabled(!available || profile.active.isEmpty)
        }.frame(height:30)
    }
    private func offset(_ i:Int)->CGSize {
        let angle=Double(i)*2 * .pi / Double(profile.order.count)
        return CGSize(width:sin(angle)*91,height:-cos(angle)*91)
    }
    private func destination(_ point:CGPoint)->Int? {
        profile.order.indices.first {
            let d=offset($0)
            return hypot(point.x-128-d.width,point.y-128-d.height)<=34
        }
    }
    private func removing(_ point:CGPoint)->Bool { hypot(point.x-128,point.y-128)>135 }
    private func replaceIcon(_ asset:SignalAsset,at index:Int?,play:Bool) {
        var key=index.map { profile.order[$0] } ?? selected
        if key.isEmpty { key=profile.catalog.first { !profile.active.contains($0) } ?? "" }
        guard !key.isEmpty else { return }
        update(select:key,play:play) { wheel in
            if let index,wheel.order[index].isEmpty { wheel.place(key,at:index,style:style) }
            wheel.mix.icons[key]=asset==wheel.defaultAsset(key) ? nil : asset
        }
    }
    private func gesture(_ id:String,asset:SignalAsset?=nil)->some Gesture {
        DragGesture(minimumDistance:5,coordinateSpace:.named("wheelBoard"))
            .onChanged { value in
                guard !id.isEmpty,!trial else { return }
                sequence=0
                drag=Drag(id:id,asset:asset,point:value.location)
            }
            .onEnded { value in
                drag=nil
                guard !id.isEmpty,!trial else { return }
                if let target=destination(value.location) {
                    if let asset,asset.packID != style.rawValue { replaceIcon(asset,at:target,play:false) }
                    else { update(select:id) { $0.place(id,at:target,style:style) } }
                } else if asset==nil && removing(value.location) {
                    update(select:id) { $0.remove(id) }
                }
            }
    }
    private var feedback:String {
        if let drag {
            if let i=destination(drag.point) {
                if let asset=drag.asset,asset.packID != style.rawValue { return L("替换图标","Replace icon") }
                if profile.order[i]==drag.id { return L("保持原位","Keep") }
                if profile.order[i].isEmpty { return L("放入","Place ")+profile.directions[i]+L("方","") }
                return profile.order.contains(drag.id) ? L("交换位置","Swap") : L("替换信号","Replace")
            }
            return drag.asset==nil && removing(drag.point) ? L("松开移除","Drop to remove") : L("拖到方向上","Drag to slot")
        }
        return position.map { profile.directions[$0] } ?? L("未放入","Unused")
    }
    private func icon(_ id:String,side:CGFloat)->some View {
        let image=profile.icon(id,packs:prefs.packs)
        return SignalIcon(signal:image.signal,pack:image.pack,side:side,glyph:prefs.nativeGlyph)
    }
    private func slot(_ i:Int)->some View {
        let id=profile.order[i]
        let target=drag.map { destination($0.point)==i } ?? false
        let chosen=drag==nil && id==selected
        return Button {
            if id.isEmpty {
                if !trial { update { $0.place(selected,at:i,style:style) } }
            } else { update(select:id,play:trial) { _ in } }
        } label:{
            icon(id,side:30).frame(width:53,height:53)
                .background(Circle().fill(.white.opacity(chosen || target ? 0.2 : 0.08)))
                .overlay(Circle().stroke(target ? Color.cyan : chosen ? .yellow : .white.opacity(0.15),lineWidth:target || chosen ? 2 : 1))
                .contentShape(Circle())
        }.buttonStyle(.plain).accessibilityLabel(profile.directions[i]+" · "+(id.isEmpty ? L("空位","Empty") : profile.intent(id).displayName))
            .help(id.isEmpty ? L("放入选中信号","Place selected signal") : L("选择方向，拖动换位，拖出轮盘移除","Select a direction. Drag to swap, or drag outside to remove."))
            .simultaneousGesture(gesture(id)).offset(offset(i))
    }
    private var preview:some View {
        let image=profile.icon(selected,packs:prefs.packs)
        return ZStack {
            Circle().fill(RadialGradient(colors:[Color(red:0.18,green:0.27,blue:0.41),Color(red:0.045,green:0.09,blue:0.16)],center:.center,startRadius:0,endRadius:134))
            Circle().strokeBorder(.white.opacity(0.18))
            ForEach(0..<48,id:\.self) { i in
                Rectangle().fill(.white.opacity(i%6==0 ? 0.44 : 0.16))
                    .frame(width:1,height:i%6==0 ? 7 : 3).offset(y:-64).rotationEffect(.degrees(Double(i)*7.5))
            }
            Circle().stroke(.white.opacity(0.18)).frame(width:116,height:116)
            VStack(spacing:4) {
                Text(feedback).foregroundStyle(.white.opacity(0.72))
                Text(profile.intent(selected).displayName).foregroundStyle(.white).font(.headline)
                    .lineLimit(1).minimumScaleFactor(0.75).frame(width:104)
            }
            if sequence>0,drag==nil,let effect=profile.effect(selected,packs:prefs.packs) {
                PingPreview(signal:image.signal,pack:image.pack,sequence:sequence,glyph:prefs.nativeGlyph,effect:effect)
                    .frame(width:120,height:120).allowsHitTesting(false)
            }
            ForEach(profile.order.indices,id:\.self) { slot($0) }
        }.frame(width:256,height:256)
    }
    private var soundName:String {
        switch profile.mix.sounds[selected] {
        case nil: return L("跟随预设","Preset")
        case .original: return L("图标原声","Original")
        case .muted: return L("静音","Mute")
        case .asset(let asset): return detail(asset)
        }
    }
    private func detail(_ asset:SignalAsset)->String {
        guard let pack=prefs.packs[asset.packID] else { return assetTitle(asset) }
        return pack.style.displayName+" · "+assetTitle(asset)
    }
    private func title(_ item:WheelField)->String {
        switch item {
        case .icon: return detail(current)
        case .sound: return soundName
        case .effect: return profile.mix.effects[selected]?.title ?? L("跟随图标","Icon")
        case .intent: return profile.intent(selected).displayName
        }
    }
    private func property(_ item:WheelField)->some View {
        Button { field=item } label:{
            HStack(spacing:9) {
                Image(systemName:item.symbol).frame(width:18)
                Text(item.title)
                Spacer()
                if item == .icon {
                    icon(selected,side:16).padding(3).background(Color(red:0.1,green:0.18,blue:0.29),in:Circle())
                }
                Text(title(item)).foregroundStyle(Color.primary).lineLimit(1).truncationMode(.middle).help(title(item))
                Image(systemName:"chevron.right").font(.caption)
            }.foregroundStyle(field==item ? Color.accentColor : .primary)
                .padding(.horizontal,12).frame(height:40).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private var inspector:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                if let position {
                    Image(systemName:"arrow.up").rotationEffect(.degrees(360*Double(position)/Double(profile.order.count)))
                }
                Text(position.map { profile.directions[$0] } ?? L("未放入","Unused")).font(.headline)
                Spacer()
                Menu(L("移动到…","Move to…")) {
                    ForEach(profile.order.indices,id:\.self) { i in
                        Button(profile.directions[i]) { update { $0.place(selected,at:i,style:style) } }
                    }
                    Divider()
                    Button(L("逆时针移动一格","Move counterclockwise")) { rotate(-1) }.disabled(position==nil)
                    Button(L("顺时针移动一格","Move clockwise")) { rotate(1) }.disabled(position==nil)
                }.fixedSize()
                Button(L("移出轮盘","Remove")) { update { $0.remove(selected) } }.disabled(position==nil)
            }
            VStack(spacing:0) {
                ForEach(WheelField.allCases,id:\.self) { item in
                    if item != .icon { Divider().padding(.horizontal,10) }
                    property(item)
                }
            }.background(.quaternary.opacity(0.4),in:RoundedRectangle(cornerRadius:11))
                .overlay(RoundedRectangle(cornerRadius:11).stroke(.secondary.opacity(0.18)))
            HStack {
                Button {
                    if let previous {
                        preset.profiles=previous.profiles
                        preset.soundBank=previous.soundBank
                        preset.styleID=previous.styleID
                        selected=profile.firstSignal ?? style.question
                        source=""
                        self.previous=nil
                        sequence=0
                    }
                } label:{ Label(L("撤销","Undo"),systemImage:"arrow.uturn.backward") }.disabled(previous==nil)
                Spacer()
                Button(L("重置本方案","Reset layout")) { update(select:style.question) { $0=WheelProfile(style) } }
                Button(L("顺时针换位","Rotate right")) { rotate(1) }.disabled(position==nil)
            }.buttonStyle(.link).font(.callout)
        }
    }
    private func rotate(_ step:Int) {
        if let i=position { update { wheel in wheel.move(selected,to:(i+step+wheel.order.count)%wheel.order.count) } }
    }
    private func tile<Content:View>(_ name:String,chosen:Bool,action:@escaping ()->Void,@ViewBuilder content:()->Content)->some View {
        Button(action:action) {
            VStack(spacing:3) {
                content().frame(height:26)
                Text(name).font(.system(size:11,weight:.medium)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
            }.frame(width:69,height:55)
                .foregroundStyle(.white)
                .background(.white.opacity(chosen ? 0.15 : 0.055),in:RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(chosen ? Color(red:0.36,green:0.68,blue:1) : .clear,lineWidth:2))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(name).accessibilityLabel(field.title+" · "+name)
    }
    private var assets:[SignalAsset] {
        let bases=prefs.styles
        func list(_ base:SignalStyle)->[SignalAsset] {
            if field == .sound && base == .native {
                return ["Pop","Tink","Glass"].map { SignalAsset(packID:"native",signal:$0) }
            }
            return base.catalog.filter { key in
                guard let pack=prefs.packs[base.rawValue] else { return true }
                return field == .icon ? pack.icons[key] != nil : pack.sound(for:key) != nil
            }.map { SignalAsset(packID:base.rawValue,signal:$0) }
        }
        if let base=bases.first(where:{ $0.rawValue==source }) { return list(base) }
        let primary=list(style)
        let secondary=bases.filter { $0 != style }.flatMap { base -> [SignalAsset] in
            let all=list(base)
            return all.filter { $0.signal==base.question } + all.filter { $0.signal != base.question }
        }
        var result=Array(primary.prefix(4))
        let capacity=field == .sound ? 5 : 8
        result+=secondary.prefix(capacity-result.count)
        result+=primary.dropFirst(4).prefix(capacity-result.count)
        return result
    }
    private func glyphTile(_ asset:SignalAsset)->some View {
        let base=prefs.packs[asset.packID]
        return tile(assetTitle(asset),chosen:asset==current,action:{
            if previewOnly && asset.packID==style.rawValue {
                update(select:asset.signal,play:true) { _ in }
            } else { replaceIcon(asset,at:position,play:true) }
        }) {
            SignalIcon(signal:asset.signal,pack:base,side:25,glyph:prefs.nativeGlyph)
        }.highPriorityGesture(gesture(asset.signal,asset:asset))
            .help((base?.style.displayName ?? L("Huh? 原生","Huh? Native"))+" · "+assetTitle(asset))
    }
    private func soundTile(_ name:String,_ choice:WheelSound?,symbol:String="waveform")->some View {
        tile(name,chosen:profile.mix.sounds[selected]==choice,action:{
            update(play:true) { $0.mix.sounds[selected]=choice }
        }) { Image(systemName:symbol).font(.title3) }
    }
    @ViewBuilder private var options:some View {
        switch field {
        case .icon:
            ForEach(assets,id:\.self) { asset in glyphTile(asset) }
        case .sound:
            soundTile(L("跟随预设","Preset"),nil,symbol:"speaker.wave.2")
            soundTile(L("图标原声","Original"),.original,symbol:"music.note")
            soundTile(L("静音","Mute"),.muted,symbol:"speaker.slash")
            ForEach(assets,id:\.self) { asset in
                soundTile(assetTitle(asset),.asset(asset))
                    .help((prefs.packs[asset.packID]?.style.displayName ?? L("Huh? 原生","Huh? Native"))+" · "+assetTitle(asset))
            }
        case .intent:
            tile(L("独立说明","Custom"),chosen:profile.intent(selected).templateID==nil,action:{
                var intent=profile.intent(selected)
                intent.templateID=nil
                editing=intent
            }) { Image(systemName:"text.alignleft") }
            tile(L("恢复默认","Reset"),chosen:false,action:{ update { $0.set(profile.standard(selected),for:selected) } }) {
                Image(systemName:"arrow.counterclockwise")
            }
            ForEach(prefs.templates) { template in
                tile(template.value.displayName,chosen:profile.intent(selected).templateID==template.id,action:{
                    update { $0.set(template.bound,for:selected) }
                }) { Image(systemName:"text.bubble") }.help(template.value.displayInstruction)
            }
        case .effect:
            tile(L("跟随图标","Icon"),chosen:profile.mix.effects[selected]==nil,action:{
                update(play:true) { $0.mix.effects[selected]=nil }
            }) { Image(systemName:"photo") }
            ForEach(WheelEffect.allCases,id:\.self) { effect in
                tile(effect.title,chosen:profile.mix.effects[selected]==effect,action:{
                    update(play:true) { $0.mix.effects[selected]=effect }
                }) { Image(systemName:effect == .off ? "circle.slash" : effect == .rise ? "arrow.up" : effect == .pulse ? "waveform.path.ecg" : "circle.circle") }
            }
        }
    }
    private var shelf:some View {
        VStack(spacing:8) {
            HStack {
                Picker(L("素材类型","Asset type"),selection:$field) {
                    ForEach(WheelField.allCases,id:\.self) { item in Text(item.title).tag(item) }
                }.labelsHidden().pickerStyle(.segmented).frame(width:226)
                Spacer()
                if field == .icon {
                    Toggle(L("浏览原信号","Browse originals"),isOn:$previewOnly)
                        .help(L("点击只选中并试听原信号，可从备选信号拖入轮盘","Click to preview an original signal. Drag it onto the wheel to use it."))
                        .onChange(of:previewOnly) { source=previewOnly ? style.rawValue : "" }
                }
                if field == .icon || field == .sound {
                    Picker(L("素材来源","Source"),selection:$source) {
                        Text(L("常用素材","Common")).tag("")
                        ForEach(prefs.styles,id:\.rawValue) { base in Text(base.displayName).tag(base.rawValue) }
                    }.labelsHidden().frame(width:138).disabled(previewOnly && field == .icon)
                } else {
                    Text(field == .intent ? L("选择模板或编辑独立说明","Select a template or edit a custom intent") : L("点击试看落点动效","Click to preview effects")).foregroundStyle(.secondary)
                }
            }.frame(height:26)
            LazyVGrid(columns:Array(repeating:GridItem(.fixed(69),spacing:6),count:8),spacing:6) {
                options
            // An icon and a sound may share an asset ID but have distinct actions.
            }.id(field).id(source).padding(9).frame(width:612)
                .background(Color(red:0.07,green:0.13,blue:0.22),in:RoundedRectangle(cornerRadius:12))
        }
    }
    var body:some View {
        VStack(spacing:10) {
            toolbar
            VStack(spacing:10) {
                HStack(spacing:30) {
                    preview
                    inspector.disabled(trial)
                }.frame(width:612)
                Divider()
                if trial {
                    Label(L("点选轮盘上的方向试听和试看","Click a direction to preview the sound and effect"),systemImage:"hand.tap").frame(height:107)
                } else { shelf }
            }.coordinateSpace(name:"wheelBoard")
                .overlay(alignment:.topLeading) {
                    if let drag {
                        Group {
                            if let asset=drag.asset {
                                SignalIcon(signal:asset.signal,pack:prefs.packs[asset.packID],side:32,glyph:prefs.nativeGlyph)
                            } else { icon(drag.id,side:32) }
                        }.padding(9).background(.black.opacity(0.84),in:Circle()).shadow(radius:5)
                            .position(drag.point).allowsHitTesting(false)
                    }
                }.disabled(!available)
        }.frame(width:612)
        .onChange(of:field) { previewOnly=false; source="" }
        .popover(isPresented:Binding(get:{editing != nil},set:{if !$0 { editing=nil }})) {
            if let editing {
                IndependentIntent(intent:editing.editableCopy) { value in
                    update { $0.set(value == editing.editableCopy ? editing : value,for:selected) }
                    self.editing=nil
                }
            }
        }
    }
}

private struct IndependentIntent:View {
    @ViewState var intent:SignalIntent
    let save:(SignalIntent)->Void
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Text(L("独立说明","Custom")).font(.headline)
            TextField(L("信号名称，最多 \(SignalIntent.nameLimit) 个字","Name, up to \(SignalIntent.nameLimit) characters"),text:$intent.name)
            Text(L("意图说明 · \(intent.instruction.count) / 500","Instructions · \(intent.instruction.count) / 500")).foregroundStyle(.secondary)
            TextEditor(text:$intent.instruction).frame(height:96)
            HStack {
                Spacer()
                Button(L("取消","Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("完成","Done")) { save(intent) }.disabled(!intent.valid).keyboardShortcut(.defaultAction)
            }
        }.padding(16).frame(width:350)
    }
}
