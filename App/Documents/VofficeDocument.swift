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

    // Saving rewrites the file with the core's writers, which can drop parts they do not know. Until the save-loss
    // sheet of guide section 8.6 is in place, a document is saved when the person saves it, not on its own.
    override class var autosavesInPlace: Bool { false }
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

    override func data(ofType typeName: String) throws -> Data {
        let saved = try write(ofType: typeName)
        let out = checked(saved, ofType: typeName)
        originalBytes = out
        return out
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
        let ext = (format?.id ?? "").uppercased()
        let kind: String
        switch Self.family {
        case .document: kind = "Document"
        case .sheet: kind = "Spreadsheet"
        case .slides: kind = "Presentation"
        case .pdf: kind = "PDF"
        }
        return ext.isEmpty ? kind : "\(kind) (\(ext))"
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
