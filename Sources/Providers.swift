import Foundation

typealias JSON = [String: Any]

private extension Dictionary where Key == String, Value == Any {
    func object(_ k: String) -> JSON { self[k] as? JSON ?? [:] }
    func string(_ k: String) -> String { self[k] as? String ?? "" }
    func number(_ k: String) -> Double { (self[k] as? NSNumber)?.doubleValue ?? 0 }
    func array(_ k: String) -> [JSON] { self[k] as? [JSON] ?? [] }
    func strings(_ k: String) -> [String] { self[k] as? [String] ?? [] }
}

enum LookupError: Error { case server, offline, invalid }
struct Hit {
    let score: Double
    let lyrics: Lyrics
}

struct Provider {
    let source: Source
    private static let client: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 8
        config.httpShouldSetCookies = false
        return URLSession(configuration: config)
    }()

    private func json(_ path: String, _ params: [String:String] = [:], body: JSON? = nil) async throws -> Any {
        try Task.checkCancellation()
        var components = URLComponents(string: path)!
        if !params.isEmpty {
            components.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
            components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = components.url else { throw LookupError.invalid }
        var request = URLRequest(url: url)
        request.setValue("SpotifyLyricsMac/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
        if source != .lrclib {
            request.setValue(source == .qq ? "https://y.qq.com/" : "https://music.163.com/", forHTTPHeaderField: "Referer")
        }
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await Self.client.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 8_000_000 else {
            throw LookupError.server
        }
        return try JSONSerialization.jsonObject(with: data)
    }

    func search(_ track: Track, titleOnly: Bool) async throws -> [Candidate] {
        let title = track.title.queryTitle
        let artist = track.artist.components(separatedBy: ", ").first ?? track.artist
        let query = titleOnly ? title : title + " " + artist
        switch source {
        case .lrclib:
            let params = titleOnly ? ["q": title] : ["track_name": title, "artist_name": artist]
            guard let values = try await json("https://lrclib.net/api/search", params) as? [JSON]
            else { throw LookupError.server }
            return values.prefix(20).compactMap { item in
                let lrc = item.string("syncedLyrics")
                let instrumental = item["instrumental"] as? Bool == true
                guard !lrc.isEmpty || instrumental else { return nil }
                return Candidate(title: item.string("trackName"), artists: item.string("artistName").artists,
                    duration: item.number("duration"), id: "", synced: lrc, instrumental: instrumental)
            }
        case .netease:
            guard let value = try await json("https://music.163.com/api/cloudsearch/pc",
                ["type":"1", "limit":"10", "s":query]) as? JSON, value.number("code") == 200
            else { throw LookupError.server }
            return value.object("result").array("songs").compactMap { song in
                guard let id = song["id"] as? NSNumber else { return nil }
                let artists = song.array("ar").flatMap { [$0.string("name")] + $0.strings("alia") + $0.strings("tns") }
                return Candidate(title: song.string("name"), artists: artists,
                                 duration: song.number("dt") / 1000, id: id.stringValue)
            }
        case .qq:
            let request: JSON = ["comm":["ct":19,"cv":1859], "req":[
                "module":"music.search.SearchCgiService", "method":"DoSearchForQQMusicDesktop",
                "param":["query":query, "num_per_page":10, "page_num":1, "search_type":0] as JSON] as JSON]
            guard let value = try await json("https://u.y.qq.com/cgi-bin/musicu.fcg", body: request) as? JSON,
                  let req = value["req"] as? JSON, req.number("code") == 0, req["data"] != nil
            else { throw LookupError.server }
            return req.object("data").object("body").object("song").array("list").compactMap { song in
                guard !song.string("mid").isEmpty else { return nil }
                return Candidate(title: song.string("title").isEmpty ? song.string("name") : song.string("title"),
                    artists: song.array("singer").map { $0.string("name") },
                    duration: song.number("interval"), id: song.string("mid"))
            }
        case .local: return []
        }
    }

    private func unescape(_ s: String) -> String {
        var result = s
        for (key, val) in ["&apos;":"'","&quot;":"\"","&gt;":">","&lt;":"<","&nbsp;":" ","&amp;":"&"] {
            result = result.replacingOccurrences(of: key, with: val)
        }
        let regex = try! NSRegularExpression(pattern: #"&#(x[\da-fA-F]+|\d+);"#)
        let ns = result as NSString
        for m in regex.matches(in: result, range: NSRange(location: 0, length: ns.length)).reversed() {
            let token = ns.substring(with: m.range(at: 1))
            let hex = token.hasPrefix("x")
            if let value = UInt32(hex ? String(token.dropFirst()) : token, radix: hex ? 16 : 10),
               let scalar = UnicodeScalar(value), let range = Range(m.range, in: result) {
                result.replaceSubrange(range, with: String(scalar))
            }
        }
        return result
    }

    func download(_ c: Candidate) async throws -> Lyrics? {
        var text = c.synced, translation = "", instrumental = c.instrumental
        switch source {
        case .qq:
            guard let response = try await json("https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg",
                ["format":"json","nobase64":"1","g_tk":"5381","songmid":c.id]) as? JSON
            else { throw LookupError.server }
            text = unescape(response.string("lyric"))
            translation = unescape(response.string("trans"))
        case .netease:
            guard let response = try await json("https://music.163.com/api/song/lyric",
                ["id":c.id,"lv":"1","tv":"-1"]) as? JSON, response.number("code") == 200
            else { throw LookupError.server }
            text = response.object("lrc").string("lyric")
            translation = response.object("tlyric").string("lyric")
            instrumental = response["pureMusic"] as? Bool == true || response["nolyric"] as? Bool == true
        default: break
        }
        if instrumental { return Lyrics(lines: [], source: source, match: c.match) }
        return Lyrics.parse(text, translation: translation, source: source, match: c.match)
    }

    func lookup(_ track: Track, titleOnly: Bool) async throws -> Hit? {
        let results = try await search(track, titleOnly: titleOnly)
        let ranked = results.enumerated().map { ($0.element.score(for: track) - Double($0.offset)*0.001, $0.element) }
            .filter { $0.0 >= 0.68 }.sorted { $0.0 > $1.0 }
        for (score, item) in ranked.prefix(3) {
            try Task.checkCancellation()
            if let lyrics = try await download(item) { return Hit(score: score, lyrics: lyrics) }
        }
        return nil
    }
}

enum Library {
    static func file(_ key: String, local: Bool) -> URL {
        let root = FileManager.default.urls(for: local ? .applicationSupportDirectory : .cachesDirectory,
                                             in: .userDomainMask)[0]
        return root.appendingPathComponent("SpotifyLyricsMac").appendingPathComponent(key + ".json")
    }
    static func save(_ lyrics: Lyrics, key: String) throws {
        let path = file(key, local: lyrics.source == .local)
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(lyrics).write(to: path, options: .atomic)
    }
    static func read(_ key: String, local: Bool) -> Lyrics? {
        guard let data = try? Data(contentsOf: file(key, local: local)) else { return nil }
        return try? JSONDecoder().decode(Lyrics.self, from: data)
    }
    static func find(_ track: Track, translate: Bool, refresh: Bool, source: Source?) async throws -> Lyrics? {
        let key = track.key
        if !refresh {
            if let custom = read(key, local: true) { return custom }
            if let cached = read(key, local: false),
               (source == nil || source == cached.source),
               (!translate || cached.lines.contains(where: { !$0.translation.isEmpty })) { return cached }
        }
        let sources: [Source] = source.map { [$0] } ?? [.netease, .lrclib, .qq]
        var reached = false
        var best: Hit?
        for titleOnly in [false,true] {
            try Task.checkCancellation()
            await withTaskGroup(of: Result<Hit?,Error>.self) { group in
                for service in sources {
                    group.addTask {
                        do { return .success(try await Provider(source: service).lookup(track, titleOnly: titleOnly)) }
                        catch { return .failure(error) }
                    }
                }
                for await case .success(let result) in group {
                    reached = true
                    guard let result else { continue }
                    let translated = result.lyrics.lines.contains { !$0.translation.isEmpty }
                    let score = result.score + (translate && translated ? 0.12 : 0)
                    if score > (best?.score ?? 0) { best = Hit(score: score, lyrics: result.lyrics) }
                    if result.score >= 0.90 && (!translate || translated) && !result.lyrics.instrumental {
                        group.cancelAll()
                        break
                    }
                }
            }
            if best != nil { break }
        }
        try Task.checkCancellation()
        if let best { return best.lyrics }
        if !refresh, let cached = read(key, local: false), source == nil || source == cached.source { return cached }
        if !reached { throw LookupError.offline }
        return nil
    }
}
