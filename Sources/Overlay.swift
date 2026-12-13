import AppKit

struct Preferences: Codable {
    var zh = Locale.preferredLanguages.first?.hasPrefix("zh") ?? true
    var size: CGFloat = 30
    var width: CGFloat = 680
    var center: CGPoint?
    var locked = false
    var second = true
    var translate = false
    var highlight = [0.118, 0.86, 0.4]
    var text = [1.0, 1.0, 1.0]
    var font = ""
    var global = 4  // tenths of a second
    var offsets = [String: Int]()
    var source: Source?

    static func load() -> Self {
        if let data = UserDefaults.standard.data(forKey: "preferences"),
           let prefs = try? JSONDecoder().decode(Self.self, from: data) { return prefs }
        return Self()
    }
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: "preferences") }
    func t(_ chinese: String, _ english: String) -> String { zh ? chinese : english }
    var height: CGFloat { ceil(58 + size * (second ? 2.35 : 1.4)) }
    func color(_ active: Bool) -> NSColor {
        let c = active ? highlight : text
        guard c.count == 3 else { return .white }
        return NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1)
    }
    func typeface(_ point: CGFloat) -> NSFont {
        if !font.isEmpty, let custom = NSFont(name: font, size: point) { return custom }
        return NSFont.systemFont(ofSize: point, weight: .bold)
    }
}

struct Display: Equatable {
    var main = ""
    var sub = ""
    var current = false
    var translated = false
    var playing = false
    var paused = false
}

