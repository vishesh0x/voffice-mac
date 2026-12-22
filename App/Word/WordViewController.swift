import AppKit
import VofficeKit

/// A word-processing document as one page-wide column of paper on the desk (the "web layout" of Android, at the page's
/// own width and margins). The text is AppKit text, so selection, look up, services and VoiceOver come from the system.
final class WordViewController: NSViewController {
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
        scroll.drawsBackground = true
        scroll.backgroundColor = Palette.desk
        scroll.allowsMagnification = true
        scroll.minMagnification = 0.25
        scroll.maxMagnification = 4
        scroll.documentView = column
        column.textView = textView
        textView.isEditable = false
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

    @objc func zoomIn(_ sender: Any?) { scroll.animator().magnification = min(scroll.magnification * 1.25, 4) }
    @objc func zoomOut(_ sender: Any?) { scroll.animator().magnification = max(scroll.magnification / 1.25, 0.25) }
    @objc func zoomActual(_ sender: Any?) { scroll.animator().magnification = 1 }
}

/// The desk under a column of paper: the white page (with a 1 pt edge and a small shadow, guide 5.4) holds the text.
final class PaperColumnView: NSView {
    let paper = NSView()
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
        paper.wantsLayer = true
        paper.layer?.backgroundColor = NSColor.white.cgColor
        paper.layer?.borderWidth = 1
        paper.layer?.borderColor = Palette.rule.cgColor
        paper.shadow = {
            let s = NSShadow()
            s.shadowOffset = NSSize(width: 0, height: -1)
            s.shadowBlurRadius = 3
            s.shadowColor = NSColor.black.withAlphaComponent(0.1)
            return s
        }()
        addSubview(paper)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    @objc private func textFrameChanged() { layoutPaper() }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        NotificationCenter.default.addObserver(self, selector: #selector(clipChanged), name: NSView.frameDidChangeNotification,
                                               object: superview)
        superview?.postsFrameChangedNotifications = true
    }

    @objc private func clipChanged() { layoutPaper() }

    /// Places the page in the middle of the visible width, 32 pt from the desk's edges, and sizes the desk to it.
    func layoutPaper() {
        guard let textView else { return }
        textView.layoutManager?.ensureLayout(for: textView.textContainer!)
        let used = textView.layoutManager?.usedRect(for: textView.textContainer!).height ?? 0
        let textWidth = max(72, pageWidth - margins.left - margins.right)
        let textHeight = max(used, 20)
        textView.frame = NSRect(x: margins.left, y: margins.top, width: textWidth, height: textHeight)
        let paperHeight = margins.top + textHeight + margins.bottom
        let visible = superview?.bounds.width ?? pageWidth
        let width = max(visible, pageWidth + 64)
        paper.frame = NSRect(x: ((width - pageWidth) / 2).rounded(), y: 32, width: pageWidth, height: paperHeight)
        let height = max(paperHeight + 64, superview?.bounds.height ?? 0)
        if frame.size != NSSize(width: width, height: height) {
            setFrameSize(NSSize(width: width, height: height))
        }
    }

    override func updateLayer() {}

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            paper.layer?.borderColor = Palette.rule.cgColor
        }
    }
}
