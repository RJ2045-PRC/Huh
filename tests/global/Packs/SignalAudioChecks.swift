import AppKit

func checkSignalAudioQueue() {
    let queue=DispatchQueue(label:"huh.test.audio")
    let audio=SignalAudioQueue(queue:queue)
    var events=[String]()
    // Hold playback at a known boundary to reproduce fast gestures during cold start.
    queue.suspend()
    audio.tick { events.append("old") }
    audio.tick { events.append("latest") }
    queue.resume()
    queue.sync {}
    precondition(events == ["latest"])

    queue.suspend()
    audio.tick { events.append("stale") }
    audio.signal { events.append("first") }
    audio.signal { events.append("landing") }
    audio.tick { events.append("next gesture") }
    queue.resume()
    queue.sync {}
    precondition(events == ["latest","landing","next gesture"])

    queue.suspend()
    audio.signal { events.append("queued signal") }
    audio.tick { events.append("queued tick") }
    audio.signal { events.append("stop") }
    queue.resume()
    queue.sync {}
    precondition(events.last=="stop" && events.count==4)
    print("Audio queue: latest direction, landing, next gesture and stop OK")
}
