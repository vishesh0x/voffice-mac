import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers
import VofficeKit

/// The Library window (guide section 9): one window, opened at launch when no document is open.
final class LibraryWindowController: NSWindowController {
    static let shared: LibraryWindowController = {
        let host = NSHostingController(rootView: LibraryView())
        host.sceneBridgingOptions = [.toolbars, .title]
        let window = NSWindow(contentViewController: host)
        window.title = "Library"
        window.setContentSize(NSSize(width: 1040, height: 680))
        window.minSize = NSSize(width: 720, height: 460)
        window.styleMask.insert(.fullSizeContentView)
        window.toolbarStyle = .unified
        window.setFrameAutosaveName("VofficeLibrary")
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        return LibraryWindowController(window: window)
    }()
}

/// A file in the Library list: what Finder knows about it, read once.
struct LibraryFile: Identifiable, Hashable {
    let url: URL
    let name: String
    /// The folder as Finder names it ("Documents", "iCloud Drive › Work").
    let folder: String
    /// The full folder path, for the tooltip.
    let folderPath: String
    let size: Int64
    let modified: Date
    /// When Voffice last opened the file (or, if it does not know, when the file last changed).
    let opened: Date
    let family: DocumentFamily?
    var id: URL { url }

    init(url: URL) {
        self.url = url
        name = url.lastPathComponent
        let parent = url.deletingLastPathComponent()
        folder = FolderName.display(parent)
        folderPath = parent.path
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        size = Int64(values?.fileSize ?? 0)
        modified = values?.contentModificationDate ?? .distantPast
        opened = OpenedDates.date(url) ?? modified
        family = FileFormat(formatVariant(ext: formatExt(name: url.lastPathComponent)) ?? formatExt(name: url.lastPathComponent)).family
    }

    /// The kind ink: the family's, else documents for text and code, the picture ink for pictures, and inkSecondary
    /// for a file that Voffice cannot open.
    var ink: NSColor {
        if let family { return Palette.kind(family) }
        if let fileType = UTType(filenameExtension: url.pathExtension) {
            if fileType.conforms(to: .image) { return Palette.kindImage }
            if fileType.conforms(to: .text) || fileType.conforms(to: .sourceCode) { return Palette.kind(.document) }
        }
        return Palette.inkSecondary
    }

    /// "1 KB", "86 KB", "4.1 MB" (no bytes: Finder's list view rounds small files up to 1 KB too).
    var sizeText: String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useKB, .useMB, .useGB]
        return f.string(fromByteCount: max(size, 1))
    }
}

/// When Voffice last opened each file, so that Recents groups by the day a file was opened, not by the day it was
/// last changed (review 1, R2-7).
enum OpenedDates {
    private static let key = "OpenedDates"

    static func mark(_ url: URL) {
        var all = UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]
        all[url.standardizedFileURL.path] = Date().timeIntervalSince1970
        if all.count > 300 {
            for (path, _) in all.sorted(by: { $0.value < $1.value }).prefix(all.count - 300) { all[path] = nil }
        }
        UserDefaults.standard.set(all, forKey: key)
    }

    static func date(_ url: URL) -> Date? {
        let all = UserDefaults.standard.dictionary(forKey: key) as? [String: Double]
        return all?[url.standardizedFileURL.path].map { Date(timeIntervalSince1970: $0) }
    }
}

/// Folder names the way Finder shows them. In the sandbox, NSHomeDirectory() is the app's container, so the real home
/// folder comes from the user database.
enum FolderName {
    static let home: String = {
        if let entry = getpwuid(getuid()), let dir = entry.pointee.pw_dir { return String(cString: dir) }
        return NSHomeDirectory()
    }()

    static func display(_ folder: URL) -> String {
        let path = folder.standardizedFileURL.path
        let cloud = home + "/Library/Mobile Documents/com~apple~CloudDocs"
        func parts(_ rest: Substring) -> String { rest.split(separator: "/").joined(separator: " › ") }
        if path == cloud { return "iCloud Drive" }
        if path.hasPrefix(cloud + "/") { return "iCloud Drive › " + parts(path.dropFirst(cloud.count + 1)) }
        if path == home { return "Home" }
        if path.hasPrefix(home + "/") { return parts(path.dropFirst(home.count + 1)) }
        return path
    }
}

final class LibraryModel: ObservableObject {
    @Published var recents: [LibraryFile] = []

