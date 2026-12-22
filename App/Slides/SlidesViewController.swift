import AppKit
import SwiftUI
import VofficeKit

/// The slide canvas: the selected slide on the desk, fitted with 32 pt around it (guide section 10.3).
final class SlidesViewController: NSViewController, NSTextViewDelegate {
    let document: SlidesDocument
    let canvas = SlideCanvasView()
    let notes = NSTextView(usingTextLayoutManager: true)
    let notesScroll = NSScrollView()

    init(document: SlidesDocument) {
        self.document = document
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        let split = NSSplitView()
        split.isVertical = false
        split.dividerStyle = .thin
        canvas.document = document
        notes.isRichText = false
        notes.font = BrandFont.font(BrandFont.atkinson, size: 13, weight: 400)
        notes.textContainerInset = NSSize(width: 12, height: 10)
        notes.delegate = self
        notes.isAutomaticQuoteSubstitutionEnabled = true
        notes.setAccessibilityLabel("Presenter notes")
        notes.autoresizingMask = [.width]
        notesScroll.documentView = notes
        notesScroll.hasVerticalScroller = true
        notesScroll.autohidesScrollers = true
        split.addArrangedSubview(canvas)
        split.addArrangedSubview(notesScroll)
        split.setHoldingPriority(.defaultLow, forSubviewAt: 0)
        split.setHoldingPriority(.defaultHigh, forSubviewAt: 1)
        notesScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 60).isActive = true
        split.autosaveName = "VofficeSlidesNotes"
        view = split
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .vofficeSlideSelected, object: document)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .vofficeDocumentChanged, object: document)
        refresh()
    }

    @objc func refresh() {
        canvas.needsDisplay = true
        canvas.updateAccessibility()
        let i = document.currentSlide
        let text = document.deck.slides.indices.contains(i) ? document.deck.slides[i].notes : ""
        if notes.string != text, view.window?.firstResponder !== notes { notes.string = text }
    }

    /// View > Show Presenter Notes.
    @objc func togglePresenterNotes(_ sender: Any?) {
        notesScroll.isHidden.toggle()
    }

    private var notesPending = false

    func textDidChange(_ notification: Notification) {
        guard !notesPending else { return }
        notesPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.commitNotes() }
    }

    func textDidEndEditing(_ notification: Notification) { commitNotes() }

    /// Writes the notes of the current slide into the deck, as one undoable step.
    func commitNotes() {
        notesPending = false
        let i = document.currentSlide
        guard document.deck.slides.indices.contains(i), let handle = document.slides?.handle else { return }
        let old = document.deck.slides[i].notes
        let new = notes.string
        guard old != new else { return }
        document.setNotes(slide: i, old: old, new: new, handle: handle)
    }

    // Slide > Next Slide and Previous Slide (Page Down and Page Up).
    @objc func nextSlide(_ sender: Any?) {
        document.currentSlide = min(document.currentSlide + 1, max(0, document.deck.slides.count - 1))
    }

    @objc func previousSlide(_ sender: Any?) {
        document.currentSlide = max(document.currentSlide - 1, 0)
    }
}

