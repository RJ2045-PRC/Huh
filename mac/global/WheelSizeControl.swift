import AppKit
import SwiftUI

struct WheelSizeControl:NSViewRepresentable {
    @Binding var step:Int

    func makeNSView(context:Context)->WheelSizeSlider { WheelSizeSlider() }
    func updateNSView(_ view:WheelSizeSlider,context:Context) {
        view.step=step
        view.onChange={ step=$0 }
    }
}

final class WheelSizeSlider:NSView {
    private let slider=StepSlider(value:Double(Preferences.defaultWheelSizeStep),
        minValue:Double(Preferences.wheelSizeSteps.lowerBound),maxValue:Double(Preferences.wheelSizeSteps.upperBound),
        target:nil,action:nil)
    private let labels:[NSButton]
    var onChange:(Int)->Void={ _ in }
    var step:Int {
        get { slider.integerValue }
        set { if slider.integerValue != newValue { slider.integerValue=newValue } }
    }

    init() {
        labels=[(Preferences.wheelSizeSteps.lowerBound,L("较小","Small")),
                (Preferences.defaultWheelSizeStep,L("适中（默认）","Medium (default)")),
                (Preferences.wheelSizeSteps.upperBound,L("较大","Large"))].map { step,title in
            let button=NSButton(title:title,target:nil,action:nil)
            button.tag=step
            button.isBordered=false
            button.font = .systemFont(ofSize:NSFont.smallSystemFontSize)
            return button
        }
        super.init(frame:.zero)
        slider.numberOfTickMarks=Preferences.wheelSizeSteps.count
        slider.allowsTickMarkValuesOnly=true
        slider.setAccessibilityLabel(L("轮盘大小","Wheel size"))
        slider.setAccessibilityIdentifier("wheel-size-slider")
        slider.target=self
        slider.action=#selector(sliderChanged(_:))
        addSubview(slider)
        for label in labels {
            label.target=self
            label.action=#selector(labelClicked(_:))
            addSubview(label)
        }
    }

    required init?(coder:NSCoder) { nil }

    override func layout() {
        super.layout()
        let inset=max(labels[0].fittingSize.width,labels[2].fittingSize.width)/2+2
        slider.frame=NSRect(x:inset,y:24,width:max(1,bounds.width-2*inset),height:24)
        for label in labels {
            let tick=slider.rectOfTickMark(at:label.tag-Preferences.wheelSizeSteps.lowerBound)
            let width=label.fittingSize.width
            label.frame=NSRect(x:slider.frame.minX+tick.midX-width/2,y:0,width:width,height:24)
        }
    }

    @objc private func sliderChanged(_ sender:NSSlider) { onChange(sender.integerValue) }
    @objc private func labelClicked(_ sender:NSButton) {
        step=sender.tag
        onChange(step)
    }

    private final class StepSlider:NSSlider {
        override func keyDown(with event:NSEvent) {
            let direction:Double
            switch event.charactersIgnoringModifiers?.unicodeScalars.first?.value {
            case UInt32(NSLeftArrowFunctionKey),UInt32(NSDownArrowFunctionKey): direction = -1
            case UInt32(NSRightArrowFunctionKey),UInt32(NSUpArrowFunctionKey): direction = 1
            default: return super.keyDown(with:event)
            }
            doubleValue=min(maxValue,max(minValue,doubleValue+direction))
            sendAction(action,to:target)
        }
    }
}