    /// Reads the recent files' details off the main thread; files that are gone are left out (review 1, R2-8, R3-14).
    func reload() {
        let urls = NSDocumentController.shared.recentDocumentURLs
        DispatchQueue.global(qos: .userInitiated).async {
            // Leave out a file only when it is sure to be gone; a file the sandbox does not let us check stays.
            let files = urls.filter { url in
                do { return try url.checkResourceIsReachable() } catch {
                    return (error as NSError).code != NSFileReadNoSuchFileError
                }
            }.map(LibraryFile.init)
            DispatchQueue.main.async { self.recents = files }
        }
    }

    struct DayGroup: Identifiable {
        let title: String
        let files: [LibraryFile]
        var id: String { title }
    }

    /// The recent files in day groups, newest first: "TODAY · 22 DEC", "YESTERDAY · 21 DEC", "28 NOV", "20 AUG 2025".
    var groups: [DayGroup] {
        let cal = Calendar.current
        let byDay = Dictionary(grouping: recents) { cal.startOfDay(for: $0.opened) }
        return byDay.keys.sorted(by: >).map { day in
            let sameYear = cal.component(.year, from: day) == cal.component(.year, from: Date())
            let date = (sameYear ? day.formatted(.dateTime.day().month(.abbreviated))
                                 : day.formatted(.dateTime.day().month(.abbreviated).year())).uppercased()
            let title: String
            if cal.isDateInToday(day) { title = "TODAY · \(date)" }
            else if cal.isDateInYesterday(day) { title = "YESTERDAY · \(date)" }
            else { title = date }
            return DayGroup(title: title, files: (byDay[day] ?? []).sorted { $0.opened > $1.opened })
        }
    }
}

enum LibrarySection: Hashable {
    case recents
}

struct LibraryView: View {
    @StateObject private var model = LibraryModel()
    @State private var section: LibrarySection? = .recents
    @State private var selection = Set<URL>()
    @State private var choosingTemplate = false
    @State private var dropTargeted = false

    var body: some View {
        NavigationSplitView {
            List(selection: $section) {
                Section("Library") {
                    Label("Recents", systemImage: "clock").tag(LibrarySection.recents)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 280)
        } detail: {
            ZStack(alignment: .topLeading) {
                Color.paper.ignoresSafeArea()
                if model.recents.isEmpty {
                    EmptyRecents(onNew: { choosingTemplate = true }, onOpen: openPanel)
                } else {
                    RecentsList(model: model, selection: $selection)
                }
            }
            .navigationTitle("Recents")
            // Files dropped on the Library open (guide 8.7), with a 2 pt vermilion outline while they are over it.
            .overlay {
                if dropTargeted {
                    RoundedRectangle(cornerRadius: 8).stroke(Color.vermilion, lineWidth: 2).padding(4).allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
                for provider in providers {
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        DispatchQueue.main.async {
                            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                                if let error { NSApp.presentError(error) }
                            }
                        }
                    }
                }
                return !providers.isEmpty
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Document") { DocumentFactory.newBlank(.document) }
                    Button("Spreadsheet") { DocumentFactory.newBlank(.sheet) }
                    Button("Presentation") { DocumentFactory.newBlank(.slides) }
                    Divider()
                    Button("From Template…") { choosingTemplate = true }
                } label: {
                    Label("New", systemImage: "plus")
                }
                .help("New")
            }
        }
        .sheet(isPresented: $choosingTemplate) {
            TemplateChooser(isPresented: $choosingTemplate)
        }
        .onAppear { model.reload() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            // Only when the Library window itself becomes key.
            if (note.object as? NSWindow) === LibraryWindowController.shared.window { model.reload() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .vofficeShowTemplates)) { _ in choosingTemplate = true }
    }

    func openPanel() {
        NSDocumentController.shared.openDocument(nil)
    }
}

extension Notification.Name {
    /// Asks the Library to show the template chooser (File > New…).
    static let vofficeShowTemplates = Notification.Name("in.visheshraghuvanshi.voffice.showTemplates")
}

/// The empty Recents state (guide 8.4): left-aligned, plain words, the real next actions.
struct EmptyRecents: View {
    let onNew: () -> Void
    let onOpen: () -> Void
    @AppStorage(Prefs.listTextSize) private var textSize = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                VofficeMark().frame(width: 40, height: 36)
                Text("Nothing opened yet").font(.vHeading2).foregroundStyle(Color.ink)
            }
            Text("Open a file, or drag files here. Voffice works offline and keeps your files where they are.")
                .font(.vListBody(textSize))
                .foregroundStyle(Color.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("New…", action: onNew).keyboardShortcut(.defaultAction)
                Button("Open…", action: onOpen)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: 420, alignment: .leading)
        .padding(.leading, 32)
        .padding(.top, 32)
    }
}

