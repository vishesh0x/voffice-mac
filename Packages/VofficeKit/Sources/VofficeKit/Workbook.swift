import Foundation

/// A spreadsheet file: its sheets live in one core `BookEngine`, which keeps the cells, formats and everything else
/// and calculates the formulas (references to other sheets included). Reading and writing are the core's codecs.
public final class Workbook {
    public let book: BookEngine
    public private(set) var sheetNames: [String]
    public var format: FileFormat

    init(sheets: [SheetEngine], format: FileFormat) {
        book = BookEngine(standalone: false)
        let list = sheets.isEmpty ? [SheetEngine()] : sheets
        sheetNames = list.enumerated().map { i, s in
            let n = s.name()
            return n.isEmpty ? "Sheet\(i + 1)" : n
        }
        self.format = format
        book.reset(names: sheetNames)
        for (i, s) in list.enumerated() {
            book.putSheet(index: UInt32(i), sheet: s)
        }
        // Workbook names (named ranges, constants) are kept on the first sheet by the readers.
        let names = list.first?.names() ?? []
        if !names.isEmpty {
            book.setNames(names: names.map(\.name), formulas: names.map(\.formula))
        }
    }

    /// A new workbook with one empty sheet, or a core template ("budget", "invoice", "tasks", "grades", "expenses").
    public static func new(template: String = "blank") -> Workbook {
        let t = templateSheet(id: template)
        let sheet = SheetEngine()
        sheet.setName(name: t.name.isEmpty ? "Sheet1" : t.name)
        if !t.cells.isEmpty {
            sheet.load(cells: t.cells.map { CellEntry(row: UInt32(max(0, $0.row)), col: UInt32(max(0, $0.col)), raw: $0.value) })
        }
        for f in t.fmts {
            var fmt = sheet.formatAt(row: UInt32(max(0, f.row)), col: UInt32(max(0, f.col)))
            fmt.bold = f.bold
            fmt.fill = f.fill
            fmt.num = f.num
            sheet.setFormat(row: UInt32(max(0, f.row)), col: UInt32(max(0, f.col)), format: fmt)
        }
        return Workbook(sheets: [sheet], format: FileFormat("xlsx"))
    }

    /// Reads a workbook from its bytes; `name` is a hint for the format.
    public static func read(_ data: Data, name: String) throws -> Workbook {
        try checkSize(data)
        let format = FileFormat.detect(name: name, data: data)
        if format.id == "unsupported" || format.family != .sheet { throw FileProblem.unsupported }
        do {
            switch readSheetKind(format: format.id) {
            case 0: return Workbook(sheets: [readCsv(text: decodeText(bytes: data))], format: format)
            case 1:
                let zipped = format.isFlatOdf(data) ? try flatOdfZip(bytes: data) : data
                return Workbook(sheets: try readOds(data: zipped), format: format)
            case 2: return Workbook(sheets: try readLegacyXls(data: data), format: format)
            default: return Workbook(sheets: try readXlsx(data: data), format: format)
            }
        } catch {
            throw FileProblem.from(error)
        }
    }

    public var sheetCount: Int { Int(book.sheetCount()) }

    /// A copy of every sheet as it is now, for the writers.
    public func sheets() -> [SheetEngine] {
        (0..<sheetCount).map { book.sheet(index: UInt32($0)) }
    }

    /// The bytes of the workbook in the format that `name`'s extension asks for (`write_sheet_kind` in the core).
    /// A CSV file holds the first sheet only.
    public func write(name: String) throws -> Data {
        let list = sheets()
        do {
            switch writeSheetKind(name: name) {
            case 0: return Data((list.first?.toCsv() ?? "").utf8)
            case 1: return try writeOds(sheets: list)
            default: return try writeXlsx(sheets: list)
            }
        } catch {
            throw FileProblem.from(error)
        }
    }

    /// The text a cell shows (its number format applied, formulas calculated).
    public func shown(sheet: Int, row: Int, col: Int) -> String {
        book.shown(index: UInt32(sheet), row: UInt32(row), col: UInt32(col))
    }

    /// What was typed in a cell (a formula starts with "=").
    public func raw(sheet: Int, row: Int, col: Int) -> String {
        book.raw(index: UInt32(sheet), row: UInt32(row), col: UInt32(col))
    }

    /// Sets what is typed in a cell; an empty text clears it.
    public func set(sheet: Int, row: Int, col: Int, raw: String) {
        book.setCells(index: UInt32(sheet), cells: [CellEntry(row: UInt32(row), col: UInt32(col), raw: raw)])
    }
}
