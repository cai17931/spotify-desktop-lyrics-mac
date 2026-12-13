import AppKit
import ServiceManagement
import UniformTypeIdentifiers

private final class Command: NSMenuItem {
    var handler: (() -> Void)?
    @objc func run() { handler?() }
}
private extension NSMenu {
    func add(_ label: String, symbol: String? = nil, checked: Bool? = nil, enabled: Bool = true,
             _ handler: (() -> Void)? = nil) {
        let item = Command(title: label, action: #selector(Command.run), keyEquivalent: "")
        item.handler = handler
        item.target = item
        item.isEnabled = enabled && handler != nil
        if let checked { item.state = checked ? .on : .off }
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        addItem(item)
    }
    func group(_ label: String, symbol: String? = nil) -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        let item = NSMenuItem(title: label, action: nil, keyEquivalent: "")
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        item.submenu = m
        addItem(item)
        return m
    }
    func gap() { addItem(.separator()) }
}

extension App {
    func menu() -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        let playing = snapshot.track != nil
        m.add(String((snapshot.track?.heading ?? message).prefix(64)))
        if let lyrics { m.add(lyrics.source.name(prefs.zh) + "  ·  " + String(lyrics.match.prefix(48))) }
        else if playing && !message.isEmpty { m.add(message) }
        if state == .denied || state == .playerError {
            m.add(t("打开「自动化」设置…","Open Automation Settings…"), symbol:"hand.raised") { self.permissions() }
        }
        m.add(t("打开 Spotify","Open Spotify"), symbol:"music.note") { self.openSpotify() }
        m.gap()
        m.add(panel.isVisible ? t("隐藏歌词","Hide Lyrics") : t("显示歌词","Show Lyrics"),
              symbol:panel.isVisible ? "eye.slash" : "eye") { self.toggle() }
        m.add(t("锁定（鼠标穿透）","Lock (Click Through)"), checked:prefs.locked) { self.act(.lock) }
        m.add(t("显示第二行","Show Second Line"), checked:prefs.second) {
            self.prefs.second.toggle(); self.apply()
        }
        m.add(t("优先显示翻译","Prefer Translation"), checked:prefs.translate) {
            self.prefs.translate.toggle()
            if self.prefs.translate {
                self.prefs.second = true
                if self.lyrics?.source != .local { self.load() }
            }
            self.apply()
        }
        appearance(m)
        timing(m)
        m.gap()
        let providers = m.group(t("歌词来源","Lyrics Provider"), symbol:"text.magnifyingglass")
        for source: Source? in [nil, .lrclib, .netease, .qq] {
            providers.add(source?.name(prefs.zh) ?? t("自动匹配","Automatic"), checked:prefs.source == source) {
                self.prefs.source = source
                self.apply()
                if self.lyrics?.source != .local { self.load(refresh: true) }
            }
        }
        m.add(t("重新搜索歌词","Search Again"), symbol:"arrow.clockwise",
              enabled:snapshot.track?.searchable == true && lyrics?.source != .local) { self.load(refresh:true) }
        m.add(t("为本曲导入 LRC…","Import LRC for This Song…"), symbol:"doc.badge.plus", enabled:playing) {
            self.importLRC()
        }
        if lyrics?.source == .local {
            m.add(t("移除本曲导入的歌词","Remove Imported Lyrics")) {
                do {
                    try FileManager.default.removeItem(at: Library.file(self.songKey,local:true))
                    self.lyrics = nil; self.load()
                } catch { self.alert(error.localizedDescription) }
            }
        }
        m.gap()
        let lang = m.group("语言 / Language", symbol:"globe")
        lang.add("简体中文", checked:prefs.zh) { self.prefs.zh = true; self.apply() }
        lang.add("English", checked:!prefs.zh) { self.prefs.zh = false; self.apply() }
        m.add(t("创建桌面快捷方式","Create Desktop Shortcut"), symbol:"arrowshape.turn.up.right") { self.shortcut() }
        let status = SMAppService.mainApp.status
        m.add(status == .requiresApproval ? t("在登录项中批准…","Approve in Login Items…") : t("登录时启动","Launch at Login"),
              checked:status == .enabled) {
            do {
                switch SMAppService.mainApp.status {
                case .enabled: try SMAppService.mainApp.unregister()
                case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
                default: try SMAppService.mainApp.register()
                }
            } catch { self.alert(error.localizedDescription) }
        }
        m.gap()
        m.add(t("退出 Spotify 桌面歌词","Quit Spotify Lyrics"), symbol:"power") { NSApp.terminate(nil) }
        return m
    }

    func appearance(_ m: NSMenu) {
        let a = m.group(t("外观与位置","Appearance & Position"), symbol:"textformat.size")
        a.add(t("字号","Text size") + "  \(Int(prefs.size)) pt")
        a.add(t("放大","Larger"), symbol:"plus", enabled:prefs.size < 64) {
            self.prefs.size = min(64,self.prefs.size+2); self.apply()
        }
        a.add(t("缩小","Smaller"), symbol:"minus", enabled:prefs.size > 14) {
            self.prefs.size = max(14,self.prefs.size-2); self.apply()
        }
        let fonts = a.group(t("字体","Typeface"))
        fonts.add(t("系统粗体","System Bold"), checked:prefs.font.isEmpty) { self.prefs.font = ""; self.apply() }
        fonts.gap()
        for family in NSFontManager.shared.availableFontFamilies.sorted() {
            guard let font = NSFontManager.shared.font(withFamily:family, traits:.boldFontMask, weight:9, size:24)
                ?? NSFontManager.shared.font(withFamily:family, traits:[], weight:5, size:24) else { continue }
            fonts.add(family, checked:prefs.font == font.fontName) { self.prefs.font = font.fontName; self.apply() }
        }
        a.add(t("高亮颜色…","Highlight Color…")) { self.pick(true) }
        a.add(t("文字颜色…","Text Color…")) { self.pick(false) }
        a.gap()
        a.add(t("移回屏幕底部","Move to Bottom Center")) {
            self.prefs.center = nil; self.prefs.width = Preferences().width; self.apply()
        }
        a.add(t("恢复默认外观","Reset Appearance")) {
            let base = Preferences()
            self.prefs.size = base.size; self.prefs.font = ""
            self.prefs.highlight = base.highlight; self.prefs.text = base.text
            self.apply()
        }
    }

    func pick(_ highlight: Bool) {
        colorTarget = highlight
        let picker = NSColorPanel.shared
        picker.showsAlpha = false
        picker.color = prefs.color(highlight)
        picker.setTarget(self)
        picker.setAction(#selector(changeColor(_:)))
        NSApp.activate(ignoringOtherApps:true)
        picker.makeKeyAndOrderFront(nil)
    }
    @objc func changeColor(_ sender: NSColorPanel) {
        guard let color = sender.color.usingColorSpace(.sRGB) else { return }
        let rgb = [color.redComponent, color.greenComponent, color.blueComponent].map(Double.init)
        if colorTarget { prefs.highlight = rgb } else { prefs.text = rgb }
        apply()
    }
    func timing(_ m: NSMenu) {
        let menu = m.group(t("歌词时间","Lyrics Timing"), symbol:"clock")
        for global in [false,true] {
            let value = Double(global ? prefs.global : offset)/10
            let label = global ? t("所有歌曲","All songs") : t("当前歌曲","This song")
            let enabled = global || snapshot.track != nil
            let key = songKey
            let delta = global ? 1 : 5
            let amount = global ? "0.1" : "0.5"
            func shift(_ n: Int?) {
                if global { self.prefs.global = n.map { self.prefs.global + $0 } ?? Preferences().global }
                else if let n { self.prefs.offsets[key,default:0] += n }
                else { self.prefs.offsets.removeValue(forKey:key) }
                self.apply()
            }
            if global { menu.gap() }
            menu.add(label + String(format:"  %+.1f s",value))
            menu.add(t("提前 \(amount) 秒","\(amount) s earlier"), enabled:enabled) { shift(delta) }
            menu.add(t("延后 \(amount) 秒","\(amount) s later"), enabled:enabled) { shift(-delta) }
            menu.add(t("恢复默认","Reset"), enabled:enabled) { shift(nil) }
        }
    }

    func importLRC() {
        let key = songKey
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [UTType(filenameExtension:"lrc") ?? .plainText,.plainText]
        picker.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps:true)
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do {
            guard key == songKey, !key.isEmpty else {
                alert(t("歌曲已切换，请重新导入","Track changed. Please import again.")); return
            }
            let data = try Data(contentsOf:url,options:.mappedIfSafe)
            guard data.count < 2_000_000,
                  let text = String(data:data,encoding:.utf8) ?? String(data:data,encoding:.utf16),
                  let imported = Lyrics.parse(text,source:.local,match:url.lastPathComponent) else {
                alert(t("请使用带时间戳的 UTF-8 或 UTF-16 歌词","Choose a timestamped UTF-8 or UTF-16 LRC file.")); return
            }
            try Library.save(imported,key:key)
            lookup?.cancel(); lyrics = imported; state = .ready; render()
        } catch { alert(error.localizedDescription) }
    }

    func shortcut() {
        let dest = FileManager.default.urls(for:.desktopDirectory,in:.userDomainMask)[0].appendingPathComponent("Spotify Lyrics.app")
        do {
            if (try? FileManager.default.destinationOfSymbolicLink(atPath:dest.path)) != Bundle.main.bundleURL.path {
                try FileManager.default.createSymbolicLink(at:dest,withDestinationURL:Bundle.main.bundleURL)
            }
            NSWorkspace.shared.activateFileViewerSelecting([dest])
        } catch { alert(error.localizedDescription) }
    }
}