/// The selection look of content lists (review 3, S2): a quiet ink fill, and a 2 pt vermilion edge while the list
/// has focus in the key window. Never a block of accent colour.
struct QuietSelection: View {
    let selected: Bool
    let focused: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.controlActiveState) private var active

    var body: some View {
        if selected {
            let live = focused && active != .inactive
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(live ? Color.ink.opacity(scheme == .dark ? 0.12 : 0.10) : Color.rule.opacity(0.4))
                if live {
                    UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 6).fill(Color.vermilion).frame(width: 2)
                }
            }
        } else {
            Color.clear
        }
    }
}

/// The list view of the Library (guide 9): one row per file, day group headers, numbers right-aligned in Paper Mono.
/// Drawn by hand (not a List) so that the selection is quiet; the keys follow Finder's list view.
struct RecentsList: View {
    @ObservedObject var model: LibraryModel
    @Binding var selection: Set<URL>
    @FocusState private var focused: Bool
    @State private var anchor: URL?

    private var flat: [URL] { model.groups.flatMap { $0.files.map(\.url) } }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(model.groups) { group in
                        Text(group.title).font(.vLabel).tracking(0.6).foregroundStyle(Color.inkSecondary)
                            .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 6)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(group.files) { file in
                            let isSelected = selection.contains(file.url)
                            FileRow(file: file)
                                .padding(.horizontal, 10)
                                .background(QuietSelection(selected: isSelected, focused: focused))
                                .padding(.horizontal, 10)
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) { open([file.url]) }
                                .onTapGesture { click(file.url) }
                                .id(file.url)
                                .contextMenu {
                                    Button("Open") { open(selection.contains(file.url) ? Array(selection) : [file.url]) }
                                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
                                }
                                .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
                                .accessibilityAction { open([file.url]) }
                        }
                    }
                }
                .padding(.bottom, 16)
            }
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .onKeyPress(.downArrow) { move(1, proxy); return .handled }
            .onKeyPress(.upArrow) { move(-1, proxy); return .handled }
            .onKeyPress(.return) { open(flat.filter { selection.contains($0) }); return .handled }
            .onKeyPress(keys: ["a"]) { press in
                guard press.modifiers.contains(.command) else { return .ignored }
                selection = Set(flat)
                return .handled
            }
            .onAppear { focused = true }
        }
    }

    /// A click selects one file; Cmd adds or removes it; Shift selects the range from the last click.
    private func click(_ url: URL) {
        focused = true
        let mods = NSEvent.modifierFlags
        if mods.contains(.command) {
            if selection.contains(url) { selection.remove(url) } else { selection.insert(url) }
            anchor = url
        } else if mods.contains(.shift), let anchor, let a = flat.firstIndex(of: anchor), let b = flat.firstIndex(of: url) {
            selection = Set(flat[min(a, b)...max(a, b)])
        } else {
            selection = [url]
            anchor = url
        }
    }

    private func move(_ step: Int, _ proxy: ScrollViewProxy) {
        let list = flat
        guard !list.isEmpty else { return }
        let current = anchor.flatMap { list.firstIndex(of: $0) } ?? (step > 0 ? -1 : list.count)
        let next = list[max(0, min(list.count - 1, current + step))]
        selection = [next]
        anchor = next
        proxy.scrollTo(next)
    }

    func open(_ urls: [URL]) {
        for url in urls {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                if let error { NSApp.presentError(error) }
            }
        }
    }
}

/// A small white page (white in both modes: it is the document, guide 5.4) with the kind ink as a 3 pt spine, and
/// the real first page from Quick Look when it is there.
struct PageThumbnail: View {
    let url: URL?
    let ink: NSColor
    var corner: CGFloat = 2
    var preview: NSImage? = nil
    @State private var image: NSImage?

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: corner).fill(Color.white)
            if let shown = preview ?? image {
                Image(nsImage: shown).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                    .clipShape(RoundedRectangle(cornerRadius: corner))
            } else {
                PageLines().padding(EdgeInsets(top: 6, leading: 7, bottom: 6, trailing: 4))
            }
            RoundedRectangle(cornerRadius: corner).stroke(Color.rule, lineWidth: 1)
            Rectangle().fill(Color(nsColor: ink)).frame(width: 3)
        }
        .task(id: url) { await load() }
        .accessibilityHidden(true)
    }

    private func load() async {
        guard preview == nil, let url else { return }
        if let cached = ThumbnailCache.shared.object(forKey: url as NSURL) {
            image = cached
            return
        }
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 56, height: 72),
                                                   scale: NSScreen.main?.backingScaleFactor ?? 2,
                                                   representationTypes: .thumbnail)
        guard let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else { return }
        ThumbnailCache.shared.setObject(rep.nsImage, forKey: url as NSURL)
        image = rep.nsImage
    }
}

