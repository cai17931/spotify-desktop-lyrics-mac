import AppKit

@main struct OverlayCheck {
    static func main() throws {
        _ = NSApplication.shared
        let app = App()
        app.prefs = Preferences()
        app.prefs.global = 0
        app.songKey = "test"
        let song = Track(id:"example",title:"Test",artist:"Example",duration:120)
        app.lyrics = Lyrics.parse("[00:02]One\n[00:04]Two\n[00:06]Three",translation:"[00:04]二",source:.local,match:"Test")
        app.state = .ready
        func seek(_ position: Double) -> Display {
            app.snapshot = Snapshot(track:song,playing:false,position:position)
            app.render()
            return app.overlay.display
        }
        precondition(seek(0).main == song.heading && seek(0).sub == "One")
        precondition(seek(4).main == "Two" && seek(4).sub == "Three")
        app.prefs.translate = true
        precondition(seek(4).sub == "二" && seek(4).translated && seek(4).paused)
        precondition(seek(2).sub == "Two")
        app.prefs.global = 4
        app.prefs.offsets["test"] = 5
        precondition(seek(3.2).main == "Two")
        precondition(seek(3).main == "One")
        precondition(seek(7).sub.isEmpty)
        app.prefs.zh = true
        precondition(app.menu().items.contains { $0.title == "歌词来源" })
        app.prefs.zh = false
        precondition(app.menu().items.contains { $0.title == "Lyrics Provider" })
        print("Seek, pause, intro, next line, translation fallback, timing and menu tests passed")
    }
}
