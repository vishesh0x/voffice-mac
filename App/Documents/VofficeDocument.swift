import AppKit
import UniformTypeIdentifiers
import VofficeKit

/// What every Voffice document has in common: the file family, the format the core read, the bytes of the file as it
/// was opened (for the core's save check), and one window with the shared frame (toolbar, sidebar, content, inspector,
/// folio bar). Subclasses read and write their own model through the core.
class VofficeDocument: NSDocument {
    /// The family of this document class (its colour, toolbar and menus).
    class var family: DocumentFamily { .document }

    /// The format the core read the file as; nil for a new document.
    var format: FileFormat?
    /// The bytes of the file when it was opened or last saved (the core's save check puts unchanged parts back).
    var originalBytes: Data?
    /// What the last save could not keep (shown in the folio bar and in the Document tab).
    var lastLosses: [SaveLoss] = []
    /// True when the file opened as a copy (old binary formats, a file whose content is not what its name says):
    /// saving writes a new modern file.
    var opensAsCopy = false

    /// The notice bar of the window (guide section 8.5), or nil.
    var notice: Notice? {
        didSet { NotificationCenter.default.post(name: .vofficeNoticeChanged, object: self) }
    }

    /// True when the person said Save on the save-loss sheet for this file in this session (guide section 8.6: ask
    /// on the first save only).
    var lossAccepted = false
    /// The bytes of a check that ran just before a save, kept so that the save does not write the model twice.
    private var prepared: (type: String, bytes: Data, losses: [SaveLoss])?

    // Documents save on their own (guide section 4.1). A save over a file that the core says can lose content asks
    // first (SaveLossSheet.swift): until the person says Save, autosave writes to a separate file and the original stays.
    // Settings > General can turn autosave off.
    override class var autosavesInPlace: Bool { Prefs.autosaves }
    override class var preservesVersions: Bool { true }
    override class func canConcurrentlyReadDocuments(ofType typeName: String) -> Bool { true }

    /// A file name with the right extension for the core's name hints ("Report.docx").
    func hintName(forType typeName: String) -> String {
        let ext = UTType(typeName)?.preferredFilenameExtension ?? "bin"
        let base = fileURL?.deletingPathExtension().lastPathComponent ?? displayName ?? "file"
        return "\(base).\(ext)"
    }

    /// The name the file has on disk (for reading), or a hint from the type.
    func readName(ofType typeName: String) -> String {
        fileURL?.lastPathComponent ?? hintName(forType: typeName)
    }

    /// Runs the core's save check against the file as it was opened: parts the writer could not make go back unchanged,
    /// and what is still lost is remembered for the folio bar.
    func checked(_ saved: Data, ofType typeName: String) -> Data {
        guard let original = originalBytes, !original.isEmpty, !opensAsCopy else {
            lastLosses = []
            return saved
        }
        let check = saveCheck(fileName: hintName(forType: typeName), original: original, saved: saved)
        lastLosses = check.losses
        return check.kept.isEmpty ? saved : check.bytes
    }

    /// What a save as `typeName` would write and lose, without writing the file. The result is kept for the save
    /// that follows (`data(ofType:)`).
    func prepareSave(ofType typeName: String) throws -> [SaveLoss] {
        prepared = nil
        let saved = try write(ofType: typeName)
        let kept = lastLosses
        let out = checked(saved, ofType: typeName)
        let losses = lastLosses
        lastLosses = kept
        prepared = (typeName, out, losses)
        return losses
    }

    /// Forgets the kept check (the model can change before the next save).
    func dropPreparedSave() { prepared = nil }

    // A change to the model makes a kept check old.
    override func updateChangeCount(_ change: NSDocument.ChangeType) {
        prepared = nil
        super.updateChangeCount(change)
    }

    override func data(ofType typeName: String) throws -> Data {
        let out: Data
        if let p = prepared, p.type == typeName {
            out = p.bytes
            lastLosses = p.losses
        } else {
            out = checked(try write(ofType: typeName), ofType: typeName)
        }
        prepared = nil
        if updatesOriginal { originalBytes = out }
        return out
    }

    /// False while a save writes somewhere that is not the document's own file (a copy, a separate autosave): the
    /// bytes of the opened file stay the base of the save check.
    private var updatesOriginal = true