enum ThumbnailCache {
    static let shared = NSCache<NSURL, NSImage>()
}

/// Grey text lines on a page that has no picture yet, so it reads as a page (review 3, S3).
struct PageLines: View {
    var count = 5

    var body: some View {
        GeometryReader { g in
            let widths: [CGFloat] = [0.9, 0.75, 0.85, 0.6, 0.8, 0.7, 0.88]
            let gap = max(2, g.size.height / CGFloat(count * 3))
            VStack(alignment: .leading, spacing: gap) {
                ForEach(0..<count, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1).fill(Color(red: 0xD8 / 255, green: 0xD3 / 255, blue: 0xC8 / 255))
                        .frame(width: g.size.width * widths[i % widths.count], height: max(1.5, gap * 0.9))
                }
            }
        }
    }
}

struct FileRow: View {
    let file: LibraryFile
    @AppStorage(Prefs.listTextSize) private var textSize = 1

    var body: some View {
        HStack(spacing: 10) {
            PageThumbnail(url: file.url, ink: file.ink)
                .frame(width: 28, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name).font(.vListName(textSize)).foregroundStyle(Color.ink).lineLimit(1).truncationMode(.middle)
                Text(file.folder).font(.vListData(textSize)).foregroundStyle(Color.inkSecondary).lineLimit(1).truncationMode(.head)
                    .help(file.folderPath)
            }
            Spacer(minLength: 12)
            Text(file.sizeText)
                .font(.vListData(textSize)).foregroundStyle(Color.inkSecondary).frame(width: 72, alignment: .trailing)
            Text(ShortDate.string(file.modified))
                .font(.vListData(textSize)).foregroundStyle(Color.inkSecondary).frame(width: 72, alignment: .trailing)
        }
        .frame(height: 48)
        .accessibilityElement(children: .combine)
    }
}

/// The template chooser (guide 9.2): kinds on the left, templates on the right, Blank first.
struct TemplateChooser: View {
    @Binding var isPresented: Bool
    @State private var family: DocumentFamily = .document
    @State private var template = "blank"

    static let templates: [DocumentFamily: [(id: String, name: String)]] = [
        .document: [("blank", "Blank"), ("letter", "Letter"), ("resume", "Résumé"), ("meeting", "Meeting Notes"),
                    ("report", "Report"), ("proposal", "Proposal")],
        .sheet: [("blank", "Blank"), ("budget", "Budget"), ("invoice", "Invoice"), ("tasks", "Tasks"), ("grades", "Grades"),
                 ("expenses", "Expenses")],
        .slides: [("blank", "Blank")],
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Choose a Template").font(.vHeading1).foregroundStyle(Color.ink)
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach([DocumentFamily.document, .sheet, .slides], id: \.self) { f in
                        Button {
                            family = f
                            template = "blank"
                        } label: {
                            HStack(spacing: 8) {
                                Circle().fill(Color(nsColor: Palette.kind(f))).frame(width: 8, height: 8)
                                Text(DocumentFactory.label(f)).foregroundStyle(Color.ink)
                                Spacer()
                            }
                            .padding(.vertical, 6).padding(.leading, 10)
                            .background(QuietSelection(selected: family == f, focused: true))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(family == f ? .isSelected : [])
                    }
                    Spacer()
                }
                .frame(width: 180)
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 24), count: 4), spacing: 24) {
                        ForEach(Self.templates[family] ?? [], id: \.id) { t in
                            VStack(alignment: .leading, spacing: 6) {
                                PageThumbnail(url: nil, ink: Palette.kind(family), corner: 6,
                                              preview: TemplatePreview.image(family, t.id))
                                    .overlay(RoundedRectangle(cornerRadius: 6)
                                        .stroke(template == t.id ? Color.accentColor : Color.clear, lineWidth: 2))
                                    .aspectRatio(family == .slides ? 16.0 / 9.0 : 0.77, contentMode: .fit)
                                Text(t.name).font(.vName).foregroundStyle(Color.ink)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { create(t.id) }
                            .onTapGesture { template = t.id }
                            .accessibilityAddTraits(template == t.id ? .isSelected : [])
                            .accessibilityAction { create(t.id) }
                        }
                    }
                    .padding(4)
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { isPresented = false }.keyboardShortcut(.cancelAction)
                Button("Create") { create(template) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 860, height: 600)
    }

    func create(_ id: String) {
        isPresented = false
        DocumentFactory.new(family, template: id)
    }
}

