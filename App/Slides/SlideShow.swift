import AppKit
import IOKit.pwr_mgt
import QuartzCore
import VofficeKit

/// The slide show (guide section 10.3): the slides full screen on one display, black outside the slide, with each
/// slide's own transition and animations from the core (`slideTransitionFrame`, `SlideTimeline`). With two displays,
/// the presenter display shows on the other one. Rehearse shows the presenter display in a window.
final class SlideShow: NSObject {
    /// One slide that plays (hidden slides are left out) with its animations laid out in time.
    struct Entry {
        let index: Int
        let slide: DeckSlide
        let timeline: SlideTimeline?
        var clicks: Int { Int(timeline?.clicks() ?? 0) }
    }

    /// A transition that is running: the slide that leaves as a picture, and the frame function's arguments.
    struct Running {
        let from: CGImage?
        let to: CGImage?
        let kind: UInt32
        let direction: UInt8
        let seconds: Double
        let start: Double
        let backwards: Bool
    }

    private(set) static var current: SlideShow?

    let deck: SlideDeck
    let entries: [Entry]
    let rehearse: Bool
    private(set) var position = 0
    /// The click whose animations play now (0: the animations that play when the slide opens).
    private(set) var click = 0
    private(set) var clickStart = CACurrentMediaTime()
    private(set) var running: Running?
    /// A black or white screen (B and W keys), or nil.
    private(set) var blank: NSColor?
    let startDate = Date()

    private var showWindow: NSWindow?
    private var presenterWindow: NSWindow?
    private var showView: SlideShowView?
    private var presenterView: PresenterView?
    private var link: CADisplayLink?
    private var sleepAssertion: IOPMAssertionID = 0
    private var cursorTimer: Timer?
    private var typedNumber = ""
    private var mouseMonitor: Any?
    private var clockTimer: Timer?

    init(deck: SlideDeck, from slideIndex: Int, rehearse: Bool) {
        self.deck = deck
        self.rehearse = rehearse
        var list: [Entry] = []
        for (i, s) in deck.slides.enumerated() where !s.hidden {
            let keys = s.shapes.compactMap { $0.key }.map { UInt32(bitPattern: $0) }
            let timeline = s.anims.isEmpty ? nil : SlideTimeline(anims: s.anims, allKeys: Array(Set(keys)))
            list.append(Entry(index: i, slide: s, timeline: timeline))
        }
        entries = list
        position = list.firstIndex(where: { $0.index >= slideIndex }) ?? 0
        super.init()
    }

    var entry: Entry? { entries.indices.contains(position) ? entries[position] : nil }

    // MARK: Start and end

    /// Plays `deck` from slide `index` (the first slide that is not hidden at or after it).
    static func play(_ deck: SlideDeck, from index: Int, rehearse: Bool = false) {
        current?.end()
        let show = SlideShow(deck: deck, from: index, rehearse: rehearse)
        guard !show.entries.isEmpty else {
            NSSound.beep()
            return
        }
        current = show
        show.start()
    }

