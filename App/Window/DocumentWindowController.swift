import AppKit
import SwiftUI
import VofficeKit

extension Notification.Name {
    /// Posted with the document as its object when its content or state changes (the folio bar and inspector update).
    static let vofficeDocumentChanged = Notification.Name("in.visheshraghuvanshi.voffice.documentChanged")
    /// Posted with the document as its object when its notice (guide section 8.5) changes.
    static let vofficeNoticeChanged = Notification.Name("in.visheshraghuvanshi.voffice.noticeChanged")
    /// Posted with the document as its object when the folio bar's own parts change (a new selection, for example).
    static let vofficeFolioChanged = Notification.Name("in.visheshraghuvanshi.voffice.folioChanged")
    /// Posted with the document as its object after the person saved it (not after an autosave).
    static let vofficeDocumentSaved = Notification.Name("in.visheshraghuvanshi.voffice.documentSaved")
}

/// A content controller that puts its own parts in the folio bar: a view on the leading side (the sheet tabs) and a
/// text on the trailing side (selection statistics).
/// A content controller with a zoom, shown at the right end of the folio bar (guide 6.3).
protocol Zoomable: AnyObject {
    var zoomPercent: Int { get }
}

protocol FolioContributor: AnyObject {
    var folioAccessory: NSView? { get }
    var folioTrailing: String { get }
}

/// One notice for the notice bar: a sentence and an optional button that sends `action` to the document.
struct Notice {
    var text: String
    var button: String?
    var action: Selector?
}

/// The one frame of every document window (guide section 6): unified toolbar, an optional sidebar, the content on the
/// desk, the inspector on the right and the folio bar at the bottom.
final class DocumentWindowController: NSWindowController, NSToolbarDelegate, NSWindowDelegate {
    let split = NSSplitViewController()
    let folio = FolioBar()
    private var sidebarItem: NSSplitViewItem?
    private var inspectorItem: NSSplitViewItem?
    private var observer: NSObjectProtocol?
    private var noticeObserver: NSObjectProtocol?
    private var container: FolioContainer?
    private var folioObserver: NSObjectProtocol?
    private weak var contributor: FolioContributor?
    private weak var zoomable: Zoomable?
    private var savedObserver: NSObjectProtocol?
    private var flashUntil = Date.distantPast

    /// The kind of document (the toolbar asks before the document is set on the controller).
    private let family: DocumentFamily