final class SlideCanvasView: NSView {
    weak var document: SlidesDocument? {
        didSet {
            if let document {
                NotificationCenter.default.addObserver(self, selector: #selector(slideSelected), name: .vofficeSlideSelected, object: document)
            }
        }
    }
    /// The shape selected on the slide (an index into its shapes).
    var selectedShape: Int? { didSet { needsDisplay = true } }
    private var popover: NSPopover?
    /// Kept while the popover is open (the popover holds its delegate weakly).
    private var popoverModel: SlideTextModel?

    @objc private func slideSelected() { selectedShape = nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Where the slide lands in the view.
    func slideRect() -> NSRect {
        guard let deck = document?.deck else { return .zero }
        let box = bounds.insetBy(dx: 32, dy: 32)
        let aspect = CGFloat(max(deck.wPt, 1)) / CGFloat(max(deck.hPt, 1))
        let w = min(box.width, box.height * aspect)
        let h = w / aspect
        return NSRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h).integral
    }

    override func draw(_ dirtyRect: NSRect) {
        Palette.desk.setFill()
        dirtyRect.fill()
        guard let document, document.deck.slides.indices.contains(document.currentSlide),
              let ctx = NSGraphicsContext.current?.cgContext else { return }
        let rect = slideRect()
        guard rect.width > 4, rect.height > 4 else { return }
        // The page edge: 1 pt rule and a small shadow under the slide (guide 5.4).
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.shadowBlurRadius = 3
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.1)
        shadow.set()
        NSColor.white.setFill()
        rect.fill()
        NSGraphicsContext.restoreGraphicsState()
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.minY)
        ctx.clip(to: CGRect(origin: .zero, size: rect.size))
        SlideRenderer.draw(document.deck.slides[document.currentSlide], wPt: document.deck.wPt, in: ctx, size: rect.size)
        ctx.restoreGState()
        Palette.rule.setStroke()
        NSBezierPath(rect: rect.insetBy(dx: -0.5, dy: -0.5)).stroke()
        if let i = selectedShape, let box = shapeRect(i) {
            // System-style handles: 8 pt white squares with an accent edge.
            NSColor.controlAccentColor.setStroke()
            let frame = NSBezierPath(rect: box)
            frame.lineWidth = 1
            frame.stroke()
            for x in [box.minX, box.midX, box.maxX] {
                for y in [box.minY, box.midY, box.maxY] where !(x == box.midX && y == box.midY) {
                    let handle = NSRect(x: x - 4, y: y - 4, width: 8, height: 8)
                    NSColor.white.setFill()
                    handle.fill()
                    NSBezierPath(rect: handle).stroke()
                }
            }
        }
    }

    /// A shape's box in the view.
    func shapeRect(_ i: Int) -> NSRect? {
        guard let document, document.deck.slides.indices.contains(document.currentSlide) else { return nil }
        let shapes = document.deck.slides[document.currentSlide].shapes
        guard shapes.indices.contains(i) else { return nil }
        let s = shapes[i], r = slideRect()
        return NSRect(x: r.minX + CGFloat(s.x) * r.width, y: r.minY + CGFloat(s.y) * r.height,
                      width: CGFloat(s.w) * r.width, height: CGFloat(s.h) * r.height)
    }

    /// The top shape under a point.
    func shapeAt(_ p: NSPoint) -> Int? {
        guard let document, document.deck.slides.indices.contains(document.currentSlide) else { return nil }
        let count = document.deck.slides[document.currentSlide].shapes.count
        for i in stride(from: count - 1, through: 0, by: -1) {
            if let r = shapeRect(i), r.insetBy(dx: -3, dy: -3).contains(p) { return i }
        }
        return nil
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow, from: nil)
        selectedShape = shapeAt(p)
        if event.clickCount == 2, let i = selectedShape { editText(i) }
    }

    /// Edits the text of a shape, one field for each paragraph (as on Android), in a popover beside it.
    func editText(_ i: Int) {
        guard let document, let box = shapeRect(i) else { return }
        let shape = document.deck.slides[document.currentSlide].shapes[i]
        let lines = shape.lines.compactMap { l in l.refId.map { (ref: $0, text: l.text) } }
        guard !lines.isEmpty else { NSSound.beep(); return }
        // The typed text is kept when the popover closes in any way but Cancel (Esc): a click outside it, Done or
        // Return (review 1, R1-2: a click outside lost the text).
        let model = SlideTextModel(lines: lines.map { SlideTextEditor.Line(ref: $0.ref, text: $0.text) })
        let old = Dictionary(uniqueKeysWithValues: lines.map { ($0.ref, $0.text) })
        model.commit = { [weak document] in
            guard let document else { return }
            let changed = Dictionary(uniqueKeysWithValues: model.lines.map { ($0.ref, $0.text) })
            let new = changed.filter { old[$0.key] != $0.value }
            if !new.isEmpty { document.setTexts(new, old: old.filter { new[$0.key] != nil }) }
        }
        let pop = NSPopover()
        pop.behavior = .semitransient
        pop.delegate = model
        pop.contentViewController = NSHostingController(rootView: SlideTextEditor(model: model) { [weak self] in
            self?.popover?.close()
        })
        pop.show(relativeTo: box, of: self, preferredEdge: .maxX)
        popover = pop
        popoverModel = model
    }

    func updateAccessibility() {
        guard let document else { return }
        let count = document.deck.slides.count
        let i = document.currentSlide
        var label = "Slide \(i + 1) of \(count)"
        if document.deck.slides.indices.contains(i),
           let title = document.deck.slides[i].shapes.first(where: { !$0.lines.isEmpty })?.lines.first?.text, !title.isEmpty {
            label += ", \(title)"
        }
        setAccessibilityLabel(label)
    }

    override func keyDown(with event: NSEvent) {
        guard let document else { return super.keyDown(with: event) }
        switch event.specialKey {
        case .pageDown, .downArrow, .rightArrow:
            document.currentSlide = min(document.currentSlide + 1, max(0, document.deck.slides.count - 1))
        case .pageUp, .upArrow, .leftArrow:
            document.currentSlide = max(document.currentSlide - 1, 0)
        default: super.keyDown(with: event)
        }
    }
}

