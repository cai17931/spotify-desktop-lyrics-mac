import Foundation

@main struct Check {
    static func main() async throws {
        let input = """
        [offset:+250]
        [00:04:500][00:09.5]Again
        [00:01.25]First
        [00:01.25]第一
        [00:02.25]//
        """
        let l = Lyrics.parse(input, translation: "[00:04.26]再一次", source: .local, match: "test")!
        precondition(l.lines.count == 4)
        precondition(l.index(at: 0.99) == -1 && l.index(at: 1) == 0)
        precondition(l.lines[0].translation == "第一" && l.lines[2].translation == "再一次")
        precondition(l.next(after: 0) == "Again" && l.next(after: 3) == "")
        precondition(l.index(at: 33) == 3 && l.index(at: 2.3) == 1)
        precondition(Lyrics.parse("no stamps", source: .local, match: "") == nil)
        precondition(Lyrics.parse("[00:00]纯音乐", source: .qq, match: "")?.instrumental == true)
        let track = Track(id: "test", title: "Yellow - Remastered", artist: "Coldplay", duration: 266)
        let zh = Track(id: "test2", title: "晴天", artist: "周杰倫", duration: 269)
        precondition("周杰倫".normalized == "周杰伦".normalized)
        precondition(Candidate(title: "Yellow", artists: ["Coldplay"], duration: 265, id: "").score(for: track) > 0.9)
        precondition(Candidate(title: "Yellow (Live)", artists: ["Cover Band"], duration: 220, id: "").score(for: track) < 0.68)
        precondition(track.key != zh.key)
        print("LRC, timing, translations, matching and cache keys passed")
        guard CommandLine.arguments.contains("--live") else { return }
        await withTaskGroup(of: Void.self) { group in
            for item in [Track(id:"test",title:"Yellow",artist:"Coldplay",duration:266), zh] {
                for source in [Source.netease, .lrclib, .qq] {
                    group.addTask {
                        do {
                            let p = Provider(source: source)
                            let hit = try await p.lookup(item, titleOnly: false)
                            print(item.title,source,hit?.lyrics.match ?? "No match",hit?.lyrics.lines.count ?? 0, "lines", hit?.lyrics.lines.filter{!$0.translation.isEmpty}.count ?? 0, "translations")
                        } catch { print(item.title,source,error) }
                    }
                }
            }
        }
    }
}