    init(document: VofficeDocument) {
        family = type(of: document).family
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 820),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: true)
        window.minSize = NSSize(width: 640, height: 440)
        window.titlebarSeparatorStyle = .automatic
        window.toolbarStyle = .unified
        window.tabbingMode = .automatic
        window.setFrameAutosaveName("VofficeDocumentWindow.\(type(of: document).family.rawValue)")
        super.init(window: window)
        shouldCascadeWindows = true

        if let sidebar = document.makeSidebarController() {
            let item = NSSplitViewItem(sidebarWithViewController: sidebar)
            item.minimumThickness = 180
            item.maximumThickness = 360
            item.preferredThicknessFraction = 0.18
            item.canCollapse = true
            split.addSplitViewItem(item)
            sidebarItem = item
        }
        let contentController = document.makeContentController()
        let content = FolioContainer(content: contentController, folio: folio)
        container = content
        zoomable = contentController as? Zoomable
        if let c = contentController as? FolioContributor {
            contributor = c
            _ = contentController.view
            folio.accessory = c.folioAccessory
        }
        let contentItem = NSSplitViewItem(viewController: content)
        // The content takes the free width and never gets narrower than 360 pt.
        contentItem.minimumThickness = 360
        contentItem.holdingPriority = .defaultLow
        split.addSplitViewItem(contentItem)
        let inspector = NSHostingController(rootView: InspectorView(document: document))
        // The SwiftUI inspector must not put size constraints on the window (long text in it could push the content
        // out of the window).
        inspector.sizingOptions = []
        let item = NSSplitViewItem(inspectorWithViewController: inspector)
        item.minimumThickness = 240
        item.maximumThickness = 360
        item.isCollapsed = true
        split.addSplitViewItem(item)
        inspectorItem = item
        split.splitView.autosaveName = "VofficeSplit.v2.\(type(of: document).family.rawValue)"

        window.contentViewController = split
        window.setContentSize(NSSize(width: 1180, height: 820))
        let toolbar = NSToolbar(identifier: "VofficeToolbar.v2.\(type(of: document).family.rawValue)")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = true
        window.toolbar = toolbar
        window.delegate = self
        window.subtitle = document.kindLabel

        observer = NotificationCenter.default.addObserver(forName: .vofficeDocumentChanged, object: document, queue: .main) { [weak self] _ in
            self?.refreshFolio()
        }
        folioObserver = NotificationCenter.default.addObserver(forName: .vofficeFolioChanged, object: document, queue: .main) { [weak self] _ in
            self?.refreshFolio()
        }
        savedObserver = NotificationCenter.default.addObserver(forName: .vofficeDocumentSaved, object: document, queue: .main) { [weak self] _ in
            self?.flash("Saved")
        }
        noticeObserver = NotificationCenter.default.addObserver(forName: .vofficeNoticeChanged, object: document, queue: .main) { [weak self] _ in
            self?.refreshNotice()
        }
        refreshFolio()
        refreshNotice()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        if let noticeObserver { NotificationCenter.default.removeObserver(noticeObserver) }
        if let folioObserver { NotificationCenter.default.removeObserver(folioObserver) }
        if let savedObserver { NotificationCenter.default.removeObserver(savedObserver) }
    }

    /// A short message in the folio bar for 4 s, read by VoiceOver (guide 6.3: the Mac form of a snackbar).
    func flash(_ message: String) {
        flashUntil = Date().addingTimeInterval(4)
        folio.flash(message)
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.05) { [weak self] in self?.refreshFolio() }
    }

    /// Shows the document's notice, or hides the bar.
    func refreshNotice() {
        guard let doc = vofficeDocument else { return }
        container?.show(notice: doc.notice, target: doc) { [weak doc] in doc?.notice = nil }
    }

    var vofficeDocument: VofficeDocument? { document as? VofficeDocument }

    // The document is set on the controller after init: fill the folio bar and the notice then.
    override var document: AnyObject? {
        didSet {
            refreshFolio()
            refreshNotice()
        }
    }

    /// The folio bar line: the document's own parts, then when it was saved.
    func refreshFolio() {
        guard let doc = vofficeDocument else { return }
        var parts = [doc.folioText()]
        if let saved = doc.fileModificationDate, doc.fileURL != nil, !doc.isDocumentEdited {
            parts.append("saved \(ShortDate.string(saved))")
        } else if doc.isDocumentEdited {
            parts.append("edited")
        }
        if !doc.lastLosses.isEmpty {
            parts.append("last save could not keep \(doc.lastLosses.count) kind\(doc.lastLosses.count == 1 ? "" : "s") of content")
        }
        if Date() < flashUntil { return }
        folio.text = parts.joined(separator: "  ·  ")
        folio.trailing = contributor?.folioTrailing ?? ""
        folio.zoom = zoomable.map { "\($0.zoomPercent) %" } ?? ""
        window?.subtitle = doc.kindLabel
    }

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { document?.undoManager }

    #if DEBUG
    // Debug builds print the window's views and their frames once, to the Xcode console, so that a window that shows
    // nothing can be explained from a log ("voffice-views:" lines).
    private var printedViews = false

    func windowDidBecomeKey(_ notification: Notification) {
        guard !printedViews, let window else { return }
        printedViews = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            print("voffice-views: window \(window.frame) content \(window.contentLayoutRect) family \(self.family)")
            func walk(_ v: NSView, _ depth: Int) {
                guard depth < 9 else { return }
                let pad = String(repeating: "  ", count: depth)
                var extra = " bounds=\(v.bounds) layer=\(v.layer != nil) wantsLayer=\(v.wantsLayer) opaque=\(v.isOpaque)"
                extra += " appearance=\(v.effectiveAppearance.name.rawValue)"
                if let scroll = v as? NSScrollView {
                    extra += " magnification=\(scroll.magnification) visible=\(scroll.documentVisibleRect)"
                    extra += " insets=\(scroll.contentInsets) drawsBackground=\(scroll.drawsBackground)"
                }
                if let text = v as? NSTextView {
                    extra += " chars=\(text.textStorage?.length ?? -1) textColor=\(String(describing: text.textColor))"
                }
                if let bg = v.layer?.backgroundColor { extra += " layerBackground=\(bg)" }
                print("voffice-views: \(pad)\(type(of: v)) \(v.frame) hidden=\(v.isHidden) alpha=\(v.alphaValue)\(extra)")
                for sub in v.subviews { walk(sub, depth + 1) }
            }
            if let root = window.contentView { walk(root, 0) }
            // Draw the content into a bitmap and read two pixels: the middle of the content and a point near its
            // left edge. If the bitmap has the page and desk colours but the screen does not, something covers the
            // content; if the bitmap has the window colour too, our views do not draw.
            if let root = window.contentView, let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds) {
                root.cacheDisplay(in: root.bounds, to: rep)
                func sample(_ x: CGFloat, _ y: CGFloat) -> String {
                    let px = Int(x * CGFloat(rep.pixelsWide) / max(root.bounds.width, 1))
                    let py = Int(y * CGFloat(rep.pixelsHigh) / max(root.bounds.height, 1))
                    return rep.colorAt(x: px, y: py).map { String(describing: $0.usingColorSpace(.sRGB) ?? $0) } ?? "none"
                }
                print("voffice-draw: middle \(sample(root.bounds.midX, root.bounds.midY))")
                print("voffice-draw: left edge \(sample(40, root.bounds.midY))")
                print("voffice-draw: window background \(String(describing: NSColor.windowBackgroundColor.usingColorSpace(.sRGB)))")
            }
            // The views above the content view (title bar, toolbar), to find a view that covers the content.
            if let frameView = window.contentView?.superview {
                for sub in frameView.subviews where sub !== window.contentView {
                    print("voffice-views: frame-sibling \(type(of: sub)) \(sub.frame) hidden=\(sub.isHidden) alpha=\(sub.alphaValue)")
                }
            }
        }
    }
    #endif

    override func windowTitle(forDocumentDisplayName displayName: String) -> String { displayName }

    // MARK: Toolbar

    static let share = NSToolbarItem.Identifier("share")
    static let play = NSToolbarItem.Identifier("play")

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        var ids: [NSToolbarItem.Identifier] = []
        if sidebarItem != nil { ids += [.toggleSidebar, .sidebarTrackingSeparator] }
        // The default items of each kind (guide 10.1 to 10.4, review 2 L1), in groups that macOS 26 draws as glass.
        ids.append(Self.zoom)
        switch family {
        case .document: ids += [Self.styles, Self.textStyle]
        case .sheet: ids += [Self.sort]
        case .slides: ids += [Self.addSlide]
        case .pdf: ids += [Self.rotate]
        }
        ids.append(.flexibleSpace)
        if family == .slides { ids.append(Self.play) }
        ids += [Self.share, .inspectorTrackingSeparator, .toggleInspector]
        return ids
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar) + [.space, .flexibleSpace]
    }

    static let zoom = NSToolbarItem.Identifier("zoom")
    static let styles = NSToolbarItem.Identifier("styles")
    static let textStyle = NSToolbarItem.Identifier("textStyle")
    static let sort = NSToolbarItem.Identifier("sort")
    static let addSlide = NSToolbarItem.Identifier("addSlide")
    static let rotate = NSToolbarItem.Identifier("rotate")

    /// A group of icon buttons that send their actions down the responder chain (or to `target`).
    private func group(_ id: NSToolbarItem.Identifier, label: String,
                       _ parts: [(label: String, symbol: String, action: Selector, tag: Int)], target: AnyObject? = nil) -> NSToolbarItem {
        let items = parts.map { part -> NSToolbarItem in
            let item = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("\(id.rawValue).\(part.label)"))
            item.label = part.label
            item.toolTip = part.label
            item.image = NSImage(systemSymbolName: part.symbol, accessibilityDescription: part.label)
            item.action = part.action
            item.target = target
            item.tag = part.tag
            item.isBordered = true
            return item
        }
        let g = NSToolbarItemGroup(itemIdentifier: id)
        g.subitems = items
        g.label = label
        g.paletteLabel = label
        return g
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch id {
        case Self.play:
            let item = NSToolbarItem(itemIdentifier: id)
            item.label = "Play"
            item.toolTip = "Play Slideshow (⌥⌘P)"
            item.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: "Play")
            item.action = #selector(SlidesDocument.playSlideshow(_:))
            item.isBordered = true
            #if compiler(>=6.2)
            // macOS 26: the prominent style (Liquid Glass with the accent tint), as the guide asks for Play.
            if #available(macOS 26.0, *) { item.style = .prominent }
            #endif
            return item
        case Self.zoom:
            return group(id, label: "Zoom", [("Zoom Out", "minus.magnifyingglass", #selector(WordViewController.zoomOut(_:)), 0),
                                             ("Zoom In", "plus.magnifyingglass", #selector(WordViewController.zoomIn(_:)), 0)])
        case Self.styles:
            let item = NSMenuToolbarItem(itemIdentifier: id)
            item.label = "Style"
            item.toolTip = "Paragraph Style"
            item.image = NSImage(systemSymbolName: "textformat.size", accessibilityDescription: "Paragraph Style")
            let menu = NSMenu()
            for style in ParaStyle.menuOrder {
                let m = NSMenuItem(title: style.label, action: #selector(WordViewController.applyParagraphStyle(_:)), keyEquivalent: "")
                m.tag = Int(style.rawValue)
                menu.addItem(m)
            }
            item.menu = menu
            item.showsIndicator = true
            return item
        case Self.textStyle:
            return group(id, label: "Text", [
                ("Bold", "bold", #selector(NSFontManager.addFontTrait(_:)), Int(NSFontTraitMask.boldFontMask.rawValue)),
                ("Italic", "italic", #selector(NSFontManager.addFontTrait(_:)), Int(NSFontTraitMask.italicFontMask.rawValue)),
            ], target: NSFontManager.shared)
        case Self.sort:
            return group(id, label: "Sort", [("Sort A to Z", "arrow.up", #selector(SheetViewController.sortAscending(_:)), 0),
                                             ("Sort Z to A", "arrow.down", #selector(SheetViewController.sortDescending(_:)), 0)])
        case Self.addSlide:
            let item = NSToolbarItem(itemIdentifier: id)
            item.label = "Add Slide"
            item.toolTip = "New Slide (⇧⌘N)"
            item.image = NSImage(systemSymbolName: "plus.rectangle.on.rectangle", accessibilityDescription: "Add Slide")
            item.action = #selector(SlidesDocument.addSlide(_:))
            item.isBordered = true
            return item
        case Self.rotate:
            return group(id, label: "Rotate", [("Rotate Left", "rotate.left", #selector(PDFViewController.rotateLeft(_:)), 0),
                                               ("Rotate Right", "rotate.right", #selector(PDFViewController.rotateRight(_:)), 0)])
        case Self.share:
            let item = NSSharingServicePickerToolbarItem(itemIdentifier: id)
            item.label = "Share"
            item.toolTip = "Share"
            item.delegate = self
            return item
        default:
            return nil
        }
    }
}

extension DocumentWindowController: NSSharingServicePickerToolbarItemDelegate {
    func items(for pickerToolbarItem: NSSharingServicePickerToolbarItem) -> [Any] {
        guard let url = (document as? NSDocument)?.fileURL else { return [] }
        return [url]
    }
}

/// The content of a document window with the folio bar under it.
final class FolioContainer: NSViewController {
    let content: NSViewController
    let folio: FolioBar

    init(content: NSViewController, folio: FolioBar) {
        self.content = content
        self.folio = folio
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    let noticeBar = NoticeBar()
    private var contentTop: NSLayoutConstraint?
    private var contentUnderNotice: NSLayoutConstraint?

    override func loadView() {
        let root = DeskView()
        addChild(content)
        let inner = content.view
        inner.translatesAutoresizingMaskIntoConstraints = false
        folio.translatesAutoresizingMaskIntoConstraints = false
        noticeBar.translatesAutoresizingMaskIntoConstraints = false
        noticeBar.isHidden = true
        root.addSubview(inner)
        root.addSubview(folio)
        root.addSubview(noticeBar)
        let top = inner.topAnchor.constraint(equalTo: root.topAnchor)
        contentTop = top
        contentUnderNotice = inner.topAnchor.constraint(equalTo: noticeBar.bottomAnchor)
        NSLayoutConstraint.activate([
            noticeBar.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor),
            noticeBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            noticeBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            noticeBar.heightAnchor.constraint(equalToConstant: 32),
            inner.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            inner.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            top,
            inner.bottomAnchor.constraint(equalTo: folio.topAnchor),
            folio.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            folio.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            folio.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            folio.heightAnchor.constraint(equalToConstant: 22),
        ])
        view = root
    }

    @objc func toggleFolioBar(_ sender: Any?) {
        folio.isHidden.toggle()
    }

    /// Shows one notice under the toolbar, or hides the bar (one notice at a time; the newest wins).
    func show(notice: Notice?, target: AnyObject, onClose: @escaping () -> Void) {
        _ = view
        guard let notice else {
            noticeBar.isHidden = true
            contentUnderNotice?.isActive = false
            contentTop?.isActive = true
            return
        }
        noticeBar.configure(notice, target: target, onClose: onClose)
        noticeBar.isHidden = false
        contentTop?.isActive = false
        contentUnderNotice?.isActive = true
        NSAccessibility.post(element: noticeBar, notification: .layoutChanged)
    }
}

/// The notice bar (guide section 8.5): 32 pt, paper, a 3 pt vermilion rule on the leading edge, the sentence in the
/// system font 12 pt, a button and a close button on the trailing side.
final class NoticeBar: NSView {
    private let label = NSTextField(labelWithString: "")
    private let button = NSButton(title: "", target: nil, action: nil)
    private let close = NSButton()
    private var onClose: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 12)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.bezelStyle = .push
        button.controlSize = .small
        close.bezelStyle = .inline
        close.isBordered = false
        close.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close notice")
        close.target = self
        close.action = #selector(closeNotice(_:))
        for v in [label, button, close] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 15),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            button.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 12),
            button.centerYAnchor.constraint(equalTo: centerYAnchor),
            close.leadingAnchor.constraint(equalTo: button.trailingAnchor, constant: 8),
            close.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            close.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityElement(false)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Notice")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func configure(_ notice: Notice, target: AnyObject, onClose: @escaping () -> Void) {
        label.stringValue = notice.text
        button.title = notice.button ?? ""
        button.isHidden = notice.button == nil || notice.action == nil
        button.target = target
        button.action = notice.action
        self.onClose = onClose
    }

    @objc private func closeNotice(_ sender: Any?) { onClose?() }

    override func draw(_ dirtyRect: NSRect) {
        Palette.paper.setFill()
        bounds.fill()
        Palette.vermilion.setFill()
        NSRect(x: 0, y: 0, width: 3, height: bounds.height).fill()
        Palette.rule.setFill()
        NSRect(x: 0, y: isFlipped ? bounds.height - 1 : 0, width: bounds.width, height: 1).fill()
    }
}

/// The desk colour behind a document's content, so that any part the content does not draw shows the desk and not
/// the window colour.
final class DeskView: NSView {
    #if DEBUG
    private var drew = false
    #endif

    override func draw(_ dirtyRect: NSRect) {
        #if DEBUG
        if !drew { drew = true; print("voffice-drawn: DeskView \(dirtyRect) in \(String(describing: window?.title))") }
        #endif
        Palette.desk.setFill()
        dirtyRect.fill()
    }
}

/// The folio bar (guide section 6.3): one line in Paper Mono 11 pt, like the folio line of a printed page. A content
/// view can add a view on the leading side (sheet tabs) and a text on the trailing side (selection statistics).
final class FolioBar: NSView {
    private let label = NSTextField(labelWithString: "")
    private let trailingLabel = NSTextField(labelWithString: "")
    private let zoomLabel = NSTextField(labelWithString: "")
    private let rule = NSBox()
    private let stack = NSStackView()

    var text: String {
        get { label.stringValue }
        set {
            label.stringValue = newValue
            setAccessibilityValue(newValue)
        }
    }

    var trailing: String {
        get { trailingLabel.stringValue }
        set {
            trailingLabel.stringValue = newValue
            trailingLabel.isHidden = newValue.isEmpty
            trailingLabel.setAccessibilityLabel(newValue.isEmpty ? nil : "Selection: \(newValue)")
        }
    }

    /// The zoom at the right end ("118 %"), or empty.
    var zoom: String {
        get { zoomLabel.stringValue }
        set {
            zoomLabel.stringValue = newValue
            zoomLabel.isHidden = newValue.isEmpty
            zoomLabel.setAccessibilityLabel(newValue.isEmpty ? nil : "Zoom \(newValue)")
        }
    }

    /// A message in ink in place of the status text, until the next refresh.
    func flash(_ message: String) {
        label.stringValue = message
        label.textColor = Palette.ink
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.label.textColor = Palette.inkSecondary }
    }

    /// The view on the leading side, before the text.
    var accessory: NSView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let accessory {
                stack.insertArrangedSubview(accessory, at: 0)
                stack.setCustomSpacing(18, after: accessory)
            }
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        for l in [label, trailingLabel, zoomLabel] {
            l.font = BrandFont.data
            l.textColor = Palette.inkSecondary
            l.lineBreakMode = .byTruncatingTail
        }
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        trailingLabel.setContentHuggingPriority(.required, for: .horizontal)
        trailingLabel.isHidden = true
        zoomLabel.isHidden = true
        zoomLabel.setContentHuggingPriority(.required, for: .horizontal)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        stack.addArrangedSubview(label)
        stack.addArrangedSubview(spacer)
        stack.addArrangedSubview(trailingLabel)
        stack.addArrangedSubview(zoomLabel)
        rule.boxType = .custom
        rule.borderWidth = 0
        rule.fillColor = Palette.rule
        rule.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rule)
        addSubview(stack)
        NSLayoutConstraint.activate([
            rule.topAnchor.constraint(equalTo: topAnchor),
            rule.leadingAnchor.constraint(equalTo: leadingAnchor),
            rule.trailingAnchor.constraint(equalTo: trailingAnchor),
            rule.heightAnchor.constraint(equalToConstant: 1),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: rule.bottomAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setAccessibilityElement(false)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Document status")
        label.setAccessibilityLabel("Document status")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
    }
}

/// The inspector (guide section 6.5). This first version has the Document tab, the colophon.
struct InspectorView: View {
    let document: VofficeDocument
    /// Changes with every document change and save, so the rows are read again (review 2, R2-5).
    @State private var tick = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Document").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Colophon(rows: rows)
                    .id(tick)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onReceive(NotificationCenter.default.publisher(for: .vofficeDocumentChanged, object: document)) { _ in tick += 1 }
    }

    var rows: [(name: String, value: String, isName: Bool)] {
        var out: [(name: String, value: String, isName: Bool)] = []
        out.append(("FILE", document.fileURL?.lastPathComponent ?? document.displayName ?? "Untitled", true))
        out.append(("KIND", document.kindLabel, true))
        if let url = document.fileURL {
            let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey, .fileSizeKey])
            if let d = values?.creationDate { out.append(("CREATED", d.formatted(date: .abbreviated, time: .shortened), false)) }
            if let d = values?.contentModificationDate { out.append(("MODIFIED", d.formatted(date: .abbreviated, time: .shortened), false)) }
            if let s = values?.fileSize { out.append(("SIZE", ByteCountFormatter.string(fromByteCount: Int64(s), countStyle: .file), false)) }
            out.append(("WHERE", FolderName.display(url.deletingLastPathComponent()), true))
        }
        // The parts in plain words, as on the save sheet (review 2, R2-6).
        let losses = SaveLossText.list(document.lastLosses, limit: 3)
        out.append(("SAVING", losses.isEmpty ? "Saves with no loss" : "Saving can change: " + losses.joined(separator: ", "), true))
        return out
    }
}

/// Label and value pairs aligned on one column, like the colophon of a book.
struct Colophon: View {
    /// Label, value, and whether the value is a name (Atkinson) or data (Paper Mono) (review 1, R3-2).
    let rows: [(name: String, value: String, isName: Bool)]

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    Text(row.name).font(.vLabel).tracking(0.6).foregroundStyle(Color.inkSecondary)
                    Text(row.value).font(row.isName ? .vName : .vDataLarge).foregroundStyle(Color.ink).textSelection(.enabled)
                }
            }
        }
    }
}