/// The slide navigator (sidebar): thumbnails 160 pt wide with the slide number in Paper Mono; hidden slides at 40 %.
final class SlideNavigatorController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    let document: SlidesDocument
    let table = NSTableView()
    private var thumbs: [Int: NSImage] = [:]
    /// The slides that the thumbnails show, to drop only the thumbnails of changed slides (review 1, R2-12).
    private var shown: [DeckSlide] = []
    private var pending = Set<Int>()
    private let renderQueue = DispatchQueue(label: "voffice.slide-thumbnails", qos: .userInitiated)

    init(document: SlidesDocument) {
        self.document = document
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        let scroll = NSScrollView()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("slide"))
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .sourceList
        table.rowHeight = thumbHeight + 12
        table.dataSource = self
        table.delegate = self
        table.allowsEmptySelection = false
        table.setAccessibilityLabel("Slides")
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        view = scroll
        NotificationCenter.default.addObserver(self, selector: #selector(selectionFromDocument), name: .vofficeSlideSelected, object: document)
        NotificationCenter.default.addObserver(self, selector: #selector(deckChanged), name: .vofficeDocumentChanged, object: document)
        table.reloadData()
        selectionFromDocument()
    }

    var thumbHeight: CGFloat {
        let deck = document.deck
        return 160 * CGFloat(max(deck.hPt, 1)) / CGFloat(max(deck.wPt, 1))
    }

    @objc func deckChanged() {
        let slides = document.deck.slides
        // Notes do not change a thumbnail; a slide whose shapes, background or hidden state changed is drawn again.
        func look(_ s: DeckSlide) -> DeckSlide {
            DeckSlide(shapes: s.shapes, bg: s.bg, notes: "", transition: 0, hidden: s.hidden, fx: nil, anims: [])
        }
        if slides.count != shown.count {
            thumbs.removeAll()
        } else {
            for i in slides.indices where look(slides[i]) != look(shown[i]) { thumbs[i] = nil }
        }
        let changed = slides.count != shown.count || slides.indices.contains { thumbs[$0] == nil }
        shown = slides
        table.rowHeight = thumbHeight + 12
        if changed { table.reloadData() }
        selectionFromDocument()
    }

    @objc func selectionFromDocument() {
        let i = document.currentSlide
        if table.selectedRow != i, i < table.numberOfRows {
            table.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false)
            table.scrollRowToVisible(i)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { document.deck.slides.count }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if table.selectedRow >= 0, table.selectedRow != document.currentSlide { document.currentSlide = table.selectedRow }
    }

    /// The thumbnail of slide `i`, or nil while it is drawn off the main thread (the row is reloaded when it is ready).
    func thumbnail(_ i: Int) -> NSImage? {
        if let t = thumbs[i] { return t }
        let deck = document.deck
        guard deck.slides.indices.contains(i), !pending.contains(i) else { return nil }
        pending.insert(i)
        let slide = deck.slides[i]
        let size = NSSize(width: 160, height: thumbHeight)
        let scale = view.window?.backingScaleFactor ?? 2
        renderQueue.async { [weak self] in
            let cg = SlideRenderer.image(slide, deck: deck, pixelWidth: Int(160 * scale))
            DispatchQueue.main.async {
                guard let self else { return }
                self.pending.remove(i)
                guard let cg, self.document.deck.slides.indices.contains(i) else { return }
                self.thumbs[i] = NSImage(cgImage: cg, size: size)
                if i < self.table.numberOfRows {
                    self.table.reloadData(forRowIndexes: IndexSet(integer: i), columnIndexes: IndexSet(integer: 0))
                }
            }
        }
        return nil
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let deck = document.deck
        let cell = SlideThumbCell(aspect: CGFloat(max(deck.wPt, 1)) / CGFloat(max(deck.hPt, 1)))
        cell.number.stringValue = "\(row + 1)"
        cell.image.image = thumbnail(row)
        let hidden = document.deck.slides.indices.contains(row) && document.deck.slides[row].hidden
        cell.image.alphaValue = hidden ? 0.4 : 1
        cell.setAccessibilityLabel("Slide \(row + 1)\(hidden ? ", hidden" : "")")
        return cell
    }
}

