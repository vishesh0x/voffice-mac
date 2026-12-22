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

    // MARK: Sheets (tabs)

    /// Every sheet as it is now, with its name: what `restore(_:)` puts back (for Undo).
    public func snapshot() -> [SheetEngine] {
        sheets().enumerated().map { i, s in
            s.setName(name: sheetNames[i])
            return s
        }
    }

    /// Puts back sheets from `snapshot()` (or any list), in order, with their own names.
    public func restore(_ list: [SheetEngine]) {
        let all = list.isEmpty ? [SheetEngine()] : list
        var names: [String] = []
        for (i, s) in all.enumerated() {
            let n = s.name()
            names.append(n.isEmpty || names.contains(n) ? duplicateSheetName(base: "Sheet\(i + 1)", existing: names) : n)
        }
        book.reset(names: names)
        for (i, s) in all.enumerated() {
            s.setName(name: names[i])
            book.putSheet(index: UInt32(i), sheet: s)
        }
        sheetNames = names
    }

    /// The first free name "Sheet2", "Sheet3"... for a new sheet.
    public func newSheetName() -> String {
        var n = sheetCount + 1
        while sheetNames.contains(where: { $0.caseInsensitiveCompare("Sheet\(n)") == .orderedSame }) { n += 1 }
        return "Sheet\(n)"
    }

    /// Adds an empty sheet after sheet `after` and gives its index.
    @discardableResult
    public func addSheet(after: Int) -> Int {
        var list = snapshot()
        let s = SheetEngine()
        s.setName(name: newSheetName())
        let at = min(max(after + 1, 0), list.count)
        list.insert(s, at: at)
        restore(list)
        return at
    }

    /// Copies sheet `index` (cells, formats and everything else) to a new sheet after it, and gives the new index.
    @discardableResult
    public func duplicateSheet(_ index: Int) -> Int {
        var list = snapshot()
        guard list.indices.contains(index) else { return index }
        let copy = book.sheet(index: UInt32(index))
        copy.setName(name: duplicateSheetName(base: sheetNames[index], existing: sheetNames))
        list.insert(copy, at: index + 1)
        restore(list)
        return index + 1
    }

    /// Deletes sheet `index`; the last sheet cannot be deleted. Formulas that refer to it show #REF!.
    public func deleteSheet(_ index: Int) -> Bool {
        var list = snapshot()
        guard list.count > 1, list.indices.contains(index) else { return false }
        list.remove(at: index)
        restore(list)
        return true
    }

    /// Moves sheet `index` to `to`.
    public func moveSheet(_ index: Int, to: Int) {
        var list = snapshot()
        guard list.indices.contains(index), list.indices.contains(to), index != to else { return }
        let s = list.remove(at: index)
        list.insert(s, at: to)
        restore(list)
    }

    /// True when `name` can be the name of sheet `index` (the core's rules: not empty, no : \ / ? * [ ], at most 31
    /// characters, not the name of another sheet).
    public func canRename(_ index: Int, to name: String) -> Bool {
        sheetNameOk(name: name, otherNames: sheetNames.enumerated().filter { $0.offset != index }.map(\.element))
    }

    /// Renames sheet `index`. Formulas on every sheet that refer to the old name, and the workbook names, follow.
    @discardableResult
    public func renameSheet(_ index: Int, to name: String) -> Bool {
        guard sheetNames.indices.contains(index), canRename(index, to: name) else { return false }
        let old = sheetNames[index]
        guard old != name else { return true }
        var names = sheetNames
        names[index] = name
        book.rename(names: names)
        sheetNames = names
        for i in 0..<sheetCount {
            let entries = book.sheet(index: UInt32(i)).entries().filter { $0.raw.hasPrefix("=") }
            guard !entries.isEmpty else { continue }
            let moved = formulasRenameSheet(formulas: entries.map(\.raw), old: old, new: name)
            let changed = zip(entries, moved).filter { $0.0.raw != $0.1 }
                .map { CellEntry(row: $0.0.row, col: $0.0.col, raw: $0.1) }
            if !changed.isEmpty { book.setCells(index: UInt32(i), cells: changed) }
        }
        let defined = book.sheet(index: 0).names()
        if !defined.isEmpty {
            let formulas = formulasRenameSheet(formulas: defined.map(\.formula), old: old, new: name)
            book.setNames(names: defined.map(\.name), formulas: formulas)
        }
        return true
    }

    /// The tab colour of sheet `index` as ARGB, 0 for none.
    public func tabColor(_ index: Int) -> Int32 {
        book.sheet(index: UInt32(index)).tabColor()
    }

    /// Sets the tab colour of sheet `index` (ARGB; 0 for none).
    public func setTabColor(_ index: Int, _ color: Int32) {
        let s = book.sheet(index: UInt32(index))
        s.setTabColor(color: color)
        book.putSheet(index: UInt32(index), sheet: s)
    }

    // MARK: Selection statistics

    /// Count, sum and average of a range of cells (the folio bar, guide 10.2). Counts cells that are not empty; sum and
    /// average are of the numbers. Stops after `limit` cells.
    public func stats(sheet: Int, rows: ClosedRange<Int>, cols: ClosedRange<Int>, limit: Int = 200_000)
        -> (count: Int, numbers: Int, sum: Double) {
        var count = 0, numbers = 0, sum = 0.0, seen = 0
        let used = book.sheet(index: UInt32(sheet))
        let lastRow = min(rows.upperBound, Int(used.rows()) - 1)
        let lastCol = min(cols.upperBound, Int(used.cols()) - 1)
        guard rows.lowerBound <= lastRow, cols.lowerBound <= lastCol else { return (0, 0, 0) }
        outer: for r in rows.lowerBound...lastRow {
            for c in cols.lowerBound...lastCol {
                seen += 1
                if seen > limit { break outer }
                if raw(sheet: sheet, row: r, col: c).isEmpty { continue }
                count += 1
                if case let .number(value) = book.value(index: UInt32(sheet), row: UInt32(r), col: UInt32(c)) {
                    numbers += 1
                    sum += value
                }
            }
        }
        return (count, numbers, sum)
    }

    /// Sets what is typed in a cell; an empty text clears it.
    public func set(sheet: Int, row: Int, col: Int, raw: String) {
        book.setCells(index: UInt32(sheet), cells: [CellEntry(row: UInt32(row), col: UInt32(col), raw: raw)])
    }
}
