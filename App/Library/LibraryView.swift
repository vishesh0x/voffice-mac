import AppKit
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
    let folder: String
    let size: Int64
    let modified: Date
    let family: DocumentFamily?
    var id: URL { url }

    init(url: URL) {
        self.url = url
        name = url.lastPathComponent
        folder = (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        size = Int64(values?.fileSize ?? 0)
        modified = values?.contentModificationDate ?? .distantPast
        family = FileFormat(formatVariant(ext: formatExt(name: url.lastPathComponent)) ?? formatExt(name: url.lastPathComponent)).family
    }
}

final class LibraryModel: ObservableObject {
    @Published var recents: [LibraryFile] = []

    func reload() {
        recents = NSDocumentController.shared.recentDocumentURLs.map(LibraryFile.init)
    }

    struct DayGroup: Identifiable {
        let title: String
        let files: [LibraryFile]
        var id: String { title }
    }

    /// The recent files in day groups, newest first ("TODAY · 22 DEC").
    var groups: [DayGroup] {
        let cal = Calendar.current
        let byDay = Dictionary(grouping: recents) { cal.startOfDay(for: $0.modified) }
        return byDay.keys.sorted(by: >).map { day in
            let date = day.formatted(.dateTime.day().month(.abbreviated)).uppercased()
            let title: String
            if cal.isDateInToday(day) { title = "TODAY · \(date)" }
            else if cal.isDateInYesterday(day) { title = "YESTERDAY · \(date)" }
            else { title = day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)).uppercased() }
            return DayGroup(title: title, files: (byDay[day] ?? []).sorted { $0.modified > $1.modified })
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
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in model.reload() }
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

/// The list view of the Library (guide 9): one row per file, day group headers, numbers right-aligned in Paper Mono.
struct RecentsList: View {
    @ObservedObject var model: LibraryModel
    @Binding var selection: Set<URL>

    var body: some View {
        List(selection: $selection) {
            ForEach(model.groups) { group in
                Section {
                    ForEach(group.files) { file in
                        FileRow(file: file)
                            .tag(file.url)
                            .contextMenu {
                                Button("Open") { open([file.url]) }
                                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
                            }
                    }
                } header: {
                    Text(group.title).font(.vLabel).tracking(0.6).foregroundStyle(Color.inkSecondary)
                }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .contextMenu(forSelectionType: URL.self) { _ in EmptyView() } primaryAction: { urls in open(Array(urls)) }
    }

    func open(_ urls: [URL]) {
        for url in urls {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
                if let error { NSApp.presentError(error) }
            }
        }
    }
}

struct FileRow: View {
    let file: LibraryFile
    @AppStorage(Prefs.listTextSize) private var textSize = 1

    var body: some View {
        HStack(spacing: 10) {
            // The kind ink as a 3 pt spine on a small page (guide 5.4).
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2).fill(Color.card)
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.rule, lineWidth: 1))
                Rectangle().fill(Color(nsColor: Palette.kind(file.family))).frame(width: 3)
            }
            .frame(width: 28, height: 36)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name).font(.vListName(textSize)).foregroundStyle(Color.ink).lineLimit(1).truncationMode(.middle)
                Text(file.folder).font(.vListData(textSize)).foregroundStyle(Color.inkSecondary).lineLimit(1).truncationMode(.head)
            }
            Spacer(minLength: 12)
            Text(ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file))
                .font(.vListData(textSize)).foregroundStyle(Color.inkSecondary).frame(width: 72, alignment: .trailing)
            Text(ShortDate.string(file.modified))
                .font(.vListData(textSize)).foregroundStyle(Color.inkSecondary).frame(width: 72, alignment: .trailing)
        }
        .frame(height: 44)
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
                List(selection: Binding(get: { family }, set: { if let f = $0 { family = f; template = "blank" } })) {
                    ForEach([DocumentFamily.document, .sheet, .slides], id: \.self) { f in
                        HStack {
                            Circle().fill(Color(nsColor: Palette.kind(f))).frame(width: 8, height: 8)
                            Text(DocumentFactory.label(f))
                        }
                        .tag(f)
                    }
                }
                .listStyle(.sidebar)
                .frame(width: 180)
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 24), count: 4), spacing: 24) {
                        ForEach(Self.templates[family] ?? [], id: \.id) { t in
                            VStack(alignment: .leading, spacing: 6) {
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 6).fill(Color.card)
                                        .overlay(RoundedRectangle(cornerRadius: 6)
                                            .stroke(template == t.id ? Color.accentColor : Color.rule, lineWidth: template == t.id ? 2 : 1))
                                    Rectangle().fill(Color(nsColor: Palette.kind(family))).frame(width: 3)
                                }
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