final class SlideThumbCell: NSTableCellView {
    let number = NSTextField(labelWithString: "")
    let image = NSImageView()

    /// `aspect`: the deck's width over its height (16:9, 4:3 ...).
    init(aspect: CGFloat) {
        super.init(frame: .zero)
        number.font = BrandFont.data
        number.textColor = Palette.inkSecondary
        number.alignment = .right
        image.imageScaling = .scaleProportionallyUpOrDown
        image.wantsLayer = true
        image.layer?.borderWidth = 1
        image.layer?.borderColor = Palette.rule.cgColor
        image.layer?.cornerRadius = 2
        image.layer?.masksToBounds = true
        for v in [number, image] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            number.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            number.widthAnchor.constraint(equalToConstant: 22),
            number.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            image.leadingAnchor.constraint(equalTo: number.trailingAnchor, constant: 6),
            image.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
            image.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            image.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            image.widthAnchor.constraint(equalTo: image.heightAnchor, multiplier: aspect, constant: 0).withPriority(.defaultHigh),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}

extension NSLayoutConstraint {
    func withPriority(_ p: NSLayoutConstraint.Priority) -> NSLayoutConstraint {
        priority = p
        return self
    }
}

/// The text of one shape, a field for each paragraph. Done (Return) writes the changes; Esc closes with none.
/// The text of one shape while it is edited, and what to do when the popover closes.
final class SlideTextModel: NSObject, ObservableObject, NSPopoverDelegate {
    @Published var lines: [SlideTextEditor.Line]
    var cancelled = false
    var commit: (() -> Void)?

    init(lines: [SlideTextEditor.Line]) {
        self.lines = lines
    }

    func popoverDidClose(_ notification: Notification) {
        if !cancelled { commit?() }
        commit = nil
    }
}

struct SlideTextEditor: View {
    struct Line: Identifiable {
        let ref: Int64
        var text: String
        var id: Int64 { ref }
    }

    @ObservedObject var model: SlideTextModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach($model.lines) { $line in
                TextField("Text", text: $line.text, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...6)
            }
            HStack {
                Spacer()
                Button("Cancel") {
                    model.cancelled = true
                    close()
                }
                .keyboardShortcut(.cancelAction)
                Button("Done", action: close)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(12)
        .frame(width: 320)
    }
}
