import AppKit
import PDFKit
import VofficeKit

/// A word-processing document (.docx, .odt, .rtf, .doc, .md, .txt, .html, .epub).
@objc(WordDocument)
final class WordDocument: VofficeDocument {
    override class var family: DocumentFamily { .document }
    var file = WordFile.new()
    /// Reads the editor's text back into `file` (set by the editor; called before every save).
    var editorSync: (() -> Void)?

    override func read(_ data: Data, name: String) throws {
        file = try WordFile.read(data, name: name)
        format = file.format
    }

    override func write(ofType typeName: String) throws -> Data {
        if Thread.isMainThread { editorSync?() } else { DispatchQueue.main.sync { editorSync?() } }
        return try file.write(name: hintName(forType: typeName))
    }

    override func makeContentController() -> NSViewController { WordViewController(document: self) }

    override func folioText() -> String {
        let words = docWordCount(texts: file.doc.paras.map { runsPlain(runs: $0.runs) })
        return [ "\(words.formatted()) w", (format?.id ?? "docx").uppercased() ].joined(separator: "  ·  ")
    }
}

/// A spreadsheet (.xlsx, .ods, .csv, .xls).
@objc(SheetDocument)
final class SheetDocument: VofficeDocument {
    override class var family: DocumentFamily { .sheet }
    var workbook = Workbook.new()

    override func read(_ data: Data, name: String) throws {
        workbook = try Workbook.read(data, name: name)
        format = workbook.format
    }

    override func write(ofType typeName: String) throws -> Data {
        try workbook.write(name: hintName(forType: typeName))
    }

    override func makeContentController() -> NSViewController { SheetViewController(document: self) }

    override func folioText() -> String {
        "\(workbook.sheetCount) sh  ·  \((format?.id ?? "xlsx").uppercased())"
    }
}

extension Notification.Name {
    /// Posted with a slides document when another slide is selected.
    static let vofficeSlideSelected = Notification.Name("in.visheshraghuvanshi.voffice.slideSelected")
}

/// A presentation (.pptx, .odp, .ppt).
@objc(SlidesDocument)
final class SlidesDocument: VofficeDocument {
    override class var family: DocumentFamily { .slides }
    var slides: SlideFile?
    /// The slide shown on the canvas and selected in the navigator.
    var currentSlide = 0 {
        didSet { NotificationCenter.default.post(name: .vofficeSlideSelected, object: self) }
    }
    /// The slides as plain records, read from the core once after each change.
    private(set) lazy var deck: SlideDeck = slides?.deck() ?? SlideDeck(slides: [], wPt: 960, hPt: 540)

    /// Reads the slides from the core again after a change, and tells the views.
    func deckChanged() {
        deck = slides?.deck() ?? SlideDeck(slides: [], wPt: 960, hPt: 540)
        NotificationCenter.default.post(name: .vofficeDocumentChanged, object: self)
    }

    override func makeSidebarController() -> NSViewController? { SlideNavigatorController(document: self) }

    /// Speaker notes of a slide, as one undoable step.
    func setNotes(slide i: Int, old: String, new: String, handle: DeckHandle) {
        handle.setNotes(slide: Int32(i), text: new)
        undoManager?.registerUndo(withTarget: self) { doc in doc.setNotes(slide: i, old: new, new: old, handle: handle) }
        undoManager?.setActionName("Notes")
        deckChanged()
    }

    /// The text of paragraphs of a shape (by their reference ids), as one undoable step.
    func setTexts(_ texts: [Int64: String], old: [Int64: String]) {
        guard let handle = slides?.handle else { return }
        for (ref, text) in texts { handle.setText(refId: ref, text: text) }
        undoManager?.registerUndo(withTarget: self) { doc in doc.setTexts(old, old: texts) }
        undoManager?.setActionName("Typing")
        deckChanged()
    }

    // MARK: Slides (add, duplicate, delete, move)

    /// Changes the slides as one undoable step: Undo puts back the whole package as it was.
    private func changeSlides(_ name: String, _ change: (DeckHandle) -> Int?) {
        guard let file = slides else { return }
        let before = file.snapshot()
        let shownBefore = currentSlide
        guard let shown = change(file.handle) else { return }
        undoManager?.registerUndo(withTarget: self) { doc in doc.restoreSlides(before, shown: shownBefore, name: name) }
        undoManager?.setActionName(name)
        deckChanged()
        currentSlide = max(0, min(shown, deck.slides.count - 1))
    }

