import AppKit

struct Snapshot {
    let track: Track?
    let playing: Bool
    let position: Double
    var sampled = ProcessInfo.processInfo.systemUptime
    var now: Double {
        position + (playing ? max(0, ProcessInfo.processInfo.systemUptime - sampled) : 0)
    }
    static let empty = Snapshot(track: nil, playing: false, position: 0)
}

// Use Spotify.sdef directly. Address the running process so polling can never reopen Spotify.
final class Spotify {
    static let bundle = "com.spotify.client"
    private typealias AE = NSAppleEventDescriptor
    private let queue = DispatchQueue(label: "SpotifyLyrics.player", qos: .userInitiated)
    private var reading = false
    private var cache: Track?
    private var lastPID: pid_t?
    enum Control: String { case previous = "Prev", playPause = "PlPs", next = "Next" }

    private func code(_ word: String) -> UInt32 {
        precondition(word.utf8.count == 4)
        return word.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private func property(_ key: String, of container: AE = .null()) -> AE {
        let spec = AE.record()
        spec.setDescriptor(AE(typeCode: code("prop")), forKeyword: code("want"))
        spec.setDescriptor(AE(enumCode: code("prop")), forKeyword: code("form"))
        spec.setDescriptor(AE(typeCode: code(key)), forKeyword: code("seld"))
        spec.setDescriptor(container, forKeyword: code("from"))
        return spec.coerce(toDescriptorType: code("obj "))!
    }

    private func event(_ pid: pid_t, _ suite: String, _ action: String, _ item: AE? = nil) throws -> AE {
        let event = AE(eventClass: code(suite), eventID: code(action), targetDescriptor: AE(processIdentifier: pid),
                       returnID: -1, transactionID: 0)
        if let item { event.setParam(item, forKeyword: code("----")) }
        let response = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 3)
        if let number = response.paramDescriptor(forKeyword: code("errn"))?.int32Value, number != 0 {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(number))
        }
        return response.paramDescriptor(forKeyword: code("----")) ?? .null()
    }

    private func snapshot(_ pid: pid_t) throws -> Snapshot {
        func get(_ key: String, _ parent: AE = .null()) throws -> AE {
            try event(pid, "core", "getd", property(key, of: parent))
        }
        if lastPID != pid { cache = nil; lastPID = pid }
        let state = try get("pPlS").enumCodeValue
        guard state == code("kPSP") || state == code("kPSp") else { return .empty }
        let current = property("pTrk")
        guard let id = try get("ID  ", current).stringValue, !id.isEmpty else { return .empty }
        if cache?.id != id {
            guard let title = try get("pnam", current).stringValue else { return .empty }
            let artist = try get("pArt", current).stringValue ?? ""
            let duration = try get("pDur", current).doubleValue
            guard try get("ID  ", current).stringValue == id else { return .empty }
            // Spotify returns track duration in milliseconds and player position in seconds.
            cache = Track(id: id, title: title, artist: artist, duration: duration > 10000 ? duration / 1000 : duration)
        }
        return Snapshot(track: cache, playing: state == code("kPSP"), position: try get("pPos").doubleValue)
    }

    func poll(_ pid: pid_t, receive: @escaping (Result<Snapshot, Error>) -> Void) {
        guard !reading else { return }
        reading = true
        queue.async {
            let result = Result { try self.snapshot(pid) }
            DispatchQueue.main.async {
                self.reading = false
                receive(result)
            }
        }
    }

    func perform(_ action: Control, pid: pid_t, completion: @escaping (Error?) -> Void) {
        queue.async {
            do {
                _ = try self.event(pid, "spfy", action.rawValue)
                DispatchQueue.main.async { completion(nil) }
            } catch { DispatchQueue.main.async { completion(error) } }
        }
    }
}
