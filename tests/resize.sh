#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p .test/Testing
# Profile an isolated copy with real HomeView and a synthetic screen. No hotkey or screen access.

tmp=$(mktemp -d "$PWD/.test/Testing/resize.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
echo "Isolated benchmark: $tmp"
zsh mac/build-icons.sh "$tmp/icons" "$tmp"
cp mac/global/**/*.swift "$tmp/"
cd "$tmp"
sed -i '' '/^        change(shortcut)$/d; s/granted = CGPreflightScreenCaptureAccess()/granted = true/' Preferences.swift
if grep -Eq 'change\(shortcut\)|granted = CGPreflightScreenCaptureAccess' Preferences.swift; then
  echo "Check fixture isolation before profiling." >&2
  exit 1
fi
sed -i '' '/guard let source=CGImageSourceCreateWithURL/i\
        reads.withLock { $0 += 1 }
' RecordPicture.swift
sed -i '' '/return NSImage(size:crop.size,flipped:true)/a\
            draws += 1
' Clipboard.swift
cat > main.swift <<'SWIFT'
import SwiftUI
import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
import os
let reads=OSAllocatedUnfairLock(initialState:0)
var draws=0
let size = CGSize(width: 1440, height: 900)
let screen=sampleScreen(size)
print("source pixels",screen.width,screen.height)
let archive=Archive(directory:URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent("sandbox"))
let m=Mark(date:Date(),screen:size,point:CGPoint(x:130,y:56),selected:Target(rect:CGRect(x:100,y:50,width:180,height:22),text:"退款率"),context:"",signal:"标注",note:"示例",fingerprint:"")
let folder=try archive.save([m],image:screen)
let suite="test.huh."+UUID().uuidString
let defaults=UserDefaults(suiteName:suite)!
defer {defaults.removePersistentDomain(forName:suite)}
let prefs=Preferences(defaults:defaults,legacyAssets:nil)
let history=HistoryList(store:defaults)
history.refresh(archive)
history.selection=folder
let bridge=Bridge(store:defaults)
let home=HomeView(prefs:prefs,history:history,bridge:bridge,capture:{},practice:{},records:{})
let controller=NSHostingController(rootView:home)
let window=LibraryWindow(contentViewController:controller)
window.setContentSize(CGSize(width:1120,height:740))
if CommandLine.arguments.contains("--visible") {
    window.title="Huh? · 隔离拖动测试"
    window.center()
    window.makeKeyAndOrderFront(nil)
    var times=[TimeInterval]()
    let nc=NotificationCenter.default
    let started=nc.addObserver(forName:NSWindow.willStartLiveResizeNotification,object:window,queue:.main) { _ in
        times=[]; reads.withLock { $0=0 }; draws=0
    }
    let resized=nc.addObserver(forName:NSWindow.didResizeNotification,object:window,queue:.main) { _ in
        times.append(ProcessInfo.processInfo.systemUptime)
    }
    let ended=nc.addObserver(forName:NSWindow.didEndLiveResizeNotification,object:window,queue:.main) { _ in
        let intervals=zip(times.dropFirst(),times).map { ($0-$1)*1000 }.sorted()
        print("live resize",window.frame.size,"events",times.count,"reads",reads.withLock { $0 },"exports",draws,
              "median/max interval ms",intervals.isEmpty ? 0 : intervals[intervals.count/2],intervals.last ?? 0)
        fflush(stdout)
    }
    let closed=nc.addObserver(forName:NSWindow.willCloseNotification,object:window,queue:.main) { _ in app.stop(nil) }
    withExtendedLifetime([started,resized,ended,closed]) { app.run() }
} else {
window.setFrameOrigin(NSPoint(x:-4500,y:0))
window.orderBack(nil)
func settle(){ RunLoop.main.run(until:Date().addingTimeInterval(0.18)) }
settle()
func footprint()->Double {
 var info=task_vm_info_data_t()
 var count=mach_msg_type_number_t(MemoryLayout.size(ofValue:info)/MemoryLayout<integer_t>.stride)
 let result=withUnsafeMutablePointer(to:&info) {
    $0.withMemoryRebound(to:integer_t.self,capacity:Int(count)) {
        task_info(mach_task_self_,task_flavor_t(TASK_VM_INFO),$0,&count)
    }
 }
 precondition(result==KERN_SUCCESS)
 return Double(info.phys_footprint)/1048576
}
func bench(_ name:String) {
 settle()
 var times=[Double]()
 reads.withLock { $0=0 }; draws=0
 for i in 0..<120 {
 let start=ProcessInfo.processInfo.systemUptime
 autoreleasepool {
 let step=abs(60-i)
 window.setContentSize(CGSize(width:940+step*5,height:710+step*2))
 window.contentView!.layoutSubtreeIfNeeded()
 window.displayIfNeeded()
 CATransaction.flush()
 RunLoop.main.run(until:Date().addingTimeInterval(0.001))
 }
 times.append((ProcessInfo.processInfo.systemUptime-start)*1000)
 }
 times.sort()
 print(name,"reads",reads.withLock { $0 },"exports",draws,"median/p95/max ms",times[59],times[113],times[119],"footprint MiB",footprint())
}
for _ in 0..<12 {
 if reads.withLock({ $0>0 }) { break }; settle()
}
precondition(reads.withLock { $0>0 })
for i in 0..<6 {bench("library-\(i)")}
prefs.pane = .general;bench("general")
prefs.pane = nil
settle()
let cpu=clock()
RunLoop.main.run(until:Date().addingTimeInterval(8))
print("idle 8s CPU seconds",Double(clock()-cpu)/Double(CLOCKS_PER_SEC),"end footprint MiB",footprint())
}
SWIFT
swiftc -j 3 -O -target "$(uname -m)-apple-macosx15.2" *.swift -o benchmark
./benchmark "$tmp" "$@"
