import AppKit

final class SignalAudio {
    private var sound:NSSound?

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

    func stopSignal() { sound?.stop() }

    func stop(packs:[String:SignalPack]) {
        stopSignal()
        for bank in packs.values { bank.tick?.stop() }
    }

    func play(_ signal:String,bank:SignalPack?,volume:Double) {
        let cue=bank?.sound(for:signal)
        stopSignal()
        let tone=bank==nil && Self.tones[signal] != nil ? signal : "Pop"
        sound = cue ?? NSSound(named:NSSound.Name(tone))
        sound?.volume=Float(volume)
        sound?.play()
    }

    func tick(bank:SignalPack?,volume:Double) {
        let cue=bank?.tick ?? NSSound(named:"Tink")
        cue?.stop(); cue?.volume=Float(volume*0.45); cue?.play()
    }

    func saved(bank:SignalPack?,volume:Double) {
        if bank != nil { tick(bank:bank,volume:volume); return }
        sound=NSSound(named:"Glass")
        sound?.volume=Float(volume); sound?.play()
    }
}