/// Makes new documents of each kind, blank or from a core template.
enum DocumentFactory {
    static func label(_ f: DocumentFamily) -> String {
        switch f {
        case .document: return "Document"
        case .sheet: return "Spreadsheet"
        case .slides: return "Presentation"
        case .pdf: return "PDF"
        }
    }

    static var lastFamily: DocumentFamily {
        get { DocumentFamily(rawValue: UserDefaults.standard.string(forKey: "lastNewKind") ?? "") ?? .document }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "lastNewKind") }
    }

    static func newBlank(_ family: DocumentFamily) { new(family, template: "blank") }

    static func new(_ family: DocumentFamily, template: String) {
        lastFamily = family
        let controller = NSDocumentController.shared
        let doc: VofficeDocument
        switch family {
        case .document:
            let d = WordDocument()
            d.file = WordFile.new(template: template)
            d.fileType = VofficeTypes.docx.identifier
            doc = d
        case .sheet:
            let d = SheetDocument()
            d.workbook = Workbook.new(template: template)
            d.fileType = VofficeTypes.xlsx.identifier
            doc = d
        case .slides:
            let d = SlidesDocument()
            d.fileType = VofficeTypes.pptx.identifier
            doc = d
        case .pdf:
            return
        }
        controller.addDocument(doc)
        doc.makeWindowControllers()
        doc.showWindows()
    }
}

/// The first page of each template, drawn once with the core's own content and kept (review 3, S3; review 2, L2).
enum TemplatePreview {
    private static var cache: [String: NSImage] = [:]

    static func image(_ family: DocumentFamily, _ id: String) -> NSImage? {
        let key = "\(family.rawValue)/\(id)"
        if let hit = cache[key] { return hit }
        let made: NSImage?
        switch family {
        case .document: made = document(id)
        case .sheet: made = sheet(id)
        case .slides: made = slides()
        case .pdf: made = nil
        }
        cache[key] = made
        return made
    }

    /// An A4 page with the template's text at its own fonts, 1 / 3 of the real size.
    private static func document(_ id: String) -> NSImage? {
        let text = DocText(doc: WordFile.new(template: id).doc).attributedString()
        guard text.length > 0 else { return nil }
        let page = NSSize(width: 595, height: 842)
        return NSImage(size: NSSize(width: 198, height: 280), flipped: true) { rect in
            NSColor.white.setFill()
            rect.fill()
            NSGraphicsContext.current?.cgContext.scaleBy(x: rect.width / page.width, y: rect.height / page.height)
            text.draw(with: NSRect(x: 64, y: 64, width: page.width - 128, height: page.height - 128),
                      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            return true
        }
    }

    /// The first rows and columns of the template's sheet, with grid lines.
    private static func sheet(_ id: String) -> NSImage? {
        let book = Workbook.new(template: id)
        let rows = 22, cols = 5
        return NSImage(size: NSSize(width: 198, height: 257), flipped: true) { rect in
            NSColor.white.setFill()
            rect.fill()
            let cw = (rect.width - 16) / CGFloat(cols), rh = (rect.height - 16) / CGFloat(rows)
            let rule = NSColor(red: 0xE7 / 255, green: 0xE3 / 255, blue: 0xDA / 255, alpha: 1)
            rule.setFill()
            for r in 0...rows { NSRect(x: 8, y: 8 + CGFloat(r) * rh, width: rect.width - 16, height: 0.5).fill() }
            for c in 0...cols { NSRect(x: 8 + CGFloat(c) * cw, y: 8, width: 0.5, height: rect.height - 16).fill() }
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 5.5), .foregroundColor: NSColor.black]
            for r in 0..<rows {
                for c in 0..<cols {
                    let shown = book.shown(sheet: 0, row: r, col: c)
                    guard !shown.isEmpty else { continue }
                    (shown as NSString).draw(with: NSRect(x: 9.5 + CGFloat(c) * cw, y: 8 + CGFloat(r) * rh + 1, width: cw - 3, height: rh),
                                             options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attrs)
                }
            }
            return true
        }
    }

    /// The first slide of a new deck.
    private static func slides() -> NSImage? {
        guard let file = try? SlideFile.new() else { return nil }
        let deck = file.deck()
        guard let first = deck.slides.first, let cg = SlideRenderer.image(first, deck: deck, pixelWidth: 480) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: 240, height: 240 * CGFloat(deck.hPt) / CGFloat(max(deck.wPt, 1))))
    }
}
