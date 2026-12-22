import AppKit
import VofficeKit

/// A spreadsheet window's content: the formula bar and the grid. The sheet tabs and the selection statistics are in
/// the folio bar (guide section 10.2).
final class SheetViewController: NSViewController, FolioContributor, Zoomable {
    let document: SheetDocument
    let grid: SheetGridView
    let scroll = NSScrollView()
    let nameBox = NSTextField(string: "A1")
    let formula = NSTextField(string: "")
    let tabs = NSStackView()

    init(document: SheetDocument) {
        self.document = document
        grid = SheetGridView(workbook: document.workbook)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        let root = NSView()
        let bar = NSView()
        // The name box: type B12 or A1:C9 and press Return to go there (review 2, L4; guide 10.2). Both fields use the
        // default rounded look, so they sit well under the macOS 26 toolbar.
        nameBox.font = BrandFont.font(BrandFont.paperMono, size: 13, weight: 500)
        nameBox.textColor = Palette.ink
        nameBox.bezelStyle = .roundedBezel
        nameBox.alignment = .center
        nameBox.target = self
        nameBox.action = #selector(goToReference(_:))
        nameBox.setAccessibilityLabel("Cell reference")
        formula.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        formula.isEditable = true
        formula.isSelectable = true
        formula.target = self
        formula.action = #selector(commitFormulaBar(_:))
        formula.bezelStyle = .roundedBezel
        formula.setAccessibilityLabel("Formula")
        let fx = NSTextField(labelWithString: "fx")
        fx.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        fx.textColor = .secondaryLabelColor
        for v in [nameBox, fx, formula] {
            v.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(v)
        }
        scroll.documentView = grid
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .white
        scroll.allowsMagnification = true
        scroll.minMagnification = 0.5
        scroll.maxMagnification = 3
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(grid, selector: #selector(SheetGridView.scrolled), name: NSView.boundsDidChangeNotification,
                                               object: scroll.contentView)
        tabs.orientation = .horizontal
        tabs.setAccessibilityElement(true)
        tabs.setAccessibilityRole(.radioGroup)
        tabs.setAccessibilityLabel("Sheets")
        tabs.spacing = 14
        tabs.alignment = .centerY
        let rule1 = hairline()
        for v in [bar, rule1, scroll] { v.translatesAutoresizingMaskIntoConstraints = false }
        for v in [bar, rule1, scroll] { root.addSubview(v) }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor),
            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: 28),
            nameBox.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 12),
            nameBox.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            nameBox.widthAnchor.constraint(equalToConstant: 96),
            fx.leadingAnchor.constraint(equalTo: nameBox.trailingAnchor, constant: 8),
            fx.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            formula.leadingAnchor.constraint(equalTo: fx.trailingAnchor, constant: 8),
            formula.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -12),
            formula.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            rule1.topAnchor.constraint(equalTo: bar.bottomAnchor),
            rule1.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            rule1.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            rule1.heightAnchor.constraint(equalToConstant: 1),
            scroll.topAnchor.constraint(equalTo: rule1.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        view = root
        grid.onSelect = { [weak self] in self?.selectionChanged() }
        grid.undo = { [weak self] in self?.document.undoManager }
        grid.onChange = { [weak self] in
            guard let self else { return }
            self.selectionChanged()
            NotificationCenter.default.post(name: .vofficeDocumentChanged, object: self.document)
        }
        rebuildTabs()
        selectionChanged()
    }

    private func hairline() -> NSBox {
        let b = NSBox()
        b.boxType = .custom
        b.borderWidth = 0
        b.fillColor = Palette.rule
        return b
    }

    // MARK: Zoom (View menu and toolbar)

    var zoomPercent: Int { Int((scroll.magnification * 100).rounded()) }

    private func setZoom(_ value: CGFloat) {
        scroll.magnification = value
        NotificationCenter.default.post(name: .vofficeFolioChanged, object: document)
    }

    @objc func zoomIn(_ sender: Any?) { setZoom(min(scroll.magnification * 1.25, 3)) }
    @objc func zoomOut(_ sender: Any?) { setZoom(max(scroll.magnification / 1.25, 0.5)) }
    @objc func zoomActual(_ sender: Any?) { setZoom(1) }

    // MARK: Sort (toolbar)

    @objc func sortAscending(_ sender: Any?) { sort(ascending: true) }
    @objc func sortDescending(_ sender: Any?) { sort(ascending: false) }

    /// Sorts the sheet's rows by the selected column (the core's sort keeps formulas and formats with their rows).
    /// A first row of text over numbers stays on top as a header. One Undo step.
    func sort(ascending: Bool) {
        let book = document.workbook
        let sheet = grid.sheet
        let col = grid.selected.1
        let first = book.raw(sheet: sheet, row: 0, col: col)
        let second = book.raw(sheet: sheet, row: 1, col: col)
        let header = !first.isEmpty && sheetParseNumber(s: first) == nil && sheetParseNumber(s: second) != nil
        let before = book.snapshot()
        book.book.sortBy(index: UInt32(sheet), col: UInt32(col), ascending: ascending, header: header)
        registerSheetsUndo(before: before, name: ascending ? "Sort A to Z" : "Sort Z to A", shown: sheet)
        grid.show(sheet: sheet)
        grid.select(0, col)
        NotificationCenter.default.post(name: .vofficeDocumentChanged, object: document)
    }

    /// Undo for a change to the sheets' content made with the core: puts back every sheet as it was.
    private func registerSheetsUndo(before: [SheetEngine], name: String, shown: Int) {
        let book = document.workbook
        document.undoManager?.registerUndo(withTarget: self) { vc in
            let after = book.snapshot()
            book.restore(before)
            vc.showSheet(shown)
            vc.registerSheetsUndo(before: after, name: name, shown: shown)
            NotificationCenter.default.post(name: .vofficeDocumentChanged, object: vc.document)
        }
        document.undoManager?.setActionName(name)
    }

    /// Return in the name box: selects the cell or range typed (A1, $B$2, A1:C9).
    @objc func goToReference(_ sender: Any?) {
        let r = sheetParseRangeRef(s: nameBox.stringValue)
        guard r.count == 4 else {
            NSSound.beep()
            selectionChanged()
            return
        }
        grid.selectRange(top: Int(r[0]), left: Int(r[1]), bottom: Int(r[2]), right: Int(r[3]))
        view.window?.makeFirstResponder(grid)
    }

    /// Return in the formula bar: the typed text goes into the selected cell.
    @objc func commitFormulaBar(_ sender: Any?) {
        let (r, c) = grid.selected
        grid.setCell(r, c, formula.stringValue)
        view.window?.makeFirstResponder(grid)
    }

    func selectionChanged() {
        let (r, c) = grid.selected
        let area = grid.range
        if area.rows.count > 1 || area.cols.count > 1 {
            let a = cellRefName(r: Int32(area.rows.lowerBound), c: Int32(area.cols.lowerBound))
            let b = cellRefName(r: Int32(area.rows.upperBound), c: Int32(area.cols.upperBound))
            nameBox.stringValue = "\(a):\(b)"
        } else {
            nameBox.stringValue = cellRefName(r: Int32(r), c: Int32(c))
        }
        formula.stringValue = document.workbook.raw(sheet: grid.sheet, row: r, col: c)
        NotificationCenter.default.post(name: .vofficeFolioChanged, object: document)
    }

    // MARK: Folio bar

    var folioAccessory: NSView? { tabs }

    /// Selection statistics for a range: "Sum 1,234.5 · Average 411.5 · Count 3" (count only, when no number).
    var folioTrailing: String {
        let area = grid.range
        guard area.rows.count > 1 || area.cols.count > 1 else { return "" }
        let s = document.workbook.stats(sheet: grid.sheet, rows: area.rows, cols: area.cols)
        guard s.count > 0 else { return "" }
        guard s.numbers > 0 else { return "Count \(s.count)" }
        return "Sum \(Self.number(s.sum))  ·  Average \(Self.number(s.sum / Double(s.numbers)))  ·  Count \(s.count)"
    }

    private static let numberFormat: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 6
        f.usesGroupingSeparator = true
        return f
    }()

    static func number(_ n: Double) -> String {
        numberFormat.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    /// The sheet tabs: plain text, the active one in ink with a 2 pt line under it, then a + button (guide 10.2).
    func rebuildTabs() {
        tabs.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let book = document.workbook
        for (i, name) in book.sheetNames.enumerated() {
            let tab = SheetTab(title: name, active: i == grid.sheet, color: book.tabColor(i)) { [weak self] in
                self?.showSheet(i)
            }
            tab.onRename = { [weak self] in self?.renameSheet(i) }
            tab.menu = tabMenu(for: i)
            tabs.addArrangedSubview(tab)
        }
        let add = NSButton(image: NSImage(systemSymbolName: "plus", accessibilityDescription: "Add Sheet")!,
                           target: self, action: #selector(addSheet(_:)))
        add.isBordered = false
        add.toolTip = "Add Sheet"
        tabs.addArrangedSubview(add)
    }

    func showSheet(_ index: Int) {
        grid.show(sheet: index)
        rebuildTabs()
        selectionChanged()
    }

    private func tabMenu(for index: Int) -> NSMenu {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, enabled: Bool = true) {
            let item = NSMenuItem(title: title, action: enabled ? action : nil, keyEquivalent: "")
            item.target = self
            item.tag = index
            menu.addItem(item)
        }
        let count = document.workbook.sheetCount
        add("Rename…", #selector(renameSheetItem(_:)))
        add("Duplicate", #selector(duplicateSheetItem(_:)))
        add("Delete", #selector(deleteSheetItem(_:)), enabled: count > 1)
        menu.addItem(.separator())
        add("Move Left", #selector(moveSheetLeft(_:)), enabled: index > 0)
        add("Move Right", #selector(moveSheetRight(_:)), enabled: index < count - 1)
        menu.addItem(.separator())
        let colors = NSMenu()
        let choices: [(String, Int32)] = [("None", 0), ("Red", Int32(bitPattern: 0xFFC0392B)), ("Orange", Int32(bitPattern: 0xFFD9822B)),
                                          ("Yellow", Int32(bitPattern: 0xFFD4AC0D)), ("Green", Int32(bitPattern: 0xFF2B7148)),
                                          ("Blue", Int32(bitPattern: 0xFF2B5BA6)), ("Purple", Int32(bitPattern: 0xFF6E4C9A)),
                                          ("Grey", Int32(bitPattern: 0xFF7A766E))]
        let current = document.workbook.tabColor(index)
        for (name, value) in choices {
            let item = NSMenuItem(title: name, action: #selector(setTabColorItem(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            item.representedObject = NSNumber(value: value)
            item.state = value == current ? .on : .off
            if value != 0 {
                item.image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { r in
                    Argb.color(value).setFill()
                    NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: 2, yRadius: 2).fill()
                    return true
                }
            }
            colors.addItem(item)
        }
        let colorItem = NSMenuItem(title: "Tab Colour", action: nil, keyEquivalent: "")
        colorItem.submenu = colors
        menu.addItem(colorItem)
        return menu
    }

    /// Changes the sheets as one undoable step: Undo puts back every sheet as it was, and the sheet that was shown.
    private func changeSheets(_ name: String, show: (() -> Int)) {
        let book = document.workbook
        let before = book.snapshot()
        let shownBefore = grid.sheet
        let shown = show()
        document.undoManager?.registerUndo(withTarget: self) { vc in
            let after = book.snapshot()
            let shownAfter = vc.grid.sheet
            book.restore(before)
            vc.showSheet(shownBefore)
            vc.registerRedo(name, after: after, shown: shownAfter)
            NotificationCenter.default.post(name: .vofficeDocumentChanged, object: vc.document)
        }
        document.undoManager?.setActionName(name)
        showSheet(shown)
        NotificationCenter.default.post(name: .vofficeDocumentChanged, object: document)
    }

    private func registerRedo(_ name: String, after: [SheetEngine], shown: Int) {
        document.undoManager?.registerUndo(withTarget: self) { vc in
            vc.changeSheets(name) {
                vc.document.workbook.restore(after)
                return shown
            }
        }
        document.undoManager?.setActionName(name)
    }

    @objc func addSheet(_ sender: Any?) {
        changeSheets("Add Sheet") { document.workbook.addSheet(after: grid.sheet) }
    }

    @objc func duplicateSheetItem(_ sender: NSMenuItem) {
        changeSheets("Duplicate Sheet") { document.workbook.duplicateSheet(sender.tag) }
    }

    @objc func deleteSheetItem(_ sender: NSMenuItem) {
        let index = sender.tag
        changeSheets("Delete Sheet") {
            _ = document.workbook.deleteSheet(index)
            return min(index, document.workbook.sheetCount - 1)
        }
    }

    @objc func moveSheetLeft(_ sender: NSMenuItem) {
        changeSheets("Move Sheet") {
            document.workbook.moveSheet(sender.tag, to: sender.tag - 1)
            return sender.tag - 1
        }
    }

    @objc func moveSheetRight(_ sender: NSMenuItem) {
        changeSheets("Move Sheet") {
            document.workbook.moveSheet(sender.tag, to: sender.tag + 1)
            return sender.tag + 1
        }
    }

    @objc func setTabColorItem(_ sender: NSMenuItem) {
        let value = (sender.representedObject as? NSNumber)?.int32Value ?? 0
        changeSheets("Tab Colour") {
            document.workbook.setTabColor(sender.tag, value)
            return grid.sheet
        }
    }

    @objc func renameSheetItem(_ sender: NSMenuItem) { renameSheet(sender.tag) }

    /// Asks for a new name in a sheet on the window; the core checks it.
    func renameSheet(_ index: Int) {
        guard let window = view.window else { return }
        let book = document.workbook
        let alert = NSAlert()
        alert.messageText = "Rename Sheet"
        alert.informativeText = "Formulas that refer to this sheet use the new name."
        let field = NSTextField(string: book.sheetNames[index])
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let name = field.stringValue.trimmingCharacters(in: .whitespaces)
            guard book.canRename(index, to: name) else {
                NSSound.beep()
                let problem = NSAlert()
                problem.messageText = "“\(name)” can’t be the name of a sheet"
                problem.informativeText = "A sheet name has 1 to 31 characters, none of : \\ / ? * [ ], and no other sheet has it."
                problem.beginSheetModal(for: window)
                return
            }
            self.changeSheets("Rename Sheet") {
                book.renameSheet(index, to: name)
                return self.grid.sheet
            }
        }
    }
}

/// One sheet tab: a text button; the active one has a 2 pt ink line under it, not only a colour. A tab colour shows
/// as a 3 pt line under the tab. Double-click renames.
final class SheetTab: NSButton {
    let active: Bool
    let tabColor: Int32
    let onPick: () -> Void
    var onRename: (() -> Void)?

    init(title: String, active: Bool, color: Int32, onPick: @escaping () -> Void) {
        self.active = active
        self.tabColor = color
        self.onPick = onPick
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        font = NSFont.systemFont(ofSize: 12, weight: active ? .medium : .regular)
        contentTintColor = active ? Palette.ink : Palette.inkSecondary
        target = self
        action = #selector(pick)
        // VoiceOver: the tabs are a group of radio buttons named Sheets; the active tab has the value 1 (review 1, R2-16).
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(title)
        setAccessibilityValue(active ? 1 : 0)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func pick() { onPick() }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onRename?()
        } else {
            super.mouseDown(with: event)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if tabColor != 0 {
            Argb.color(tabColor).setFill()
            NSRect(x: 0, y: bounds.maxY - 3, width: bounds.width, height: 3).fill()
        }
        if active {
            Palette.ink.setFill()
            NSRect(x: 0, y: bounds.maxY - (tabColor != 0 ? 5 : 2), width: bounds.width, height: 2).fill()
        }
    }

    override var isFlipped: Bool { true }
}

/// The grid of one sheet, drawn by hand: headers in Paper Mono on paper, 1 px rules, the cells as the core shows them
/// (number formats applied, formulas calculated), with each cell's own font, fill and alignment.
final class SheetGridView: NSView {
    let workbook: Workbook
    private(set) var sheet = 0
    /// The active cell (row, column): the formula bar shows it, typing edits it.
    private(set) var selected = (0, 0)
    /// The other corner of the selected range (the same as `selected` for one cell).
    private(set) var anchor = (0, 0)
    /// The selected range of rows and columns.
    var range: (rows: ClosedRange<Int>, cols: ClosedRange<Int>) {
        (min(anchor.0, selected.0)...max(anchor.0, selected.0), min(anchor.1, selected.1)...max(anchor.1, selected.1))
    }
    var onSelect: (() -> Void)?
    /// Called after a cell changed (the formula bar and the folio bar update).
    var onChange: (() -> Void)?
    /// The document's undo manager.
    var undo: (() -> UndoManager?)?
    private var editor: NSTextField?

    private var engine: SheetEngine
    private var widths: [UInt32: CGFloat] = [:]
    private var heights: [UInt32: CGFloat] = [:]
    private var hiddenRows = Set<UInt32>()
    private var hiddenCols = Set<UInt32>()
    private var rowCount = 200
    private var colCount = 52
    static let headerW: CGFloat = 44
    static let headerH: CGFloat = 22
    static let defaultW: CGFloat = 72
    static let defaultH: CGFloat = 20

    init(workbook: Workbook) {
        self.workbook = workbook
        engine = workbook.book.sheet(index: 0)
        super.init(frame: .zero)
        load()
        setAccessibilityElement(true)
        setAccessibilityRole(.table)
        setAccessibilityLabel("Sheet")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    func show(sheet index: Int) {
        sheet = max(0, min(index, workbook.sheetCount - 1))
        engine = workbook.book.sheet(index: UInt32(sheet))
        selected = (0, 0)
        anchor = (0, 0)
        load()
        onSelect?()
    }

    /// Reads the sizes, hidden rows and columns and the used area of the sheet.
    func load() {
        widths = Dictionary(engine.colWidths().map { ($0.col, CGFloat($0.width) * 7 + 5) }, uniquingKeysWith: { a, _ in a })
        heights = Dictionary(engine.rowHeights().map { ($0.row, CGFloat($0.height)) }, uniquingKeysWith: { a, _ in a })
        hiddenRows = Set(engine.hiddenRows())
        hiddenCols = Set(engine.hiddenCols())
        rowCount = max(Int(engine.rows()) + 100, 200)
        colCount = max(Int(engine.cols()) + 26, 52)
        // Where each column and row starts, so a position is a look-up and a hit test a binary search (review 1, R2-17).
        colStarts = [Self.headerW]
        for c in 0..<colCount { colStarts.append(colStarts[c] + colWidth(c)) }
        rowStarts = [Self.headerH]
        for r in 0..<rowCount { rowStarts.append(rowStarts[r] + rowHeight(r)) }
        setFrameSize(NSSize(width: colStarts[colCount], height: rowStarts[rowCount]))
        needsDisplay = true
    }

    func colWidth(_ c: Int) -> CGFloat {
        if hiddenCols.contains(UInt32(c)) { return 0 }
        return min(max(widths[UInt32(c)] ?? Self.defaultW, 16), 640)
    }

    func rowHeight(_ r: Int) -> CGFloat {
        if hiddenRows.contains(UInt32(r)) { return 0 }
        return min(max(heights[UInt32(r)] ?? Self.defaultH, 8), 420)
    }

    private var colStarts: [CGFloat] = [SheetGridView.headerW]
    private var rowStarts: [CGFloat] = [SheetGridView.headerH]

    func colX(_ c: Int) -> CGFloat { colStarts[max(0, min(c, colStarts.count - 1))] }

    func rowY(_ r: Int) -> CGFloat { rowStarts[max(0, min(r, rowStarts.count - 1))] }

    /// The index whose span holds `v` in a list of starts (the last start is the end), or -1.
    private static func index(of v: CGFloat, in starts: [CGFloat]) -> Int {
        guard starts.count > 1, v >= starts[0], v < starts[starts.count - 1] else { return -1 }
        var lo = 0, hi = starts.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if starts[mid] <= v { lo = mid } else { hi = mid }
        }
        return lo
    }

    @objc func scrolled() { needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        let visible = visibleRect
        NSColor.white.setFill()
        dirtyRect.fill()
        // The visible columns and rows.
        var cols: [(Int, CGFloat, CGFloat)] = []
        var x = Self.headerW
        for c in 0..<colCount {
            let w = colWidth(c)
            if x + w >= visible.minX && x <= visible.maxX && w > 0 { cols.append((c, x, w)) }
            x += w
            if x > visible.maxX { break }
        }
        var rows: [(Int, CGFloat, CGFloat)] = []
        var y = Self.headerH
        for r in 0..<rowCount {
            let h = rowHeight(r)
            if y + h >= visible.minY && y <= visible.maxY && h > 0 { rows.append((r, y, h)) }
            y += h
            if y > visible.maxY { break }
        }
        // Cells.
        for (r, ry, rh) in rows {
            for (c, cx, cw) in cols {
                drawCell(row: r, col: c, rect: NSRect(x: cx, y: ry, width: cw, height: rh))
            }
        }
        // Grid lines.
        Palette.rule.setFill()
        for (_, cx, cw) in cols { NSRect(x: cx + cw - 1, y: visible.minY, width: 1, height: visible.height).fill() }
        for (_, ry, rh) in rows { NSRect(x: visible.minX, y: ry + rh - 1, width: visible.width, height: 1).fill() }
        // The selection: the range filled with the accent at 12 %, the active cell left clear, and a 2 pt border in
        // the accent colour around the range (guide 10.2).
        let (sr, sc) = selected
        let area = range
        let box = NSRect(x: colX(area.cols.lowerBound), y: rowY(area.rows.lowerBound),
                         width: colX(area.cols.upperBound) + colWidth(area.cols.upperBound) - colX(area.cols.lowerBound),
                         height: rowY(area.rows.upperBound) + rowHeight(area.rows.upperBound) - rowY(area.rows.lowerBound))
        if area.rows.count > 1 || area.cols.count > 1 {
            NSColor.controlAccentColor.withAlphaComponent(0.12).setFill()
            let active = NSRect(x: colX(sc), y: rowY(sr), width: colWidth(sc), height: rowHeight(sr))
            let fill = NSBezierPath(rect: box)
            fill.append(NSBezierPath(rect: active).reversed)
            fill.fill()
        }
        NSColor.controlAccentColor.setStroke()
        let path = NSBezierPath(rect: box)
        path.lineWidth = 2
        path.stroke()
        drawHeaders(cols: cols, rows: rows, visible: visible)
    }

    private func drawCell(row: Int, col: Int, rect: NSRect) {
        let fmt = engine.formatAt(row: UInt32(row), col: UInt32(col))
        if fmt.fill != 0 {
            Argb.color(fmt.fill).setFill()
            rect.fill()
        }
        let text = workbook.shown(sheet: sheet, row: row, col: col)
        guard !text.isEmpty else { return }
        // The size is in half points (0: the workbook's default).
        let size = fmt.size > 0 ? CGFloat(fmt.size) / 2 : 11
        var font = NSFont.systemFont(ofSize: size)
        if fmt.bold { font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) }
        if fmt.italic { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = fmt.wrap ? .byWordWrapping : .byClipping
        let isNumber = sheetParseNumber(s: text) != nil
        // 0 automatic (numbers right, text left), 1 left, 2 centre, 3 right.
        switch fmt.align {
        case 1: style.alignment = .left
        case 2: style.alignment = .center
        case 3: style.alignment = .right
        default: style.alignment = isNumber ? .right : .left
        }
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .paragraphStyle: style,
                                                    .foregroundColor: fmt.color != 0 ? Argb.color(fmt.color) : NSColor.black]
        if fmt.underline { attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        let inner = rect.insetBy(dx: 3, dy: 1)
        let h = font.ascender - font.descender
        let y: CGFloat
        // 0 automatic (bottom, as in Excel), 1 top, 2 centre, 3 bottom.
        switch fmt.valign {
        case 1: y = inner.minY
        case 2: y = inner.midY - h / 2
        default: y = inner.maxY - h
        }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: rect).addClip()
        NSAttributedString(string: text, attributes: attrs)
            .draw(with: NSRect(x: inner.minX, y: fmt.wrap ? inner.minY : y, width: inner.width, height: fmt.wrap ? inner.height : h + 2),
                  options: [.usesLineFragmentOrigin])
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Column letters along the top and row numbers down the side, kept in view while the grid scrolls.
    private func drawHeaders(cols: [(Int, CGFloat, CGFloat)], rows: [(Int, CGFloat, CGFloat)], visible: NSRect) {
        let font = BrandFont.data
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Palette.inkSecondary]
        Palette.paper.setFill()
        NSRect(x: visible.minX, y: visible.minY, width: visible.width, height: Self.headerH).fill()
        NSRect(x: visible.minX, y: visible.minY, width: Self.headerW, height: visible.height).fill()
        for (c, cx, cw) in cols {
            let label = sheetColName(c: Int32(c)) as NSString
            let size = label.size(withAttributes: attrs)
            var a = attrs
            if range.cols.contains(c) { a[.foregroundColor] = Palette.ink }
            label.draw(at: NSPoint(x: cx + (cw - size.width) / 2, y: visible.minY + (Self.headerH - size.height) / 2), withAttributes: a)
            Palette.rule.setFill()
            NSRect(x: cx + cw - 1, y: visible.minY, width: 1, height: Self.headerH).fill()
        }
        for (r, ry, rh) in rows {
            let label = "\(r + 1)" as NSString
            let size = label.size(withAttributes: attrs)
            var a = attrs
            if range.rows.contains(r) { a[.foregroundColor] = Palette.ink }
            label.draw(at: NSPoint(x: visible.minX + Self.headerW - size.width - 6, y: ry + (rh - size.height) / 2), withAttributes: a)
            Palette.rule.setFill()
            NSRect(x: visible.minX, y: ry + rh - 1, width: Self.headerW, height: 1).fill()
        }
        Palette.rule.setFill()
        NSRect(x: visible.minX, y: visible.minY + Self.headerH - 1, width: visible.width, height: 1).fill()
        NSRect(x: visible.minX + Self.headerW - 1, y: visible.minY, width: 1, height: visible.height).fill()
        Palette.paper.setFill()
        NSRect(x: visible.minX, y: visible.minY, width: Self.headerW - 1, height: Self.headerH - 1).fill()
    }

    // MARK: Selection

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let p = convert(event.locationInWindow, from: nil)
        guard let cell = cellAt(p) else { return }
        select(cell.0, cell.1, extend: event.modifierFlags.contains(.shift))
    }

    // Dragging over the grid selects a range.
    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let cell = cellAt(p), cell != selected else { return }
        select(cell.0, cell.1, extend: true)
    }

    func cellAt(_ p: NSPoint) -> (Int, Int)? {
        let visible = visibleRect
        if p.x < visible.minX + Self.headerW || p.y < visible.minY + Self.headerH { return nil }
        let col = Self.index(of: p.x, in: colStarts)
        let row = Self.index(of: p.y, in: rowStarts)
        return row >= 0 && col >= 0 ? (row, col) : nil
    }

    /// Selects a range with its top left cell active (the name box).
    func selectRange(top: Int, left: Int, bottom: Int, right: Int) {
        select(bottom, right)
        anchor = selected
        select(top, left, extend: true)
    }

    /// Selects one cell, or with `extend` the range from the anchor to this cell (Shift).
    func select(_ row: Int, _ col: Int, extend: Bool = false) {
        selected = (max(0, min(row, rowCount - 1)), max(0, min(col, colCount - 1)))
        if !extend { anchor = selected }
        let rect = NSRect(x: colX(selected.1), y: rowY(selected.0), width: colWidth(selected.1), height: rowHeight(selected.0))
        scrollToVisible(rect.insetBy(dx: -Self.headerW, dy: -Self.headerH))
        needsDisplay = true
        onSelect?()
        let name = cellRefName(r: Int32(selected.0), c: Int32(selected.1))
        let spoken = "\(name), \(workbook.shown(sheet: sheet, row: selected.0, col: selected.1))"
        setAccessibilityValue(spoken)
        // VoiceOver reads the new cell when the selection moves (review 1, R1-5).
        NSAccessibility.post(element: self, notification: .valueChanged)
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: spoken, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    override func keyDown(with event: NSEvent) {
        let (r, c) = selected
        let shift = event.modifierFlags.contains(.shift)
        switch event.specialKey {
        case .upArrow: select(r - 1, c, extend: shift)
        case .downArrow: select(r + 1, c, extend: shift)
        case .carriageReturn, .enter: select(shift ? r - 1 : r + 1, c)
        case .leftArrow: select(r, c - 1, extend: shift)
        case .rightArrow: select(r, c + 1, extend: shift)
        case .tab: select(r, c + 1)
        case .backTab: select(r, c - 1)
        case .delete, .deleteForward: clearSelection()
        case .f2: beginEditing(with: nil)
        default:
            // Typing a character starts editing the cell with that character (as in Numbers and Excel).
            if let chars = event.characters, !chars.isEmpty, event.modifierFlags.intersection([.command, .control]).isEmpty,
               let scalar = chars.unicodeScalars.first, !CharacterSet.controlCharacters.contains(scalar) {
                beginEditing(with: chars)
            } else {
                super.keyDown(with: event)
            }
        }
    }

    override func mouseUp(with event: NSEvent) {
        if event.clickCount == 2 { beginEditing(with: nil) }
    }

    /// Edit > Delete: clears the selected cells.
    @objc func delete(_ sender: Any?) {
        clearSelection()
    }

    /// Edit > Select All: the used area of the sheet.
    override func selectAll(_ sender: Any?) {
        anchor = (0, 0)
        select(max(Int(engine.rows()) - 1, 0), max(Int(engine.cols()) - 1, 0), extend: true)
    }

    /// Clears every cell in the selected range, as one undoable step.
    func clearSelection() {
        let area = range
        let undo = undo?()
        undo?.beginUndoGrouping()
        for r in area.rows {
            for c in area.cols where !workbook.raw(sheet: sheet, row: r, col: c).isEmpty {
                setCell(r, c, "", notify: false)
            }
        }
        undo?.setActionName("Clear")
        undo?.endUndoGrouping()
        needsDisplay = true
        onChange?()
    }

    /// Edit the selected cell in place: with `initial` replacing its content, or with what is typed in it now.
    func beginEditing(with initial: String?) {
        endEditing(commit: false)
        let (r, c) = selected
        let rect = NSRect(x: colX(c), y: rowY(r), width: max(colWidth(c), 60), height: rowHeight(r)).insetBy(dx: -1, dy: -1)
        let field = CellEditor(frame: rect)
        field.stringValue = initial ?? workbook.raw(sheet: sheet, row: r, col: c)
        // The cell's own size and weight, so the text does not jump when editing starts (review 1, R3-7).
        let fmt = engine.formatAt(row: UInt32(r), col: UInt32(c))
        var font = NSFont.systemFont(ofSize: fmt.size > 0 ? CGFloat(fmt.size) / 2 : 11)
        if fmt.bold { font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) }
        if fmt.italic { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
        field.font = font
        field.isBordered = true
        field.focusRingType = .none
        field.onFinish = { [weak self] commit, move in
            guard let self else { return }
            self.endEditing(commit: commit)
            if let move { self.select(self.selected.0 + move.0, self.selected.1 + move.1) }
        }
        addSubview(field)
        editor = field
        window?.makeFirstResponder(field)
        if initial != nil, let text = field.currentEditor() {
            text.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
        }
    }

    func endEditing(commit: Bool) {
        guard let field = editor else { return }
        editor = nil
        let value = field.stringValue
        field.removeFromSuperview()
        window?.makeFirstResponder(self)
        if commit { setCell(selected.0, selected.1, value) }
    }

    /// Sets what is typed in a cell, as one undoable step.
    func setCell(_ r: Int, _ c: Int, _ raw: String, notify: Bool = true) {
        let old = workbook.raw(sheet: sheet, row: r, col: c)
        guard old != raw else { return }
        workbook.set(sheet: sheet, row: r, col: c, raw: raw)
        engine = workbook.book.sheet(index: UInt32(sheet))
        if let undo = undo?() {
            let sheetIndex = sheet
            undo.registerUndo(withTarget: self) { grid in
                if grid.sheet != sheetIndex { grid.show(sheet: sheetIndex) }
                grid.select(r, c)
                grid.setCell(r, c, old)
            }
            undo.setActionName("Typing")
        }
        if notify {
            needsDisplay = true
            onChange?()
        }
    }
}

/// The in-place cell editor: Return and Tab commit and move (Shift goes back), Esc cancels, Opt+Return is a new line.
final class CellEditor: NSTextField, NSTextFieldDelegate {
    /// (commit, the move after it as rows and columns, or nil to stay).
    var onFinish: ((Bool, (Int, Int)?) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        delegate = self
        cell?.isScrollable = true
        cell?.wraps = false
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        let shift = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): onFinish?(true, shift ? (-1, 0) : (1, 0)); return true
        case #selector(NSResponder.insertTab(_:)): onFinish?(true, (0, 1)); return true
        case #selector(NSResponder.insertBacktab(_:)): onFinish?(true, (0, -1)); return true
        case #selector(NSResponder.cancelOperation(_:)): onFinish?(false, nil); return true
        case #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            textView.insertText("\n", replacementRange: textView.selectedRange())
            return true
        default: return false
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        // Clicking elsewhere commits, as in Numbers.
        if superview != nil { onFinish?(true, nil) }
    }
}
