import AppKit
import SwiftUI

extension LibraryWindowDriver {
    func checkWheelEditorGestures() throws {
        // Exercise the actual tile gestures without starting the system sound player.
        var heard=[String](),edited=WorkPreset(policy:HandoffPolicy(name:"编辑测试"))
        var activeTile="?"
        let selection=Binding(get:{activeTile},set:{activeTile=$0})
        let draft=Binding(get:{edited},set:{edited=$0})
        let editor=WheelEditor(prefs:prefs,preset:draft,selected:selection,audition:{ heard.append($0.signal) })
        let hosting=NSHostingController(rootView:editor)
        let panel=EditingWindow(contentViewController:hosting)
        let fit=hosting.view.fittingSize
        panel.setContentSize(fit)
        panel.setFrameOrigin(NSPoint(x:-4500,y:0))
        panel.orderBack(nil)
        settle()
        func send(_ kind:NSEvent.EventType,_ x:CGFloat,_ y:CGFloat) {
            let point=NSPoint(x:x,y:hosting.view.bounds.height-y)
            panel.sendEvent(NSEvent.mouseEvent(with:kind,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                                             windowNumber:panel.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!)
        }
        func tile(_ i:Int) {
            let x=43+75*CGFloat(i)
            send(.leftMouseDown,x,375)
            send(.leftMouseUp,x,375)
            settle()
        }
        func previewInside(_ view:NSView)->PingFeedback? {
            if let feedback=view as? PingFeedback { return feedback }
            for child in view.subviews { if let feedback=previewInside(child) { return feedback } }
            return nil
        }
        try renderPage("Standalone",panel)
        click(330,x:406,in:panel) // Browse original signals, including unplaced ones.
        try renderPage("StandaloneBrowse",panel)
        tile(1); tile(1); tile(4)
        precondition(activeTile=="★" && heard==["!","!","★"] && edited.profile(.native)==WheelProfile(.native))
        let preview=previewInside(hosting.view)!
        let snapshot=preview.bitmapImageRepForCachingDisplay(in:preview.bounds)!
        preview.cacheDisplay(in:preview.bounds,to:snapshot)
        precondition((snapshot.colorAt(x:snapshot.pixelsWide/2,y:snapshot.pixelsHigh/2)?.alphaComponent ?? 0)>0)
        send(.leftMouseDown,418,375)
        send(.leftMouseDragged,401,330)
        send(.leftMouseDragged,128,77)
        send(.leftMouseUp,128,77)
        settle()
        precondition(heard.count==3 && edited.profile(.native).order[0]=="↻")
        prefs.audio=false
        settle()
        tile(1)
        precondition(heard.count==3 && previewInside(hosting.view) != nil)
        prefs.audio=true
        panel.orderOut(nil)
        print("Wheel: click and repeat, unplaced preview, muted motion and silent drag OK")
    }
}