    override func save(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType,
                       completionHandler: @escaping (Error?) -> Void) {
        if saveOperation == .autosaveInPlaceOperation, !lossQuestion(for: url, ofType: typeName).isEmpty {
            // The person has not said Save yet: keep the changes in a separate file, and leave the original as it is.
            // (The bytes of the check are written there: they are the same save.)
            guard let elsewhere = separateAutosaveURL(ofType: typeName) else {
                completionHandler(nil)
                return
            }
            updatesOriginal = false
            super.save(to: elsewhere, ofType: typeName, for: .autosaveElsewhereOperation) { [weak self] error in
                self?.updatesOriginal = true
                if error == nil { self?.autosavedContentsFileURL = elsewhere }
                completionHandler(error)
            }
            return
        }
        updatesOriginal = !(saveOperation == .saveToOperation || saveOperation == .autosaveElsewhereOperation)
        super.save(to: url, ofType: typeName, for: saveOperation) { [weak self] error in
            self?.updatesOriginal = true
            completionHandler(error)
            if error == nil {
                NotificationCenter.default.post(name: .vofficeDocumentChanged, object: self)
                if saveOperation == .saveOperation || saveOperation == .saveAsOperation || saveOperation == .saveToOperation {
                    NotificationCenter.default.post(name: .vofficeDocumentSaved, object: self)
                }
            }
        }
    }

    // File > Save over a file that can lose content asks first (SaveLossSheet.swift).
    override func save(_ sender: Any?) {
        guard let url = fileURL, let fileTypeName = fileType else { super.save(sender); return }
        let losses = lossQuestion(for: url, ofType: fileTypeName)
        dropPreparedSave()
        guard !losses.isEmpty else { super.save(sender); return }
        askBeforeLossySave(losses, closing: false) { [weak self] choice in
            switch choice {
            case .save: self?.saveAfterAnswer(sender)
            case .saveCopy: self?.saveCopyAs()
            case .dontSave, .cancel: break
            }
        }
    }

    private func saveAfterAnswer(_ sender: Any?) { super.save(sender) }

    // With autosave, closing a window saves without a question. A file that can lose content asks first.
    override func canClose(withDelegate delegate: Any, shouldClose shouldCloseSelector: Selector?,
                           contextInfo: UnsafeMutableRawPointer?) {
        guard isDocumentEdited, let url = fileURL, let fileTypeName = fileType else {
            super.canClose(withDelegate: delegate, shouldClose: shouldCloseSelector, contextInfo: contextInfo)
            return
        }
        let losses = lossQuestion(for: url, ofType: fileTypeName)
        dropPreparedSave()
        guard !losses.isEmpty else {
            super.canClose(withDelegate: delegate, shouldClose: shouldCloseSelector, contextInfo: contextInfo)
            return
        }
        askBeforeLossySave(losses, closing: true) { [weak self] choice in
            guard let self else { return }
            switch choice {
            case .save where Self.autosavesInPlace:
                self.closeAfterAnswer(delegate, shouldCloseSelector, contextInfo)
            case .save:
                // Without autosave, the close would ask "Do you want to save" again: save here, then close.
                self.save(to: url, ofType: fileTypeName, for: .saveOperation) { error in
                    self.answerClose(delegate, shouldCloseSelector, contextInfo, error == nil)
                }
            case .saveCopy:
                self.answerClose(delegate, shouldCloseSelector, contextInfo, false)
                self.saveCopyAs()
            case .dontSave:
                if let autosaved = self.autosavedContentsFileURL {
                    try? FileManager.default.removeItem(at: autosaved)
                    self.autosavedContentsFileURL = nil
                }
                self.answerClose(delegate, shouldCloseSelector, contextInfo, true)
            case .cancel:
                self.answerClose(delegate, shouldCloseSelector, contextInfo, false)
            }
        }
    }

    private func closeAfterAnswer(_ delegate: Any, _ selector: Selector?, _ contextInfo: UnsafeMutableRawPointer?) {
        super.canClose(withDelegate: delegate, shouldClose: selector, contextInfo: contextInfo)
    }

    // A new file is saved first in the folder of Settings > General.
    override func prepareSavePanel(_ savePanel: NSSavePanel) -> Bool {
        if fileURL == nil, let folder = Prefs.newFilesFolder { savePanel.directoryURL = folder }
        return super.prepareSavePanel(savePanel)
    }

    /// The file for autosaves while a save over the original waits for the person's answer.
    private func separateAutosaveURL(ofType typeName: String) -> URL? {
        if let url = autosavedContentsFileURL { return url }
        guard let folder = try? FileManager.default.url(for: .autosavedInformationDirectory, in: .userDomainMask,
                                                        appropriateFor: nil, create: true) else { return nil }
        let ext = UTType(typeName)?.preferredFilenameExtension ?? "bin"
        let base = fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled"
        return folder.appendingPathComponent("\(base) (\(UUID().uuidString.prefix(8))).\(ext)")
    }