    private func restoreSlides(_ bytes: Data, shown: Int, name: String) {
        guard let file = slides, let back = try? file.restored(bytes) else { return }
        let now = file.snapshot()
        let shownNow = currentSlide
        slides = back
        undoManager?.registerUndo(withTarget: self) { doc in doc.restoreSlides(now, shown: shownNow, name: name) }
        undoManager?.setActionName(name)
        deckChanged()
        currentSlide = max(0, min(shown, deck.slides.count - 1))
    }

    /// Slide > New Slide (Shift+Cmd+N): a Title and Content slide after the current one.
    @objc func addSlide(_ sender: Any?) {
        let layouts = slideLayoutIds()
        let layout = layouts.count > 1 ? layouts[1] : (layouts.first ?? 0)
        let at = currentSlide
        changeSlides("New Slide") { h in h.addSlide(after: Int32(at), layout: Int32(layout), texts: []) ? at + 1 : nil }
    }

    /// Slide > Duplicate Slide (Cmd+D in the navigator).
    @objc func duplicateSlide(_ sender: Any?) {
        let at = currentSlide
        changeSlides("Duplicate Slide") { h in
            h.duplicate(i: Int32(at))
            return at + 1
        }
    }

    /// Slide > Delete Slide; the last slide stays.
    @objc func deleteSlide(_ sender: Any?) {
        guard deck.slides.count > 1 else { NSSound.beep(); return }
        let at = currentSlide
        changeSlides("Delete Slide") { h in
            h.delete(i: Int32(at))
            return at
        }
    }

    @objc func moveSlideUp(_ sender: Any?) {
        let at = currentSlide
        guard at > 0 else { NSSound.beep(); return }
        changeSlides("Move Slide") { h in
            h.moveSlide(i: Int32(at), to: Int32(at - 1))
            return at - 1
        }
    }

    @objc func moveSlideDown(_ sender: Any?) {
        let at = currentSlide
        guard at + 1 < deck.slides.count else { NSSound.beep(); return }
        changeSlides("Move Slide") { h in
            h.moveSlide(i: Int32(at), to: Int32(at + 1))
            return at + 1
        }
    }

    override func makeWindowControllers() {
        // A new untitled presentation has no file to read: it starts with one title slide.
        if slides == nil { slides = try? SlideFile.new() }
        super.makeWindowControllers()
    }

    override func read(_ data: Data, name: String) throws {
        let file = try SlideFile.read(data, name: name)
        slides = file
        format = file.format
    }

    override func write(ofType typeName: String) throws -> Data {
        guard let slides else { throw FileProblem("The presentation is empty.") }
        return try slides.write(name: hintName(forType: typeName))
    }

    override func makeContentController() -> NSViewController { SlidesViewController(document: self) }

    override func folioText() -> String {
        let count = deck.slides.count
        let hidden = deck.slides.filter(\.hidden).count
        var parts = ["slide \(min(currentSlide + 1, count)) / \(count)"]
        if hidden > 0 { parts.append("\(hidden) hidden") }
        parts.append((format?.id ?? "pptx").uppercased())
        return parts.joined(separator: "  ·  ")
    }

    // MARK: Play

    /// Play > Play Slideshow (Opt+Cmd+P): from the selected slide.
    @objc func playSlideshow(_ sender: Any?) {
        windowControllers.first?.window?.makeFirstResponder(nil)
        SlideShow.play(deck, from: currentSlide)
    }

    /// Play > Play from Start (Opt+Shift+Cmd+P).
    @objc func playFromStart(_ sender: Any?) {
        windowControllers.first?.window?.makeFirstResponder(nil)
        SlideShow.play(deck, from: 0)
    }

    /// Play > Rehearse Slideshow: the presenter display in a window.
    @objc func rehearseSlideshow(_ sender: Any?) {
        SlideShow.play(deck, from: currentSlide, rehearse: true)
    }

