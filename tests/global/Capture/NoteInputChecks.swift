import AppKit

// Exercise both AppKit entry paths, including callbacks addressed to the canvas
// after the first fragment has transferred focus to the field editor.
func checkNoteInput(_ canvas:NSView,window:NSWindow,commit:(String)->Void) {
    guard let client=canvas as? NSTextInputClient else { preconditionFailure("No input client") }
    let unknown=NSRange(location:NSNotFound,length:0)
    let start=NSRange(location:0,length:0)
    precondition(window.firstResponder === canvas && client.selectedRange()==start)
    client.insertText("",replacementRange:unknown)
    client.setMarkedText(NSAttributedString(string:""),selectedRange:start,replacementRange:unknown)
    precondition(window.firstResponder === canvas)
    client.setMarkedText("n",selectedRange:NSRange(location:1,length:0),replacementRange:unknown)
    precondition(client.hasMarkedText() && client.markedRange()==NSRange(location:0,length:1))
    client.setMarkedText("ni",selectedRange:NSRange(location:2,length:0),replacementRange:unknown)
    client.insertText("你",replacementRange:client.markedRange())
    precondition(!client.hasMarkedText() && (window.firstResponder as? NSTextView)?.string=="你")
    commit("你")

    precondition(window.firstResponder === canvas && client.selectedRange()==start)
    client.insertText(NSAttributedString(string:"语音"),replacementRange:unknown)
    client.insertText("转写",replacementRange:unknown)
    precondition((window.firstResponder as? NSTextView)?.string=="语音转写")
    client.insertText("听写",replacementRange:NSRange(location:2,length:2))
    precondition((window.firstResponder as? NSTextView)?.string=="语音听写")
    commit("语音听写")
    print("Note input:",type(of:canvas),"empty callbacks, first composition, segmented transcript and replacement OK")
}
