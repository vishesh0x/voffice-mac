import Foundation
import UniformTypeIdentifiers

/// The four kinds of file that Voffice opens, each with its own window, editor and colour.
public enum DocumentFamily: String, CaseIterable, Sendable {
    case document, sheet, slides, pdf
}

/// A file format as the core names it ("docx", "xlsx", "pptx", "pdf", "md", ...). The core decides it from the bytes,
/// with the file name only as a hint, so a .doc that is really RTF opens as RTF.
public struct FileFormat: Hashable, Sendable {
    public let id: String

    public init(_ id: String) { self.id = id }

    /// The real format of `data`; `name` is only a hint (`detect_format_bytes` in the core).
    public static func detect(name: String, data: Data) -> FileFormat {
        FileFormat(detectFormatBytes(name: name, data: data))
    }

    public var family: DocumentFamily? {
        switch id {
        case "docx", "odt", "rtf", "doc", "md", "txt", "html", "epub": return .document
        case "xlsx", "ods", "csv", "xls": return .sheet
        case "pptx", "odp", "ppt": return .slides
        case "pdf": return .pdf
        default: return nil
        }
    }

    /// Old binary formats open as a copy: saving writes a modern file (`format_opens_as_copy` in the core).
    public func opensAsCopy(name: String) -> Bool {
        formatOpensAsCopy(name: name, format: id)
    }
}

/// The uniform types of every format, for the document types of the app and the open and save panels.
public enum VofficeTypes {
    /// The system's type when macOS declares it (docx, xlsx, pptx, doc, xls, ppt, ...), else the app's own imported
    /// declaration (Info.plist UTImportedTypeDeclarations). This also works in the test bundle, which has no Info.plist.
    static func declared(_ identifier: String, _ parent: UTType) -> UTType {
        UTType(identifier) ?? UTType(importedAs: identifier, conformingTo: parent)
    }

    public static let docx = declared("org.openxmlformats.wordprocessingml.document", .data)
    public static let doc = declared("com.microsoft.word.doc", .data)
    public static let odt = declared("org.oasis-open.opendocument.text", .data)
    public static let markdown = declared("net.daringfireball.markdown", .plainText)
    public static let epub = declared("org.idpf.epub-container", .data)
    public static let xlsx = declared("org.openxmlformats.spreadsheetml.sheet", .data)
    public static let xls = declared("com.microsoft.excel.xls", .data)
    public static let ods = declared("org.oasis-open.opendocument.spreadsheet", .data)
    public static let pptx = declared("org.openxmlformats.presentationml.presentation", .data)
    public static let ppt = declared("com.microsoft.powerpoint.ppt", .data)
    public static let odp = declared("org.oasis-open.opendocument.presentation", .data)

    public static let documentReadable: [UTType] = [docx, odt, .rtf, doc, markdown, .plainText, .html, epub]
    public static let documentWritable: [UTType] = [docx, odt, .rtf, markdown, .plainText, .html]
    public static let sheetReadable: [UTType] = [xlsx, ods, .commaSeparatedText, xls]
    public static let sheetWritable: [UTType] = [xlsx, ods, .commaSeparatedText]
    public static let slidesReadable: [UTType] = [pptx, odp, ppt]
    public static let slidesWritable: [UTType] = [pptx, odp]

    /// A file name with the usual extension of `type`, for the core's name hints ("file.docx").
    public static func hintName(_ type: UTType, filename: String?) -> String {
        if let filename, !filename.isEmpty { return filename }
        return "file." + (type.preferredFilenameExtension ?? "bin")
    }
}

/// An error a person can read, for a file that cannot open or save.
public struct FileProblem: LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }

    /// The core's error with its own readable message.
    public static func from(_ error: Error) -> FileProblem {
        if let problem = error as? FileProblem { return problem }
        if let core = error as? CoreError {
            switch core {
            case .Invalid(let m), .PasswordRequired(let m), .WrongPassword(let m), .Corrupt(let m), .Unsupported(let m),
                 .TooLarge(let m), .WrongFormat(let m):
                return FileProblem(m)
            }
        }
        return FileProblem(error.localizedDescription)
    }

    static let unsupported = FileProblem("Voffice can’t open this type of file.")
    static let tooLarge = FileProblem("This file is too large to open.")
}

/// Whole-file reads are capped, as on Android, so a very large file gives a message instead of filling the memory.
let maxFileBytes = 200_000_000

func checkSize(_ data: Data) throws {
    if data.count > maxFileBytes { throw FileProblem.tooLarge }
}
