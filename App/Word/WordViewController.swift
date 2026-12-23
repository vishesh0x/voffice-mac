import AppKit
import VofficeKit

/// A word-processing document as one page-wide column of paper on the desk (the "web layout" of Android, at the page's
/// own width and margins). The text is AppKit text, so selection, look up, services and VoiceOver come from the system.
final class WordViewController: NSViewController, NSTextViewDelegate, Zoomable {
    let document: WordDocument
    let scroll = NSScrollView()
    let column = PaperColumnView()
    let textView: NSTextView

    init(document: WordDocument) {
        self.document = document
        // TextKit 1: AppKit text tables (Word tables) need it; TextKit 2 would fall back to it for each table.
        textView = NSTextView(usingTextLayoutManager: false)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        // The desk and the page are drawn by PaperColumnView itself (draw(_:)), not by the scroll view's background or
        // by layer properties, so they do not depend on how macOS composites scroll views under the toolbar.
        scroll.drawsBackground = false
        scroll.allowsMagnification = true
        scroll.minMagnification = 0.25
        scroll.maxMagnification = 4
        scroll.documentView = column
        column.textView = textView
        textView.isEditable = true
        textView.delegate = self
        textView.isContinuousSpellCheckingEnabled = true
        textView.usesFontPanel = true
        textView.usesRuler = false
        textView.isSelectable = true
        textView.isRichText = true
        textView.importsGraphics = true
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.drawsBackground = true
        textView.backgroundColor = .white
        textView.isVerticallyResizable = false
        textView.isHorizontallyResizable = false
        textView.textContainer?.widthTracksTextView = false
        textView.setAccessibilityLabel("Document text")
        view = scroll
        reload()
        document.editorSync = { [weak self] in self?.syncModel() }
    }

    // MARK: Editing

    private var syncPending = false

