import Foundation
import CryptoKit

struct Track: Equatable {
    let id, title, artist: String
    let duration: Double
    var heading: String { artist.isEmpty ? title : "\(title)  ·  \(artist)" }
    var key: String {
        SHA256.hash(data: Data((id + "\n" + title + "\n" + artist).utf8))
            .map { String(format: "%02x", $0) }.joined()
    }
    var searchable: Bool {
        !artist.isEmpty && !id.hasPrefix("spotify:ad:") && !id.hasPrefix("spotify:episode:")
    }
}

struct Line: Codable {
    let time: Double
    var text: String
    var translation = ""
}

enum Source: String, Codable, CaseIterable {
    case netease, qq, lrclib, local
    func name(_ zh: Bool) -> String {
        switch self {
        case .netease: return zh ? "网易云音乐" : "NetEase"
        case .qq: return zh ? "QQ 音乐" : "QQ Music"
        case .lrclib: return "LRCLIB"
        case .local: return zh ? "本地 LRC" : "Local LRC"
        }
    }
}

struct Lyrics: Codable {
    let lines: [Line]
    let source: Source
    let match: String
    var instrumental: Bool { lines.isEmpty }

    func index(at time: Double) -> Int {
        var start = 0, end = lines.count
        while start < end {
            let mid = (start + end) / 2
            if lines[mid].time <= time { start = mid + 1 } else { end = mid }
        }
        return start - 1
    }

    func next(after i: Int) -> String {
        lines.dropFirst(i + 1).first { !$0.text.isEmpty }?.text ?? ""
    }

    static func parse(_ raw: String, translation: String = "", source: Source, match: String) -> Lyrics? {
        let input = stamps(raw)
        var lines = [Line]()
        for line in input {
            if let last = lines.last, abs(last.time - line.time) < 0.009 {
                if last.text.isEmpty { lines[lines.count-1].text = line.text }
                else if !line.text.isEmpty && line.text != last.text && last.translation.isEmpty {
                    lines[lines.count-1].translation = line.text
                }
            } else { lines.append(line) }
        }
        guard lines.contains(where: { !$0.text.isEmpty }) else { return nil }
        if lines.count < 3 && raw.contains("纯音乐") {
            return Lyrics(lines: [], source: source, match: match)
        }
        if source != .local && lines.count < 2 { return nil }
        if !translation.isEmpty {
            let translated = stamps(translation).filter { !$0.text.isEmpty }
            var j = 0
            for i in lines.indices where !lines[i].text.isEmpty {
                let t = lines[i].time
                while j < translated.count && translated[j].time < t - 0.04 { j += 1 }
                if j < translated.count, abs(translated[j].time - t) <= 0.04,
                   translated[j].text != lines[i].text {
                    lines[i].translation = translated[j].text
                    j += 1
                }
            }
        }
        return Lyrics(lines: lines, source: source, match: match)
    }

    private static let pattern = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]"#)
    private static let offset = try! NSRegularExpression(pattern: #"(?i)\[offset:\s*([+-]?\d+)\s*\]"#)

    private static func stamps(_ raw: String) -> [Line] {
        var result = [Line]()
        let content = raw as NSString
        let delta = offset.firstMatch(in: raw, range: NSRange(location: 0, length: content.length))
            .flatMap { Double(content.substring(with: $0.range(at: 1))) }.map { $0/1000 } ?? 0
        for row in raw.split(whereSeparator: \.isNewline) {
            let string = String(row)
            let ns = string as NSString
            let times = pattern.matches(in: string, range: NSRange(location: 0, length: ns.length))
            guard let end = times.last else { continue }
            let body = ns.substring(from: NSMaxRange(end.range))
                .replacingOccurrences(of: #"<\d+:\d+(?:\.\d+)?>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            for stamp in times {
                guard let m = Double(ns.substring(with: stamp.range(at: 1))),
                      let s = Double(ns.substring(with: stamp.range(at: 2)).replacingOccurrences(of: ":", with: ".")) else { continue }
                result.append(Line(time: max(0, 60*m + s - delta), text: body == "//" ? "" : body))
            }
        }
        return result.sorted { $0.time < $1.time }
    }
}

extension String {
    func replacing(_ regex: String, with value: String = "") -> String {
        replacingOccurrences(of: regex, with: value, options: .regularExpression)
    }
    var simplified: String {
        let folded = folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive],
                             locale: Locale(identifier: "en_US_POSIX"))
        return folded.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? folded
    }
    var queryTitle: String {
        let core = replacing(#"\s+[-–—]\s+.*$"#)
            .replacing(#"(?i)\s*[(\[（【][^)\]）】]*(feat\.?|ft\.|with |remaster|version|版)[^)\]）】]*[)\]）】]"#)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return core.isEmpty ? self : core
    }
    var normalized: String {
        let folded = simplified
        let cleaned = folded.queryTitle.replacing(#"[(\[（【].*?[)\]）】]"#)
            .replacing(#"\b(?:feat|ft)\b.*$"#).filter { $0.isLetter || $0.isNumber }
        return cleaned.isEmpty ? folded.filter { $0.isLetter || $0.isNumber } : cleaned
    }
    var artists: [String] {
        replacing(#"(?i)\s*(?:,|&|、|/|;|\bfeat\.?|\bft\.)\s*"#, with: "|")
            .split(separator: "|").map(String.init)
    }
}

struct Candidate {
    let title: String
    let artists: [String]
    let duration: Double
    let id: String
    var synced: String = ""
    var instrumental = false
    var match: String { title + " · " + artists.prefix(2).joined(separator: " / ") }

    // Longest common subsequence, bounded for untrusted server metadata.
    static func similarity(_ a: String, _ b: String) -> Double {
        guard !a.isEmpty && !b.isEmpty else { return 0 }
        if a == b { return 1 }
        let x = Array(a.prefix(120)), y = Array(b.prefix(120))
        var row = [Int](repeating: 0, count: y.count + 1)
        for ch in x {
            var diagonal = 0
            for j in y.indices {
                let old = row[j+1]
                row[j+1] = ch == y[j] ? diagonal + 1 : max(row[j], old)
                diagonal = old
            }
        }
        return Double(row[y.count] * 2) / Double(x.count + y.count)
    }

    func score(for track: Track) -> Double {
        let name = Self.similarity(title.normalized, track.title.normalized)
        guard name >= 0.55 else { return 0 }
        let wanted = track.artist.artists.map(\.normalized)
        let artist = artists.map(\.normalized).flatMap { a in wanted.map { Self.similarity(a, $0) } }.max() ?? 0
        let diff = abs(duration - track.duration)
        let known = duration > 0 && track.duration > 0
        guard artist >= 0.6 || (known && diff <= 3 && name >= 0.9) else { return 0 }
        let length = !known ? 0.5 : (diff <= 2 ? 1.0 : diff <= 5 ? 0.7 : diff <= 10 ? 0.3 : 0)
        let version = #"\b(live|remix|instrumental|karaoke|cover|acoustic|demo|piano|sped up|slowed)\b|现场|伴奏|原唱|男声|女声|翻唱|纯音乐|钢琴|加速"#
        let extra = title.simplified.range(of: version, options: .regularExpression) != nil &&
            track.title.simplified.range(of: version, options: .regularExpression) == nil
        return 0.5*name + 0.2*(artist >= 0.6 ? artist : 0) + 0.3*length - (extra ? 0.25 : 0)
    }
}