final class Overlay: NSView {
    enum Action: CaseIterable { case previous, toggle, next, lock, settings, hide }
    var action: ((Action) -> Void)?
    var moved: ((NSRect) -> Void)?
    var settings: (() -> Void)?
    var prefs = Preferences() { didSet { needsDisplay = true; updatePointer() } }
    var display = Display() { didSet { if oldValue != display { needsDisplay = true } } }
    private var hover = false { didSet { if hover != oldValue { needsDisplay = true } } }
    private var hot: Action? { didSet { if hot != oldValue { needsDisplay = true } } }
    private var drag: (start: CGPoint, frame: NSRect, edge: Int)?
    private var pressed: Action?
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func box(_ a: Action) -> NSRect {
        let center: CGFloat
        switch a {
        case .previous: center = bounds.midX - 45
        case .toggle: center = bounds.midX
        case .next: center = bounds.midX + 45
        case .lock: center = prefs.locked ? bounds.midX : bounds.width - 96
        case .settings: center = bounds.width - 61
        case .hide: center = bounds.width - 26
        }
        return NSRect(x: center-16, y: 8, width: 32, height: 32)
    }
    private func hit(_ p: CGPoint) -> Action? {
        Action.allCases.first { (!prefs.locked || $0 == .lock) && box($0).contains(p) }
    }
    func updatePointer() {
        guard let window, window.isVisible else { return }
        let p = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        hover = bounds.contains(p) || drag != nil
        hot = hover ? hit(p) : nil
        let through = prefs.locked && hot != .lock
        if window.ignoresMouseEvents != through { window.ignoresMouseEvents = through }
    }
    override func resetCursorRects() {
        if !prefs.locked {
            addCursorRect(bounds, cursor: .openHand)
            for x in [0, bounds.width - 10] {
                addCursorRect(NSRect(x: x, y: 0, width: 10, height: bounds.height), cursor: .resizeLeftRight)
            }
        }
        for a in Action.allCases where !prefs.locked || a == .lock { addCursorRect(box(a), cursor: .pointingHand) }
    }
    override func rightMouseDown(with event: NSEvent) { settings?() }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { settings?(); return }
        let point = convert(event.locationInWindow, from: nil)
        pressed = hit(point)
        guard pressed == nil, !prefs.locked, let window else { return }
        let edge = point.x < 10 ? -1 : (point.x > bounds.width - 10 ? 1 : 0)
        drag = (NSEvent.mouseLocation, window.frame, edge)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let drag, let window else { return }
        let mouse = NSEvent.mouseLocation
        let dx = mouse.x - drag.start.x
        var frame = drag.frame
        if drag.edge == 0 {
            frame.origin.x += dx
            frame.origin.y += mouse.y - drag.start.y
        } else {
            let limit = window.screen?.visibleFrame.width ?? 1600
            frame.size.width = min(limit, max(380, frame.width + dx * CGFloat(drag.edge)))
            if drag.edge < 0 { frame.origin.x = drag.frame.maxX - frame.width }
        }
        window.setFrame(frame, display: true)
    }
    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil; drag = nil }
        if let pressed, hit(convert(event.locationInWindow, from: nil)) == pressed { action?(pressed) }
        if drag != nil, let window { moved?(window.frame) }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill(using: .copy)
        if !prefs.locked {
            let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 18, yRadius: 18)
            NSColor(srgbRed: 0.045, green: 0.055, blue: 0.075, alpha: hover ? 0.84 : 0.005).setFill()
            shape.fill()
            if hover {
                NSColor.white.withAlphaComponent(0.17).setStroke()
                shape.stroke()
                symbol("waveform", in: NSRect(x: 14,y: 8,width: 32,height: 32), size: 17, tint: prefs.color(true))
                for x in [6.0, Double(bounds.width)-7.5] {
                    NSColor.white.withAlphaComponent(0.25).setFill()
                    NSBezierPath(roundedRect: NSRect(x: x, y: bounds.midY-10, width: 2, height: 20), xRadius: 1, yRadius: 1).fill()
                }
            }
        }
        if hover {
            for a in Action.allCases where !prefs.locked || a == .lock {
                let r = box(a)
                let name: String
                switch a {
                case .previous: name = "backward.end.fill"
                case .next: name = "forward.end.fill"
                case .toggle: name = display.playing ? "pause.fill" : "play.fill"
                case .lock: name = prefs.locked ? "lock.open.fill" : "lock.open"
                case .settings: name = "gearshape"
                case .hide: name = "xmark"
                }
                if a == .toggle || hot == a || prefs.locked {
                    let bg: NSColor = a == .toggle ? (hot == a ? .white : prefs.color(true)) :
                        (prefs.locked ? .black.withAlphaComponent(0.85) : .white.withAlphaComponent(0.18))
                    bg.setFill()
                    NSBezierPath(ovalIn: r).fill()
                }
                symbol(name, in: r, size: a == .toggle ? 14 : 15, tint: a == .toggle ? .black : .white)
            }
        }
        let h = prefs.size * 1.4
        let alpha: CGFloat = display.paused && !hover ? 0.66 : 1
        let first = NSRect(x: 20, y: 45, width: bounds.width-40, height: h)
        drawLine(display.main, in: first, size: prefs.size, color: prefs.color(display.current), alpha: alpha)
        if prefs.second {
            let second = NSRect(x: 20, y: first.maxY, width: first.width, height: prefs.size * 0.95)
            drawLine(display.sub, in: second, size: prefs.size * 0.66, color: prefs.color(false),
                     alpha: alpha * (display.translated ? 0.96 : 0.78))
        }
    }

    private func symbol(_ name: String, in rect: NSRect, size: CGFloat, tint: NSColor) {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
            .applying(.init(paletteColors: [tint]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return }
        let box = NSRect(x: rect.midX-image.size.width/2, y: rect.midY-image.size.height/2,
                         width: image.size.width, height: image.size.height)
        image.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    private func drawLine(_ text: String, in area: NSRect, size: CGFloat, color: NSColor, alpha: CGFloat) {
        guard !text.isEmpty else { return }
        let string = text as NSString
        var font = prefs.typeface(size)
        let natural = string.size(withAttributes: [.font:font]).width
        if natural > area.width { font = prefs.typeface(max(11, size * area.width/natural)) }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        let metrics = string.size(withAttributes: [.font:font])
        let frame = NSRect(x: area.minX, y: floor(area.midY - metrics.height/2),
                           width: area.width, height: ceil(metrics.height)+2)
        let shadow = NSShadow()
        shadow.shadowOffset = .init(width: 0, height: -1.5)
        shadow.shadowBlurRadius = 3
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.88 * alpha)
        let attrs: [NSAttributedString.Key:Any] = [.font:font, .paragraphStyle:style,
            .foregroundColor:color.withAlphaComponent(alpha), .strokeWidth: -6,
            .strokeColor:NSColor.black.withAlphaComponent(0.84 * alpha), .shadow:shadow]
        string.draw(in: frame, withAttributes: attrs)
        string.draw(in: frame, withAttributes: [.font:font, .paragraphStyle:style,
                                               .foregroundColor:color.withAlphaComponent(alpha)])
    }

    func renderTest(hovered: Bool, to url: URL) throws {
        hover = hovered
        guard let bitmap = bitmapImageRepForCachingDisplay(in: bounds) else { throw LookupError.invalid }
        cacheDisplay(in: bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }
}
