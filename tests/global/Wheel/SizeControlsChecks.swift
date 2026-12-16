import AppKit

func checkSizeControls() {
    let suite="huh.wheel-size."+UUID().uuidString
    let store=UserDefaults(suiteName:suite)!
    defer { store.removePersistentDomain(forName:suite) }
    let prefs=Preferences(defaults:store,legacyAssets:nil)
    precondition(prefs.wheelSizeStep==4 && store.object(forKey:"wheelSizeStep")==nil)

    let control=WheelSizeSlider()
    control.frame=NSRect(x:0,y:0,width:248,height:48)
    control.needsLayout=true
    control.layoutSubtreeIfNeeded()
    control.step=prefs.wheelSizeStep
    control.onChange={ prefs.wheelSizeStep=$0 }
    let slider=control.subviews.compactMap { $0 as? NSSlider }.first!
    let labels=control.subviews.compactMap { $0 as? NSButton }
    precondition(slider.numberOfTickMarks==9 && slider.allowsTickMarkValuesOnly)
    precondition((0...8).allSatisfy { slider.tickMarkValue(at:$0)==Double($0) })
    precondition(labels.map(\.tag)==[0,4,8] && labels.map(\.title)==["较小","适中（默认）","较大"])
    for label in labels {
        let tickCenter=slider.frame.minX+slider.rectOfTickMark(at:label.tag).midX
        precondition(abs(label.frame.midX-tickCenter)<0.5 && control.bounds.contains(label.frame))
        label.performClick(nil)
        precondition(control.step==label.tag && prefs.wheelSizeStep==label.tag)
    }
    func pressArrow(_ key:Int,code:UInt16) {
        let character=String(UnicodeScalar(key)!)
        let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:0,
            context:nil,characters:character,charactersIgnoringModifiers:character,isARepeat:false,keyCode:code)!
        slider.keyDown(with:event)
    }
    precondition(slider.acceptsFirstResponder)
    pressArrow(NSRightArrowFunctionKey,code:124)
    precondition(prefs.wheelSizeStep==8)
    pressArrow(NSLeftArrowFunctionKey,code:123)
    precondition(prefs.wheelSizeStep==7)

    let anotherPreset=prefs.library.items.first { $0.id != prefs.library.active }!
    prefs.library.select(anotherPreset.id)
    precondition(prefs.wheelSizeStep==7)
    precondition(Preferences(defaults:store,legacyAssets:nil).wheelSizeStep==7)

    prefs.wheelSizeStep = -1
    precondition(prefs.wheelSizeStep==4 && store.integer(forKey:"wheelSizeStep")==4)
    for invalid:Any in [-1,9,2.5,"6",true] {
        store.set(invalid,forKey:"wheelSizeStep")
        precondition(Preferences(defaults:store,legacyAssets:nil).wheelSizeStep==4)
    }
    print("Wheel size controls: nine ticks, matching clickable labels, arrow keys, persistence and preset independence OK")
}