    private func start() {
        let screens = NSScreen.screens
        let chosen = Self.presentationScreen()
        let other = screens.first { $0 != chosen }
        let usePresenter = UserDefaults.standard.bool(forKey: Prefs.usePresenterDisplay)

        if !rehearse {
            let view = SlideShowView(show: self)
            let window = ShowWindow(contentRect: chosen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.setFrame(chosen.frame, display: false)
            window.backgroundColor = .black
            window.level = .mainMenu + 1
            window.collectionBehavior = [.fullScreenPrimary, .canJoinAllSpaces]
            window.contentView = view
            window.isReleasedWhenClosed = false
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(view)
            showWindow = window
            showView = view
            if chosen == NSScreen.screens.first {
                NSApp.presentationOptions = [.hideDock, .hideMenuBar]
            }
            setAccessibilityAnnouncement()
        }
        if rehearse || (usePresenter && other != nil) {
            let view = PresenterView(show: self)
            let window: NSWindow
            if rehearse {
                window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760),
                                  styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
                window.title = "Rehearse Slideshow"
                window.center()
            } else {
                let screen = other!
                window = ShowWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                window.setFrame(screen.frame, display: false)
                window.level = .mainMenu + 1
            }
            window.backgroundColor = .black
            window.contentView = view
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.makeKeyAndOrderFront(nil)
            if rehearse || showWindow == nil { window.makeFirstResponder(view) }
            presenterWindow = window
            presenterView = view
            clockTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                self?.presenterView?.needsDisplay = true
            }
        }
        // The display does not go to sleep while the show runs.
        IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                    IOPMAssertionLevel(kIOPMAssertionLevelOn), "Voffice slide show" as CFString, &sleepAssertion)
        // The cursor hides after 2 s with no movement.
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            self?.armCursorTimer()
            return event
        }
        armCursorTimer()
        let anyView: NSView? = showView ?? presenterView
        link = anyView?.displayLink(target: self, selector: #selector(frame(_:)))
        link?.add(to: .main, forMode: .common)
        enter(position, transition: false, backwards: false)
    }

    /// Ends the show (Esc, Cmd+., or the End Show button).
    @objc func end() {
        link?.invalidate()
        link = nil
        cursorTimer?.invalidate()
        clockTimer?.invalidate()
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
        if sleepAssertion != 0 { IOPMAssertionRelease(sleepAssertion) }
        sleepAssertion = 0
        NSCursor.setHiddenUntilMouseMoves(false)
        NSApp.presentationOptions = []
        showWindow?.orderOut(nil)
        presenterWindow?.delegate = nil
        presenterWindow?.orderOut(nil)
        showWindow = nil
        presenterWindow = nil
        if Self.current === self { Self.current = nil }
    }

    /// The display the show plays on: the one picked in Play > Presentation Display, or the main display.
    static func presentationScreen() -> NSScreen {
        let name = UserDefaults.standard.string(forKey: "PresentationDisplay")
        return NSScreen.screens.first { $0.localizedName == name } ?? NSScreen.screens.first ?? NSScreen.main!
    }

    private func armCursorTimer() {
        cursorTimer?.invalidate()
        cursorTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { _ in
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }

    private func setAccessibilityAnnouncement() {
        guard let entry else { return }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: "Slide \(position + 1) of \(entries.count). \(Self.text(of: entry.slide))",
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    static func text(of slide: DeckSlide) -> String {
        slide.shapes.flatMap { $0.lines.map { $0.text } }.filter { !$0.isEmpty }.joined(separator: ". ")
    }

    // MARK: Moving through the show

    /// Next click, or the next slide.
    func next() {
        guard let entry else { return }
        blank = nil
        if running != nil { finishTransition() }
        if click < entry.clicks {
            click += 1
            clickStart = CACurrentMediaTime()
            resume()
        } else if position + 1 < entries.count {
            enter(position + 1, transition: true, backwards: false)
        } else {
            end()
        }
    }

    /// The previous slide, with all its animations done.
    func previous() {
        blank = nil
        if running != nil { finishTransition() }
        guard position > 0 else { return }
        enter(position - 1, transition: true, backwards: true)
    }

    func go(to slideNumber: Int) {
        let target = max(0, min(slideNumber - 1, entries.count - 1))
        enter(target, transition: false, backwards: false)
    }

    func toggleBlank(_ color: NSColor) {
        blank = blank == nil ? color : nil
        redraw()
    }

    private func enter(_ newPosition: Int, transition: Bool, backwards: Bool) {
        let leaving = entry
        let fromImage = transition ? image(of: position, click: click, ms: .max) : nil
        position = newPosition
        click = backwards ? (entry?.clicks ?? 0) : 0
        clickStart = CACurrentMediaTime()
        running = nil
        if transition, let t = transitionInfo(backwards ? leaving?.slide : entry?.slide), t.seconds > 0 {
            let toImage = image(of: position, click: click, ms: backwards ? .max : 0)
            running = Running(from: fromImage, to: toImage, kind: t.kind, direction: t.direction, seconds: t.seconds,
                              start: CACurrentMediaTime(), backwards: backwards)
        } else if backwards {
            // Going back shows the slide with all its animations done.
            clickStart = -1_000_000
        }
        setAccessibilityAnnouncement()
        presenterView?.needsDisplay = true
        resume()
    }

    private func finishTransition() {
        let back = running?.backwards ?? false
        running = nil
        clickStart = back ? -1_000_000 : CACurrentMediaTime()
    }

    /// The transition into a slide as it plays: its kind, direction and length. Random picks a kind; with Reduce
    /// Motion (and the setting on) a moving transition plays as a fade. Morph plays as a fade for now.
    private func transitionInfo(_ slide: DeckSlide?) -> (kind: UInt32, direction: UInt8, seconds: Double)? {
        guard let slide else { return nil }
        let fx = slide.fx ?? (slide.transition > 0
            ? SlideTransition(kind: UInt32(slide.transition), durationMs: 0, direction: 0, advanceAfterMs: nil) : nil)
        guard var t = fx, t.kind != 0, t.kind != 9 else { return nil }
        if t.kind == 11 {
            let kinds: [UInt32] = [1, 2, 3, 4, 5, 7, 8, 10]
            t.kind = kinds.randomElement() ?? 1
            t.direction = t.kind == 8 ? UInt8.random(in: 0...1) : UInt8.random(in: 0...3)
        }
        if t.kind == 6 { t.kind = 1 }
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            && UserDefaults.standard.bool(forKey: Prefs.fadeWhenReduceMotion)
        if reduce { t.kind = 1 }
        let ms = t.durationMs > 0 ? t.durationMs : slideTransitionDefaultMs(kind: t.kind)
        return (t.kind, t.direction, Double(ms) / 1000)
    }

    // MARK: Frames

    private func resume() {
        link?.isPaused = false
        redraw()
    }

    private func redraw() {
        showView?.needsDisplay = true
        presenterView?.needsDisplay = true
    }

    @objc private func frame(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        if let r = running, now - r.start >= r.seconds { finishTransition() }
        redraw()
        guard let entry else { return }
        let elapsed = (now - clickStart) * 1000
        let animating = running != nil || elapsed < Double(entry.timeline?.clickDurationMs(click: UInt32(click)) ?? 0)
        // A slide that advances by itself after a time, once its last click is done.
        if !animating, clickStart > 0, click >= entry.clicks, let after = entry.slide.fx?.advanceAfterMs.map({ Double($0) }),
           elapsed >= Double(entry.timeline?.clickDurationMs(click: UInt32(click)) ?? 0) + after {
            next()
            return
        }
        if !animating && entry.slide.fx?.advanceAfterMs == nil { link.isPaused = true }
    }

    /// The progress of the running transition, 0 to 1.
    var transitionProgress: Float {
        guard let r = running else { return 1 }
        return Float(min(max((CACurrentMediaTime() - r.start) / r.seconds, 0), 1))
    }

    /// The look of the animated shapes of the slide now.
    func states(position p: Int, click c: Int, ms: UInt32? = nil) -> [Int32: SlideShapeState] {
        guard entries.indices.contains(p), let timeline = entries[p].timeline else { return [:] }
        let t: UInt32
        if let ms { t = ms } else {
            let elapsed = (CACurrentMediaTime() - clickStart) * 1000
            t = elapsed <= 0 ? 0 : UInt32(min(elapsed, Double(UInt32.max)))
        }
        var out: [Int32: SlideShapeState] = [:]
        for s in timeline.stateAt(click: UInt32(c), tMs: t) { out[Int32(bitPattern: s.key)] = s }
        return out
    }

    /// The current look of the slide on show: still while a transition runs, then animating.
    func currentStates() -> [Int32: SlideShapeState] {
        if running != nil { return states(position: position, click: click, ms: running?.backwards == true ? .max : 0) }
        return states(position: position, click: click)
    }

    /// A picture of slide `p` at click `c`, `ms` after the click.
    func image(of p: Int, click c: Int, ms: UInt32, pixelWidth: Int? = nil) -> CGImage? {
        guard entries.indices.contains(p) else { return nil }
        let width = pixelWidth ?? Int((showWindow?.screen?.frame.width ?? 1920) * (showWindow?.backingScaleFactor ?? 2))
        let aspect = CGFloat(max(deck.hPt, 1)) / CGFloat(max(deck.wPt, 1))
        let pw = max(1, width), ph = max(1, Int((CGFloat(pw) * aspect).rounded()))
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(ph))
        ctx.scaleBy(x: 1, y: -1)
        SlideRenderer.draw(entries[p].slide, wPt: deck.wPt, in: ctx, size: CGSize(width: pw, height: ph),
                           states: states(position: p, click: c, ms: ms))
        return ctx.makeImage()
    }

    // MARK: Keys (both windows)

    /// Keys of the slide show (as in Keynote and PowerPoint). Returns false for a key it does not use.
    func handle(_ event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "." {
            end()
            return true
        }
        switch event.specialKey {
        case .rightArrow, .downArrow, .pageDown, .carriageReturn, .enter:
            if !typedNumber.isEmpty, event.specialKey == .carriageReturn || event.specialKey == .enter {
                go(to: Int(typedNumber) ?? 1)
                typedNumber = ""
            } else {
                next()
            }
            return true
        case .leftArrow, .upArrow, .pageUp, .delete:
            previous()
            return true
        case .home:
            go(to: 1)
            return true
        case .end:
            go(to: entries.count)
            return true
        default:
            break
        }
        guard let chars = event.charactersIgnoringModifiers?.lowercased(), let ch = chars.first else { return false }
        switch ch {
        case "\u{1b}": end()
        case " ", "n": next()
        case "p": previous()
        case "b", ".": toggleBlank(.black)
        case "w", ",": toggleBlank(.white)
        case "0"..."9": typedNumber.append(ch)
        default: return false
        }
        return true
    }

    /// Time since the show started, as "12:05".
    var elapsedText: String {
        let s = Int(Date().timeIntervalSince(startDate))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60)
    }
}