    /// Pictures, tables and text boxes are drawn as blocks; the text editor does not change them, and does not join
    /// them to the text around them.
    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
        guard let storage = textView.textStorage else { return true }
        let string = storage.string as NSString
        func isBlock(_ i: Int) -> Bool {
            guard i >= 0, i < storage.length else { return false }
            return (storage.attribute(.vofficeParaInfo, at: i, effectiveRange: nil) as? ParaInfo)?.isBlock == true
        }
        var allowed = true
        if range.length == 0 {
            // Before a block only a line end may be typed, at the start of its line (a new paragraph above it).
            if isBlock(range.location) {
                let lineStart = string.paragraphRange(for: range).location
                allowed = replacementString == "\n" && lineStart == range.location
            }
        } else {
            storage.enumerateAttribute(.vofficeParaInfo, in: range) { value, _, stop in
                if (value as? ParaInfo)?.isBlock == true { allowed = false; stop.pointee = true }
            }
            // Deleting the line end before a block would join the block to this paragraph.
            if allowed, isBlock(NSMaxRange(range)), string.character(at: NSMaxRange(range) - 1) == 0x0A { allowed = false }
        }
        if !allowed {
            NSSound.beep()
            // Say why once a while, in the folio bar (review 1, R3-11).
            if let controller = view.window?.windowController as? DocumentWindowController {
                controller.flash("Tables, pictures and text boxes can't be edited yet.")
            }
        }
        return allowed
    }

    func textDidChange(_ notification: Notification) {
        if syncPending { return }
        syncPending = true
        // The whole text is read back after 1.5 s with no typing (and always before a save), so long documents do
        // not stop typing (review 1, R2-14).
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.syncPending else { return }
            self.syncModel()
        }
        column.layoutPaper()
    }

    /// Format > Paragraph Styles: the style of every paragraph the selection touches, as one undoable step.
    @objc func applyParagraphStyle(_ sender: Any?) {
        guard let tag = (sender as? NSMenuItem)?.tag, let style = ParaStyle(rawValue: UInt8(clamping: tag)) else { return }
        syncModel()
        let indexes = selectedParagraphs()
        guard !indexes.isEmpty else { return }
        let before = document.file.doc.paras
        var after = before
        for i in indexes where after.indices.contains(i) && after[i].table == nil && after[i].image == nil {
            after[i].style = style.rawValue
            after[i].styleId = nil
        }
        replaceParagraphs(before: before, after: after, name: style.label)
    }

    /// The indexes of the paragraphs the selection touches, in the model.
    func selectedParagraphs() -> [Int] {
        guard let storage = textView.textStorage, storage.length > 0 else { return [0] }
        let range = textView.selectedRange()
        let string = storage.string as NSString
        let paraRange = string.paragraphRange(for: range)
        // Count the paragraphs before the selection, the same way the reader counts them (the text before ends with a
        // line end, which the reader reads as one more, empty paragraph).
        let before = DocTextReader.paras(from: storage.attributedSubstring(from: NSRange(location: 0, length: paraRange.location)),
                                         doc: document.file.doc).count
        let first = paraRange.location == 0 ? 0 : before - 1
        let inside = max(1, string.substring(with: paraRange).components(separatedBy: "\n").count - (string.substring(with: paraRange).hasSuffix("\n") ? 1 : 0))
        return Array(first..<(first + inside))
    }

    /// Puts other paragraphs in the model, draws them, and registers the way back for Undo.
    func replaceParagraphs(before: [DocPara], after: [DocPara], name: String) {
        // Keep the selection and the scroll position (review 1, R2-15).
        let selection = textView.selectedRange()
        let origin = scroll.contentView.bounds.origin
        document.file.doc.paras = after
        reload()
        let length = textView.string.utf16.count
        let start = min(selection.location, length)
        textView.setSelectedRange(NSRange(location: start, length: min(selection.length, length - start)))
        scroll.contentView.scroll(to: origin)
        scroll.reflectScrolledClipView(scroll.contentView)
        document.undoManager?.registerUndo(withTarget: self) { vc in vc.replaceParagraphs(before: after, after: before, name: name) }
        document.undoManager?.setActionName(name)
        NotificationCenter.default.post(name: .vofficeDocumentChanged, object: document)
    }

    /// Reads the edited text back into the document's paragraphs.
    func syncModel() {
        syncPending = false
        guard let storage = textView.textStorage else { return }
        document.file.doc.paras = DocTextReader.paras(from: storage, doc: document.file.doc)
        NotificationCenter.default.post(name: .vofficeDocumentChanged, object: document)
    }

    /// Lays the document out again from the model.
    func reload() {
        let text = DocText(doc: document.file.doc)
        let page = pageSetupSane(page: document.file.doc.page)
        column.pageWidth = CGFloat(page.w)
        column.margins = NSEdgeInsets(top: CGFloat(page.top), left: CGFloat(page.left), bottom: CGFloat(page.bottom), right: CGFloat(page.right))
        textView.textStorage?.setAttributedString(text.attributedString())
        textView.textContainer?.containerSize = NSSize(width: text.textWidth, height: .greatestFiniteMagnitude)
        column.layoutPaper()
    }

    /// The first layout fits the page to the window's width, between 50 % and 125 %, with 48 pt of desk at each side
    /// (review 2, L3).
    private var fitted = false

    override func viewDidLayout() {
        super.viewDidLayout()
        guard !fitted, scroll.bounds.width > 200 else { return }
        fitted = true
        let fit = (scroll.bounds.width - 96) / max(column.pageWidth, 1)
        setZoom(min(1.25, max(0.5, fit)))
    }

    var zoomPercent: Int { Int((scroll.magnification * 100).rounded()) }

    private func setZoom(_ value: CGFloat) {
        scroll.magnification = value
        NotificationCenter.default.post(name: .vofficeFolioChanged, object: document)
    }

    @objc func zoomIn(_ sender: Any?) { setZoom(min(scroll.magnification * 1.25, 4)) }
    @objc func zoomOut(_ sender: Any?) { setZoom(max(scroll.magnification / 1.25, 0.25)) }
    @objc func zoomActual(_ sender: Any?) { setZoom(1) }
}

/// The white page: drawn in draw(_:), with a 1 pt rule edge (guide 5.4). It holds the text view.
final class PageView: NSView {
    #if DEBUG
    private var drew = false
    #endif

    override func draw(_ dirtyRect: NSRect) {
        #if DEBUG
        if !drew { drew = true; print("voffice-drawn: PageView \(dirtyRect) in \(String(describing: window?.title))") }
        #endif
        NSColor.white.setFill()
        dirtyRect.fill()
        NSColor(red: 0xE7 / 255, green: 0xE3 / 255, blue: 0xDA / 255, alpha: 1).setStroke()
        let edge = NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5))
        edge.lineWidth = 1
        edge.stroke()
    }

    override var isOpaque: Bool { true }
}

