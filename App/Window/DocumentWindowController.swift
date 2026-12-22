import AppKit
import SwiftUI
import VofficeKit

extension Notification.Name {
    /// Posted with the document as its object when its content or state changes (the folio bar and inspector update).
    static let vofficeDocumentChanged = Notification.Name("in.visheshraghuvanshi.voffice.documentChanged")
}

/// The one frame of every document window (guide section 6): unified toolbar, an optional sidebar, the content on the
/// desk, the inspector on the right and the folio bar at the bottom.
final class DocumentWindowController: NSWindowController, NSToolbarDelegate, NSWindowDelegate {
    let split = NSSplitViewController()
    let folio = FolioBar()
    private var sidebarItem: NSSplitViewItem?
    private var inspectorItem: NSSplitViewItem?
    private var observer: NSObjectProtocol?

    init(document: VofficeDocument) {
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
        let content = FolioContainer(content: document.makeContentController(), folio: folio)
        split.addSplitViewItem(NSSplitViewItem(viewController: content))
        let inspector = NSHostingController(rootView: InspectorView(document: document))
        let item = NSSplitViewItem(inspectorWithViewController: inspector)
        item.minimumThickness = 240
        item.maximumThickness = 360
        item.isCollapsed = true
        split.addSplitViewItem(item)
        inspectorItem = item
        split.splitView.autosaveName = "VofficeSplit.\(type(of: document).family.rawValue)"

        window.contentViewController = split
        window.setContentSize(NSSize(width: 1180, height: 820))
        let toolbar = NSToolbar(identifier: "VofficeToolbar.\(type(of: document).family.rawValue)")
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
        refreshFolio()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    var vofficeDocument: VofficeDocument? { document as? VofficeDocument }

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
        folio.text = parts.joined(separator: "  ·  ")
        window?.subtitle = doc.kindLabel
    }

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { document?.undoManager }

    override func windowTitle(forDocumentDisplayName displayName: String) -> String { displayName }

    // MARK: Toolbar

    static let share = NSToolbarItem.Identifier("share")

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        var ids: [NSToolbarItem.Identifier] = []
        if sidebarItem != nil { ids += [.toggleSidebar, .sidebarTrackingSeparator] }
        ids += [.flexibleSpace, Self.share, .inspectorTrackingSeparator, .toggleInspector]
        return ids
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar) + [.space, .flexibleSpace]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch id {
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
        guard let url = document?.fileURL else { return [] }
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

    override func loadView() {
        let root = NSView()
        addChild(content)
        let inner = content.view
        inner.translatesAutoresizingMaskIntoConstraints = false
        folio.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(inner)
        root.addSubview(folio)
        NSLayoutConstraint.activate([
            inner.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            inner.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            inner.topAnchor.constraint(equalTo: root.topAnchor),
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
}

/// The folio bar (guide section 6.3): one line in Paper Mono 11 pt, like the folio line of a printed page.
final class FolioBar: NSView {
    private let label = NSTextField(labelWithString: "")
    private let rule = NSBox()

    var text: String {
        get { label.stringValue }
        set {
            label.stringValue = newValue
            setAccessibilityValue(newValue)
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        label.font = BrandFont.data
        label.textColor = Palette.inkSecondary
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        rule.boxType = .custom
        rule.borderWidth = 0
        rule.fillColor = Palette.rule
        rule.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rule)
        addSubview(label)
        NSLayoutConstraint.activate([
            rule.topAnchor.constraint(equalTo: topAnchor),
            rule.leadingAnchor.constraint(equalTo: leadingAnchor),
            rule.trailingAnchor.constraint(equalTo: trailingAnchor),
            rule.heightAnchor.constraint(equalToConstant: 1),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),
            label.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 0.5),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel("Document status")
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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Document").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Colophon(rows: rows)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    var rows: [(String, String)] {
        var out: [(String, String)] = []
        out.append(("FILE", document.fileURL?.lastPathComponent ?? document.displayName ?? "Untitled"))
        out.append(("KIND", document.kindLabel))
        if let url = document.fileURL {
            let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey, .fileSizeKey])
            if let d = values?.creationDate { out.append(("CREATED", d.formatted(date: .abbreviated, time: .shortened))) }
            if let d = values?.contentModificationDate { out.append(("MODIFIED", d.formatted(date: .abbreviated, time: .shortened))) }
            if let s = values?.fileSize { out.append(("SIZE", ByteCountFormatter.string(fromByteCount: Int64(s), countStyle: .file))) }
            out.append(("WHERE", (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath))
        }
        out.append(("SAVING", document.lastLosses.isEmpty ? "Saves with no loss" : "Saving can change \(document.lastLosses.map(\.id).joined(separator: ", "))"))
        return out
    }
}

/// Label and value pairs aligned on one column, like the colophon of a book.
struct Colophon: View {
    let rows: [(String, String)]

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    Text(row.0).font(.vLabel).tracking(0.6).foregroundStyle(Color.inkSecondary)
                    Text(row.1).font(.vDataLarge).foregroundStyle(Color.ink).textSelection(.enabled)
                }
            }
        }
    }
}