extension SlideShow: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) { end() }
}

/// A borderless window that can be key (it takes the keys of the show).
final class ShowWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Draws a slide fitted in `rect` with the frame of a transition, or live with its animations.
enum SlideStage {
    static func fit(_ bounds: NSRect, aspect: CGFloat) -> NSRect {
        var w = bounds.width, h = w * aspect
        if h > bounds.height { h = bounds.height; w = h / aspect }
        return NSRect(x: bounds.midX - w / 2, y: bounds.midY - h / 2, width: w, height: h).integral
    }

    static func draw(_ show: SlideShow, in rect: NSRect, ctx: CGContext) {
        if let blank = show.blank {
            ctx.setFillColor(blank.cgColor)
            ctx.fill(rect)
            return
        }
        if let r = show.running {
            let p = show.transitionProgress
            let frame = slideTransitionFrame(kind: r.kind, direction: r.direction, progress: r.backwards ? 1 - p : p)
            // Backwards, the frame runs in reverse with the roles of the two slides swapped.
            let outgoing = r.backwards ? r.to : r.from
            let incoming = r.backwards ? r.from : r.to
            let layers: [(CGImage?, SlideLayer)] = frame.incomingOnTop
                ? [(outgoing, frame.outgoing), (incoming, frame.incoming)]
                : [(incoming, frame.incoming), (outgoing, frame.outgoing)]
            for (image, layer) in layers {
                if let image { drawLayer(image, layer, in: rect, ctx: ctx) }
            }
            return
        }
        guard let entry = show.entry else { return }
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.translateBy(x: rect.minX, y: rect.minY)
        SlideRenderer.draw(entry.slide, wPt: show.deck.wPt, in: ctx, size: rect.size, states: show.currentStates())
        ctx.restoreGState()
    }