/// The desk under a column of paper: the white page (with a 1 pt edge and a small shadow, guide 5.4) holds the text.
final class PaperColumnView: NSView {
    let paper = PageView()
    var pageWidth: CGFloat = 595
    var margins = NSEdgeInsets(top: 72, left: 72, bottom: 72, right: 72)
    var textView: NSTextView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let textView { paper.addSubview(textView) }
            NotificationCenter.default.addObserver(self, selector: #selector(textFrameChanged), name: NSView.frameDidChangeNotification,
                                                   object: textView)
            textView?.postsFrameChangedNotifications = true
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        // The page is white in both modes, so it and the text view on it use the light appearance: a dark caret and the
        // light selection colour on white (review 1, R1-1).
        paper.appearance = NSAppearance(named: .aqua)
        addSubview(paper)
    }

    #if DEBUG
    private var drew = false
    #endif

    /// The desk, and a soft shadow under the page.
    override func draw(_ dirtyRect: NSRect) {
        #if DEBUG
        if !drew { drew = true; print("voffice-drawn: PaperColumnView \(dirtyRect)") }
        #endif
        Palette.desk.setFill()
        dirtyRect.fill()
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.shadowBlurRadius = 3
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.12)
        shadow.set()
        NSColor.white.setFill()
        paper.frame.fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    // Frame changes can arrive while Core Animation commits a frame; laying out then changes frames inside the commit
    // ("Invalid attempt to open a new transaction during CA commit" in Vishesh's log). Lay out once, on the next turn.
    private var layoutPending = false

    private func scheduleLayout() {
        guard !layoutPending else { return }
        layoutPending = true
        DispatchQueue.main.async { [weak self] in
            self?.layoutPending = false
            self?.layoutPaper()
        }
    }

    @objc private func textFrameChanged() { scheduleLayout() }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        NotificationCenter.default.addObserver(self, selector: #selector(clipChanged), name: NSView.frameDidChangeNotification,
                                               object: superview)
        superview?.postsFrameChangedNotifications = true
    }

    private var lastClipSize = NSSize.zero

    /// Only a real change of the visible size lays the page out again (a frame notification with the same size, or a
    /// part of a point, does not), so that a layout cannot start the next one.
    @objc private func clipChanged() {
        guard let size = superview?.bounds.size else { return }
        if abs(size.width - lastClipSize.width) < 0.5, abs(size.height - lastClipSize.height) < 0.5 { return }
        lastClipSize = size
        scheduleLayout()
    }

    private let loop = Diagnostics.LoopCounter("PaperColumnView.layoutPaper", limit: 60)

    /// Places the page in the middle of the visible width, 32 pt from the desk's edges, and sizes the desk to it.
    func layoutPaper() {
        guard let textView, loop.tick() else { return }
        textView.layoutManager?.ensureLayout(for: textView.textContainer!)
        let used = textView.layoutManager?.usedRect(for: textView.textContainer!).height ?? 0
        let textWidth = max(72, pageWidth - margins.left - margins.right)
        // Whole points only: a part of a point (from a zoom) must not change a frame again on each layout.
        let textHeight = max(used, 20).rounded(.up)
        let textFrame = NSRect(x: margins.left.rounded(), y: margins.top.rounded(), width: textWidth.rounded(), height: textHeight)
        if textView.frame != textFrame { textView.frame = textFrame }
        let paperHeight = (margins.top + textHeight + margins.bottom).rounded(.up)
        let visible = (superview?.bounds.width ?? pageWidth).rounded(.down)
        let width = max(visible, (pageWidth + 64).rounded(.up))
        let paperFrame = NSRect(x: ((width - pageWidth) / 2).rounded(), y: 32, width: pageWidth.rounded(), height: paperHeight)
        if paper.frame != paperFrame {
            paper.frame = paperFrame
            needsDisplay = true
        }
        let height = max(paperHeight + 64, (superview?.bounds.height ?? 0).rounded(.down))
        if frame.size != NSSize(width: width, height: height) {
            setFrameSize(NSSize(width: width, height: height))
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