    override func read(from data: Data, ofType typeName: String) throws {
        let name = readName(ofType: typeName)
        do {
            try read(data, name: name)
        } catch {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileReadCorruptFileError, userInfo: [
                NSLocalizedDescriptionKey: "Voffice can’t open “\(name)”.",
                NSLocalizedRecoverySuggestionErrorKey: FileProblem.from(error).message,
            ])
        }
        originalBytes = data
        if let format { opensAsCopy = format.opensAsCopy(name: name) }
    }

    /// A file that opens as a copy (an old binary format, a file whose content is not what its name says) becomes a new
    /// untitled document in a modern format, so no save, autosave included, writes over the original. The document
    /// controller calls this after it opens the file.
    func becomeCopyIfNeeded() {
        guard opensAsCopy, let url = fileURL else { return }
        let name = url.lastPathComponent
        let text: String
        switch format?.id ?? "" {
        case "doc", "xls", "ppt":
            text = "“\(name)” is in an old format. Voffice opened it as a copy and saves it as a new file."
        case "epub":
            text = "Voffice opened “\(name)” as a copy, so the book itself stays as it is."
        default:
            text = "Voffice opened “\(name)” as a copy, so the original file stays as it is."
        }
        notice = Notice(text: text, button: "Save As…", action: #selector(NSDocument.save(_:)))
        fileURL = nil
        fileModificationDate = nil
        fileType = Self.copyType
        originalBytes = nil
        displayName = url.deletingPathExtension().lastPathComponent
        updateChangeCount(.changeDone)
    }

    /// The type a copy saves as.
    class var copyType: String {
        switch family {
        case .document: return VofficeTypes.docx.identifier
        case .sheet: return VofficeTypes.xlsx.identifier
        case .slides: return VofficeTypes.pptx.identifier
        case .pdf: return UTType.pdf.identifier
        }
    }

    /// Reads the model from the file's bytes. Subclasses override.
    func read(_ data: Data, name: String) throws {}

    /// The model as bytes of `typeName`. Subclasses override.
    func write(ofType typeName: String) throws -> Data { Data() }

    /// The content of the window (subclasses give their editor or viewer).
    func makeContentController() -> NSViewController { NSViewController() }

    /// The left sidebar, or nil for a kind without one.
    func makeSidebarController() -> NSViewController? { nil }

    /// The text of the folio bar (guide section 6.3).
    func folioText() -> String { kindLabel }

    /// The kind in words, for the window subtitle and the Document tab ("Word document (DOCX)").
    var kindLabel: String {
        let id = format?.id ?? ""
        let names: [String: String] = [
            "docx": "Word document", "doc": "Word 97–2004 document", "odt": "OpenDocument text", "fodt": "OpenDocument text",
            "rtf": "Rich text", "txt": "Plain text", "md": "Markdown", "html": "Web page", "epub": "EPUB book",
            "xlsx": "Excel workbook", "xls": "Excel 97–2004 workbook", "ods": "OpenDocument spreadsheet",
            "fods": "OpenDocument spreadsheet", "csv": "CSV text", "tsv": "Tab-separated text",
            "pptx": "PowerPoint presentation", "ppt": "PowerPoint 97–2004 presentation",
            "odp": "OpenDocument presentation", "fodp": "OpenDocument presentation", "pdf": "PDF document",
        ]
        let fallback: String
        switch Self.family {
        case .document: fallback = "Document"
        case .sheet: fallback = "Spreadsheet"
        case .slides: fallback = "Presentation"
        case .pdf: fallback = "PDF document"
        }
        guard !id.isEmpty else { return fallback }
        return "\(names[id] ?? fallback) (\(id.uppercased()))"
    }

    override func makeWindowControllers() {
        addWindowController(DocumentWindowController(document: self))
    }

    /// Shows the file in Finder (File > Show in Finder, Shift+Cmd+R).
    @objc func showInFinder(_ sender: Any?) {
        guard let url = fileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(showInFinder(_:)) { return fileURL != nil }
        return super.validateUserInterfaceItem(item)
    }

    /// Writable types: an old binary format is never written back; the save panel offers the modern ones.
    override func writableTypes(for saveOperation: NSDocument.SaveOperationType) -> [String] {
        super.writableTypes(for: saveOperation).filter { t in
            !["com.microsoft.word.doc", "com.microsoft.excel.xls", "com.microsoft.powerpoint.ppt"].contains(t)
        }
    }
}