    /// Play > Use Presenter Display: with two displays, the presenter display shows on the other one.
    @objc func toggleUsePresenterDisplay(_ sender: Any?) {
        let on = UserDefaults.standard.bool(forKey: Prefs.usePresenterDisplay)
        UserDefaults.standard.set(!on, forKey: Prefs.usePresenterDisplay)
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(toggleUsePresenterDisplay(_:)):
            (item as? NSMenuItem)?.state = UserDefaults.standard.bool(forKey: Prefs.usePresenterDisplay) ? .on : .off
            return true
        case #selector(playSlideshow(_:)), #selector(playFromStart(_:)), #selector(rehearseSlideshow(_:)):
            return deck.slides.contains { !$0.hidden }
        default:
            return super.validateUserInterfaceItem(item)
        }
    }
}

/// A PDF, shown with PDFKit; every change to the file goes through the core.
@objc(PDFFileDocument)
final class PDFFileDocument: VofficeDocument {
    override class var family: DocumentFamily { .pdf }
    var pdf: PDFDocument?
    /// One PDFKit view for the window: the content shows it, the sidebar's thumbnails follow it.
    lazy var pdfView: PDFView = PDFView()

    override func makeSidebarController() -> NSViewController? { PDFThumbnailsController(document: self) }

    /// The bytes of the PDF as it is now. Page changes go through the core on these bytes (review 1, R1-6): PDFKit
    /// shows the file, but it never writes it, so it cannot drop parts that it does not keep.
    var bytes = Data()

    override func read(_ data: Data, name: String) throws {
        guard let doc = PDFDocument(data: data) else { throw FileProblem("This PDF is damaged or is not a PDF.") }
        pdf = doc
        bytes = data
        format = FileFormat("pdf")
    }

    override func write(ofType typeName: String) throws -> Data {
        guard !bytes.isEmpty else { throw FileProblem("There is no PDF to save.") }
        return bytes
    }

    /// Shows other bytes of the PDF (after a page change or its Undo) on the page `page`.
    func show(_ data: Data, page: Int) {
        guard let doc = PDFDocument(data: data) else { return }
        bytes = data
        pdf = doc
        pdfView.document = doc
        if let p = doc.page(at: max(0, min(page, doc.pageCount - 1))) { pdfView.go(to: p) }
        NotificationCenter.default.post(name: .vofficeDocumentChanged, object: self)
    }

    /// Runs the core's page organiser on the bytes, as one undoable step.
    func organize(_ edits: [PageEditRec], name: String, page: Int) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("voffice-pdf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = folder.appendingPathComponent("in.pdf"), output = folder.appendingPathComponent("out.pdf")
        try bytes.write(to: input)
        do {
            try pdfOrganize(input: input.path, edits: edits, output: output.path)
        } catch {
            throw FileProblem.from(error)
        }
        let result = try Data(contentsOf: output)
        let before = bytes
        let pageBefore = pdf.flatMap { doc in pdfView.currentPage.map { doc.index(for: $0) } } ?? 0
        registerRestore(before, page: pageBefore, name: name)
        show(result, page: page)
    }

    private func registerRestore(_ data: Data, page: Int, name: String) {
        undoManager?.registerUndo(withTarget: self) { doc in
            let now = doc.bytes
            let pageNow = doc.pdf.flatMap { d in doc.pdfView.currentPage.map { d.index(for: $0) } } ?? 0
            doc.registerRestore(now, page: pageNow, name: name)
            doc.show(data, page: page)
        }
        undoManager?.setActionName(name)
    }

    /// True when the PDF has digital signatures (a page change makes them not valid).
    func isSigned() -> Bool {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("voffice-sig-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: file) }
        guard (try? bytes.write(to: file)) != nil else { return false }
        return !((try? pdfVerifySignatures(input: file.path)) ?? []).isEmpty
    }

    override func makeContentController() -> NSViewController { PDFViewController(document: self) }

    override func folioText() -> String {
        let pages = pdf?.pageCount ?? 0
        let current = pdfView.currentPage.flatMap { pdf?.index(for: $0) }.map { $0 + 1 } ?? 1
        let size = ByteCountFormatter.string(fromByteCount: Int64(originalBytes?.count ?? 0), countStyle: .file)
        return "p \(min(current, max(pages, 1))) / \(pages)  ·  PDF  ·  \(size)"
    }
}