    static func drawLayer(_ image: CGImage, _ l: SlideLayer, in rect: NSRect, ctx: CGContext) {
        guard l.opacity > 0 else { return }
        ctx.saveGState()
        let clip = CGRect(x: rect.minX + CGFloat(l.clipL) * rect.width, y: rect.minY + CGFloat(l.clipT) * rect.height,
                          width: CGFloat(l.clipR - l.clipL) * rect.width, height: CGFloat(l.clipB - l.clipT) * rect.height)
        ctx.clip(to: rect)
        ctx.translateBy(x: CGFloat(l.dx) * rect.width, y: CGFloat(l.dy) * rect.height)
        ctx.translateBy(x: rect.midX, y: rect.midY)
        ctx.scaleBy(x: CGFloat(l.scale), y: CGFloat(l.scale))
        ctx.translateBy(x: -rect.midX, y: -rect.midY)
        ctx.clip(to: clip)
        ctx.setAlpha(CGFloat(l.opacity))
        // The view is flipped: draw the picture upright.
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }
}

/// The audience screen: the slide on black.
final class SlideShowView: NSView {
    weak var show: SlideShow?

    init(show: SlideShow) {
        self.show = show
        super.init(frame: .zero)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Slide show")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()
        guard let show, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let aspect = CGFloat(max(show.deck.hPt, 1)) / CGFloat(max(show.deck.wPt, 1))
        SlideStage.draw(show, in: SlideStage.fit(bounds, aspect: aspect), ctx: ctx)
    }

