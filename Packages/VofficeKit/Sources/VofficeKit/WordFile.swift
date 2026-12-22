import Foundation

/// A word-processing document as the core's `DocData` record, with what is needed to save it the same way.
/// Every reader and writer is in the core; this only picks them by format, as Formats.kt does on Android.
public struct WordFile {
    public var doc: DocData
    /// The format the file was read as ("docx", "md", ...).
    public var format: FileFormat
    /// For .txt and .md: the encoding, byte-order mark and line ends of the opened file (0 for a new file).
    public var textForm: Int32

    public init(doc: DocData, format: FileFormat, textForm: Int32 = 0) {
        self.doc = doc
        self.format = format
        self.textForm = textForm
    }

    /// A new document: the core's blank template (default looks, one empty paragraph), or another template id
    /// ("letter", "resume", "meeting", "report", "proposal").
    public static func new(template: String = "blank") -> WordFile {
        WordFile(doc: templateDoc(id: template), format: FileFormat("docx"))
    }

    /// Reads a document from its bytes; `name` is a hint for the format.
    public static func read(_ data: Data, name: String) throws -> WordFile {
        try checkSize(data)
        let format = FileFormat.detect(name: name, data: data)
        if format.id == "unsupported" || format.family != .document { throw FileProblem.unsupported }
        do {
            switch readDocKind(format: format.id) {
            case 0: return WordFile(doc: try readDocx(data: data, rejectChanges: false, keepChanges: false), format: format)
            case 1:
                let zipped = format.isFlatOdf(data) ? try flatOdfZip(bytes: data) : data
                return WordFile(doc: try readOdt(data: zipped, rejectChanges: false), format: format)
            case 2: return WordFile(doc: try readRtf(data: data), format: format)
            case 3: return WordFile(doc: try readLegacyDoc(data: data), format: format)
            case 4: return WordFile(doc: docFromHtml(htmlText: decodeHtml(bytes: data)), format: format)
            case 5: return WordFile(doc: textFileToDoc(bytes: data, markdown: true), format: format, textForm: VofficeCore.textForm(bytes: data))
            case 7: return WordFile(doc: try docFromEpub(bytes: data), format: format)
            default: return WordFile(doc: textFileToDoc(bytes: data, markdown: false), format: format, textForm: VofficeCore.textForm(bytes: data))
            }
        } catch {
            throw FileProblem.from(error)
        }
    }

    /// The bytes of the document in the format that `name`'s extension asks for (`write_doc_plan` in the core).
    public func write(name: String) throws -> Data {
        let plan = writeDocPlan(name: name)
        let sameText = format.id == "md" || format.id == "txt"
        let form = sameText ? textForm : 0
        switch plan.action {
        case 0: return docToTextFile(doc: doc, markdown: true, form: form)
        case 1: return docToTextFile(doc: doc, markdown: false, form: form)
        case 2: return writeOdt(doc: doc)
        case 3: return writeRtf(doc: doc)
        case 4: return Data(htmlWrite(doc: doc, title: plan.title).utf8)
        case 5:
            let stamp = ISO8601DateFormatter().string(from: Date())
            do {
                return try docToEpub(doc: doc, title: plan.epubTitle, language: "en", id: UUID().uuidString, modifiedUtc: stamp)
            } catch {
                throw FileProblem.from(error)
            }
        default: return writeDocx(doc: doc)
        }
    }

    /// All the text of the document, paragraph by paragraph (for word counts and search).
    public var plainText: String {
        doc.paras.map { runsPlain(runs: $0.runs) }.joined(separator: "\n")
    }
}

extension FileFormat {
    /// True when the bytes are a flat OpenDocument file (one XML file) and not a zip package.
    func isFlatOdf(_ data: Data) -> Bool {
        !(data.count >= 4 && data[data.startIndex] == 0x50 && data[data.startIndex + 1] == 0x4B)
            && flatOdfKind(bytes: data) != nil
    }
}
