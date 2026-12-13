import AppKit
import ServiceManagement

final class App: NSObject, NSApplicationDelegate {
    var prefs = Preferences.load()
    let overlay = Overlay(frame: .zero)
    let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let spotify = Spotify()
    var item: NSStatusItem!
    var snapshot = Snapshot.empty
    var lyrics: Lyrics?
    var songKey = ""
    var lookup: Task<Void,Never>?
    var hidden = false
    var forceShow = false
    var pid: pid_t?
    var nextPoll: TimeInterval = 0
    var failures = 0
    var colorTarget = false
    var lastReport = ""
    let diagnostic = CommandLine.arguments.contains("--diagnose")
    enum State: String { case closed, connecting, denied, idle, loading, missing, unavailable, ready, skipped, playerError }
    var state = State.closed
    var offset: Int { prefs.offsets[songKey] ?? 0 }
    var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }
    func t(_ zh: String, _ en: String) -> String { prefs.t(zh, en) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.contentView = overlay
        panel.isReleasedWhenClosed = false
        if let i = CommandLine.arguments.firstIndex(of: "--preview"), CommandLine.arguments.count > i + 1 {
            preview(URL(fileURLWithPath: CommandLine.arguments[i+1]))
            NSApp.terminate(nil)
            return
        }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let button = item.button!
        button.image = NSImage(systemSymbolName: "music.note.list", accessibilityDescription: "Spotify Lyrics")
        button.image?.isTemplate = true
        button.target = self
        button.action = #selector(statusClick)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        overlay.action = { [weak self] in self?.act($0) }
        overlay.settings = { [weak self] in self?.popup() }
        overlay.moved = { [weak self] frame in
            guard let self else { return }
            self.prefs.center = CGPoint(x: frame.midX,y: frame.midY)
            self.prefs.width = frame.width
            self.apply()
        }
        apply()
        tick()
        let clock = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in self?.tick() }
        clock.tolerance = 0.016
        RunLoop.main.add(clock, forMode: .common)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wake),
            name: NSWorkspace.didWakeNotification, object: nil)
    }
    @objc func wake() { nextPoll = 0; apply() }
    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if item != nil { apply() }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if item != nil { toggle() }
        return false
    }
    func apply() {
        prefs.save()
        item.button?.toolTip = t("单击显示或隐藏歌词 · 右键打开设置", "Click to toggle lyrics · Right-click for settings")
        overlay.prefs = prefs
        guard let screen = NSScreen.screens.first(where: { prefs.center.map($0.frame.contains) ?? false }) ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let width = min(visible.width, max(prefs.width,380))
        let center = prefs.center ?? CGPoint(x: visible.midX, y: visible.minY + prefs.height/2 + 40)
        let x = min(max(visible.minX, center.x-width/2),visible.maxX-width)
        let y = min(max(visible.minY, center.y-prefs.height/2),visible.maxY-prefs.height)
        panel.setFrame(NSRect(x: x.rounded(), y: y.rounded(), width: width, height: prefs.height), display: true)
        panel.invalidateCursorRects(for: overlay)
        render()
    }
    func toggle() {
        hidden = panel.isVisible
        forceShow = !hidden
        visibility()
    }
    func visibility() {
        let show = !hidden && (pid != nil || forceShow)
        if show && !panel.isVisible { panel.orderFrontRegardless() }
        else if !show && panel.isVisible { panel.orderOut(nil) }
        overlay.updatePointer()
    }
    @objc func statusClick() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            guard let button = item.button else { return }
            menu().popUp(positioning: nil, at: NSPoint(x: 0,y: button.bounds.height+2), in: button)
        } else { toggle() }
    }
    func popup() { menu().popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) }
    func openSpotify() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Spotify.bundle) else {
            alert(t("找不到 Spotify 桌面客户端", "Spotify Desktop was not found"))
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
    func permissions() {
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
    }
    func act(_ action: Overlay.Action) {
        switch action {
        case .hide: toggle()
        case .settings: popup()
        case .lock: prefs.locked.toggle(); apply()
        default:
            guard let pid else { openSpotify(); return }
            guard state != .denied else { permissions(); return }
            let command: Spotify.Control = action == .toggle ? .playPause : action == .next ? .next : .previous
            spotify.perform(command, pid: pid) { [weak self] error in
                if let error { self?.failed(error) }
                self?.nextPoll = 0
            }
        }
    }

    func tick() {
        if uptime >= nextPoll {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: Spotify.bundle)
                .first(where: { $0.isFinishedLaunching && !$0.isTerminated })?.processIdentifier
            if running != pid {
                pid = running
                hidden = false
                forceShow = false
                failures = 0
                clear(running == nil ? .closed : .connecting)
                visibility()
            }
            nextPoll = uptime + (pid == nil ? 1 : state == .denied ? 4 : snapshot.playing ? 0.48 : 0.8)
            if let pid {
                spotify.poll(pid) { [weak self] result in
                    guard let self, self.pid == pid else { return }
                    switch result {
                    case .success(let value): self.receive(value)
                    case .failure(let error): self.failed(error)
                    }
                }
            }
        }
        if panel.isVisible {
            overlay.updatePointer()
            render()
        }
        if diagnostic { report() }
    }
    func clear(_ status: State) {
        lookup?.cancel()
        snapshot = .empty
        lyrics = nil
        songKey = ""
        state = status
    }
    func failed(_ error: Error) {
        let code = (error as NSError).code
        failures += 1
        if code == -1743 || code == -1744 { clear(.denied) }
        else if code == -1728 || code == -1719 { clear(.idle) }
        else if failures >= 3 { clear(.playerError) }
        if diagnostic { report(code) }
    }
    func receive(_ value: Snapshot) {
        failures = 0
        guard let track = value.track else { clear(.idle); return }
        let changed = snapshot.track != track
        snapshot = value
        if changed {
            songKey = track.key
            lyrics = nil
            load()
        }
    }
    func load(refresh: Bool = false) {
        lookup?.cancel()
        guard let track = snapshot.track else { return }
        guard track.searchable else { state = .skipped; return }
        state = .loading
        let key = songKey, translation = prefs.translate, source = prefs.source
        lookup = Task { @MainActor [weak self] in
            do {
                if !refresh { try await Task.sleep(nanoseconds: 240_000_000) }
                let result = try await Library.find(track, translate: translation, refresh: refresh, source: source)
                guard !Task.isCancelled, let self, key == self.songKey else { return }
                if let result {
                    if result.source != .local { try? Library.save(result, key: key) }
                    self.lyrics = result
                    self.state = .ready
                } else {
                    self.state = self.lyrics == nil ? .missing : .ready
                    if refresh { self.alert(self.t("没有找到同步歌词", "No synced lyrics found")) }
                }
            } catch {
                guard !Task.isCancelled, let self, key == self.songKey else { return }
                self.state = self.lyrics == nil ? .unavailable : .ready
                if refresh { self.alert(self.t("歌词源暂时不可用", "Lyrics provider unavailable")) }
            }
        }
    }
    var message: String {
        switch state {
        case .closed: return t("打开 Spotify 开始播放", "Open Spotify to start listening")
        case .connecting: return t("正在连接 Spotify…", "Connecting to Spotify…")
        case .denied: return t("请允许访问 Spotify", "Allow access to Spotify")
        case .idle: return t("等待 Spotify 播放…", "Waiting for Spotify…")
        case .loading: return t("正在搜索歌词…", "Finding lyrics…")
        case .missing: return t("没有找到同步歌词", "No synced lyrics found")
        case .unavailable: return t("歌词加载失败，右键可重试", "Lyrics unavailable · Right-click to retry")
        case .playerError: return t("正在重新连接 Spotify…", "Reconnecting to Spotify…")
        case .skipped: return ""
        case .ready: return lyrics?.instrumental == true ? t("纯音乐，请欣赏", "Instrumental") : ""
        }
    }
    func render() {
        var d = Display(main: snapshot.track?.heading ?? message,
                        sub: snapshot.track == nil ? "" : message, playing: snapshot.playing,
                        paused: snapshot.track != nil && !snapshot.playing)
        if state == .denied { d.sub = t("右键打开「自动化」设置", "Right-click to open Automation settings") }
        if let lyrics, !lyrics.instrumental {
            let i = lyrics.index(at: snapshot.now + Double(prefs.global + offset)/10)
            d.sub = lyrics.next(after: i)
            if i >= 0 {
                let line = lyrics.lines[i]
                d.current = true
                d.main = line.text.isEmpty ? "♪" : line.text
                if prefs.translate && !line.translation.isEmpty { d.sub = line.translation; d.translated = true }
            }
        }
        overlay.display = d
    }
    func alert(_ text: String) {
        let alert = NSAlert()
        alert.messageText = text
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
    // Explicit local smoke test only. Never write titles, lyrics or identifiers.
    func report(_ code: Int = 0) {
        let value = "state=\(state.rawValue) error=\(code) visible=\(panel.isVisible) playing=\(snapshot.playing) source=\(lyrics?.source.rawValue ?? "-") lines=\(lyrics?.lines.count ?? 0) current=\(overlay.display.current)"
        guard lastReport != value else { return }
        lastReport = value
        let path = Library.file("connection", local: false).deletingPathExtension().appendingPathExtension("txt")
        try? FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? value.write(to: path, atomically: true, encoding: .utf8)
    }
    func preview(_ folder: URL) {
        overlay.prefs = Preferences()
        panel.setFrame(NSRect(x:0, y:0, width:680, height:overlay.prefs.height), display:false)
        overlay.display = Display(main:"沿着海岸，听风吹过",sub:"在下一站等一场日落",current:true,playing:true)
        try? overlay.renderTest(hovered:true, to:folder.appendingPathComponent("hover.png"))
        overlay.display = Display(main:"Let the morning light come in",sub:"让晨光洒进来",current:true,translated:true,playing:true)
        try? overlay.renderTest(hovered:false, to:folder.appendingPathComponent("normal.png"))
    }
}