    override func keyDown(with event: NSEvent) {
        if show?.handle(event) != true { super.keyDown(with: event) }
    }

    override func mouseUp(with event: NSEvent) { show?.next() }
    override func rightMouseUp(with event: NSEvent) { show?.previous() }
}

/// The presenter display (guide 10.3): the current slide large on the left, the next slide on the right, the notes
/// under it in Atkinson 18 pt (Cmd+ and Cmd- change the size), the time and the clock in Paper Mono 28 pt, the slide
/// number, and an End Show button. Nothing is cut at any size: the notes scroll.
final class PresenterView: NSView {
    weak var show: SlideShow?
    private let notes = NSTextView()
    private let notesScroll = NSScrollView()
    private let endButton = NSButton(title: "End Show", target: nil, action: nil)
    private var notesSize: CGFloat = 18
    private var shownNotesFor = -1
    private var nextImage: (key: String, image: CGImage?)?

    init(show: SlideShow) {
        self.show = show
        super.init(frame: .zero)
        notes.isEditable = false
        notes.drawsBackground = false
        notes.textColor = .white
        notes.textContainerInset = NSSize(width: 4, height: 4)
        notes.isVerticallyResizable = true
        notes.autoresizingMask = [.width]
        notes.textContainer?.widthTracksTextView = true
        notesScroll.documentView = notes
        notesScroll.drawsBackground = false
        notesScroll.hasVerticalScroller = true
        notesScroll.autohidesScrollers = true
        endButton.bezelStyle = .push
        endButton.target = show
        endButton.action = #selector(SlideShow.end)
        endButton.keyEquivalent = ""
        addSubview(notesScroll)
        addSubview(endButton)
        setAccessibilityLabel("Presenter display")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    private var layoutRects: (current: NSRect, next: NSRect, notes: NSRect, bar: NSRect) {
        let m: CGFloat = 28
        let bar = NSRect(x: 0, y: bounds.maxY - 64, width: bounds.width, height: 64)
        let top = NSRect(x: m, y: m + 48, width: bounds.width - 2 * m, height: bar.minY - m - 48 - 12)
        let left = NSRect(x: top.minX, y: top.minY, width: top.width * 0.62, height: top.height)
        let rightX = left.maxX + m
        let right = NSRect(x: rightX, y: top.minY, width: top.maxX - rightX, height: top.height)
        let next = NSRect(x: right.minX, y: right.minY, width: right.width, height: right.width * 9 / 16)
        let notes = NSRect(x: right.minX, y: next.maxY + 36, width: right.width, height: max(40, right.maxY - next.maxY - 36))
        return (left, next, notes, bar)
    }

    override func layout() {
        super.layout()
        let r = layoutRects
        notesScroll.frame = r.notes
        endButton.sizeToFit()
        endButton.frame.origin = NSPoint(x: r.bar.maxX - endButton.frame.width - 28, y: r.bar.midY - endButton.frame.height / 2)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()
        guard let show, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let r = layoutRects
        let aspect = CGFloat(max(show.deck.hPt, 1)) / CGFloat(max(show.deck.wPt, 1))
        let mono = BrandFont.font(BrandFont.paperMono, size: 28, weight: 500)
        let label = BrandFont.font(BrandFont.paperMono, size: 13, weight: 500)
        let white: [NSAttributedString.Key: Any] = [.font: mono, .foregroundColor: NSColor.white]
        let grey: [NSAttributedString.Key: Any] = [.font: label, .foregroundColor: NSColor(white: 0.7, alpha: 1)]

        // Time since the start, the clock, the slide number.
        (show.elapsedText as NSString).draw(at: NSPoint(x: 28, y: 18), withAttributes: white)
        let clock = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .short) as NSString
        let cw = clock.size(withAttributes: white).width
        clock.draw(at: NSPoint(x: bounds.midX - cw / 2, y: 18), withAttributes: white)
        let number = "\(show.position + 1) / \(show.entries.count)" as NSString
        let nw = number.size(withAttributes: white).width
        number.draw(at: NSPoint(x: bounds.maxX - 28 - nw, y: 18), withAttributes: white)

        // The current slide, live.
        let current = SlideStage.fit(r.current, aspect: aspect)
        SlideStage.draw(show, in: current, ctx: ctx)
        // The next slide (or the next click of this slide), as a picture.
        ("NEXT" as NSString).draw(at: NSPoint(x: r.next.minX, y: r.next.minY - 20), withAttributes: grey)
        let nextRect = SlideStage.fit(r.next, aspect: aspect)
        // The next step: the next click of this slide, or the next slide. Drawn once for each step.
        let hasClick = (show.entry.map { show.click < $0.clicks }) ?? false
        let key = "\(show.position)/\(show.click)/\(Int(nextRect.width))"
        if nextImage?.key != key {
            let width = Int(nextRect.width * (window?.backingScaleFactor ?? 2))
            let image = hasClick ? show.image(of: show.position, click: show.click + 1, ms: .max, pixelWidth: width)
                : show.position + 1 < show.entries.count ? show.image(of: show.position + 1, click: 0, ms: 0, pixelWidth: width) : nil
            nextImage = (key, image)
        }
        if let image = nextImage?.image {
            drawImage(image, in: nextRect, ctx: ctx)
        } else {
            NSColor(white: 0.15, alpha: 1).setFill()
            nextRect.fill()
            ("End of show" as NSString).draw(at: NSPoint(x: nextRect.minX + 12, y: nextRect.minY + 12), withAttributes: grey)
        }
        ("NOTES" as NSString).draw(at: NSPoint(x: r.notes.minX, y: r.notes.minY - 20), withAttributes: grey)
        if shownNotesFor != show.position {
            shownNotesFor = show.position
            notes.string = show.entry?.slide.notes ?? ""
            notes.font = BrandFont.font(BrandFont.atkinson, size: notesSize, weight: 400)
            notes.textColor = .white
            notes.scroll(.zero)
        }
    }

    private func drawImage(_ image: CGImage, in rect: NSRect, ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command), let c = event.charactersIgnoringModifiers {
            if c == "=" || c == "+" { setNotesSize(notesSize + 2); return }
            if c == "-" { setNotesSize(notesSize - 2); return }
        }
        if show?.handle(event) != true { super.keyDown(with: event) }
    }

    private func setNotesSize(_ size: CGFloat) {
        notesSize = min(max(size, 12), 48)
        notes.font = BrandFont.font(BrandFont.atkinson, size: notesSize, weight: 400)
    }

    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if layoutRects.current.contains(p) { show?.next() }
    }
}
