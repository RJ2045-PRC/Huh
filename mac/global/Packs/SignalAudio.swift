import AppKit

// Submit from the main thread. Cancelling pending work never interrupts a
// running NSSound call. The serial queue orders the next stop/replay after it.
final class SignalAudioQueue {
    private let queue:DispatchQueue
    private var direction:DispatchWorkItem?
    private var landing:DispatchWorkItem?

    init(queue:DispatchQueue = DispatchQueue(label:"local.huh.audio",qos:.userInitiated)) {
        self.queue=queue
    }

    func tick(_ play:@escaping ()->Void) {
        direction?.cancel()
        let item=DispatchWorkItem(block:play)
        direction=item
        queue.async(execute:item)
    }

    func signal(_ play:@escaping ()->Void) {
        direction?.cancel()
        direction=nil
        landing?.cancel()
        let item=DispatchWorkItem(block:play)
        landing=item
        queue.async(execute:item)
    }
}

final class SignalAudio {
    private let playback=SignalAudioQueue()
    // Only the playback queue reads or changes the active sounds.
    private final class Player {
        var tick:NSSound?
        var signal:NSSound?

        func stop() {
            tick?.stop(); tick=nil
            signal?.stop(); signal=nil
        }
    }
    private let player=Player()

    static var tones:[String:String] { ["Pop":L("轻响","Pop"),"Glass":L("清脆","Glass"),"Tink":L("轻敲","Tink")] }

    static func choice(_ signal:String,profile:WheelProfile,bank:String,packs:[String:SignalPack])->SignalAsset? {
        switch profile.mix.sounds[signal] {
        case .muted: return nil
        case .asset(let asset): return asset
        case .original:
            let icon=profile.icon(signal,packs:packs)
            return SignalAsset(packID:icon.pack?.style.rawValue ?? "native",signal:icon.signal)
        case nil:
            return SignalAsset(packID:bank,signal:profile.defaultAsset(signal).signal)
        }
    }

    func stop() {
        playback.signal { [player] in player.stop() }
    }

    func play(_ signal:String,bank:SignalPack?,volume:Double) {
        let cue=bank?.sound(for:signal)
        let tone=bank==nil && Self.tones[signal] != nil ? signal : "Pop"
        playback.signal { [player] in
            player.stop()
            player.signal=cue ?? NSSound(named:NSSound.Name(tone))
            player.signal?.volume=Float(volume)
            player.signal?.play()
        }
    }

    func tick(bank:SignalPack?,volume:Double) {
        let cue=bank?.tick
        playback.tick { [player] in
            player.tick?.stop()
            player.tick=cue ?? NSSound(named:"Tink")
            player.tick?.volume=Float(volume*0.45)
            player.tick?.play()
        }
    }

    func saved(bank:SignalPack?,volume:Double) {
        if bank != nil { tick(bank:bank,volume:volume); return }
        play("Glass",bank:nil,volume:volume)
    }
}
