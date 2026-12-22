import AppKit
import VofficeKit

/// A spreadsheet window's content: the formula bar, the grid and the sheet tabs (guide section 10.2).
final class SheetViewController: NSViewController {
    let document: SheetDocument
    let grid: SheetGridView
    let scroll = NSScrollView()
    let nameBox = NSTextField(labelWithString: "A1")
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
        nameBox.font = BrandFont.dataLarge
        nameBox.textColor = Palette.ink
        nameBox.setAccessibilityLabel("Cell reference")
        formula.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        formula.isEditable = true
        formula.isSelectable = true
        formula.target = self
        formula.action = #selector(commitFormulaBar(_:))
        formula.bezelStyle = .squareBezel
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
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(grid, selector: #selector(SheetGridView.scrolled), name: NSView.boundsDidChangeNotification,
                                               object: scroll.contentView)
        tabs.orientation = .horizontal
        tabs.spacing = 16
        tabs.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        let tabBar = NSView()
        tabBar.addSubview(tabs)
        let rule1 = hairline(), rule2 = hairline()
        for v in [bar, rule1, scroll, rule2, tabBar, tabs] { v.translatesAutoresizingMaskIntoConstraints = false }
        for v in [bar, rule1, scroll, rule2, tabBar] { root.addSubview(v) }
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
            scroll.bottomAnchor.constraint(equalTo: rule2.topAnchor),
            rule2.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            rule2.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            rule2.heightAnchor.constraint(equalToConstant: 1),
            rule2.bottomAnchor.constraint(equalTo: tabBar.topAnchor),
            tabBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            tabBar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            tabBar.heightAnchor.constraint(equalToConstant: 26),
            tabs.leadingAnchor.constraint(equalTo: tabBar.leadingAnchor),
            tabs.topAnchor.constraint(equalTo: tabBar.topAnchor),
            tabs.bottomAnchor.constraint(equalTo: tabBar.bottomAnchor),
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

    /// Return in the formula bar: the typed text goes into the selected cell.
    @objc func commitFormulaBar(_ sender: Any?) {
        let (r, c) = grid.selected
        grid.setCell(r, c, formula.stringValue)
        view.window?.makeFirstResponder(grid)
    }

    func selectionChanged() {
        let (r, c) = grid.selected
        nameBox.stringValue = cellRefName(r: Int32(r), c: Int32(c))
        formula.stringValue = document.workbook.raw(sheet: grid.sheet, row: r, col: c)
    }

    /// The sheet tabs: plain text, the active one in ink with a 2 pt line under it (guide 10.2).
    func rebuildTabs() {
        tabs.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (i, name) in document.workbook.sheetNames.enumerated() {
            let tab = SheetTab(title: name, active: i == grid.sheet) { [weak self] in
                guard let self else { return }
                self.grid.show(sheet: i)
                self.rebuildTabs()
                self.selectionChanged()
            }
            tabs.addArrangedSubview(tab)
        }
    }
}

/// One sheet tab: a text button; the active one has a line under it, not only a colour.
final class SheetTab: NSButton {
    let active: Bool
    let onPick: () -> Void

    init(title: String, active: Bool, onPick: @escaping () -> Void) {
        self.active = active
        self.onPick = onPick
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        font = NSFont.systemFont(ofSize: 12, weight: active ? .medium : .regular)
        contentTintColor = active ? Palette.ink : Palette.inkSecondary
        target = self
        action = #selector(pick)
        setAccessibilityLabel("Sheet \(title)")
        setAccessibilityValue(active ? "selected" : "")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func pick() { onPick() }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if active {
            Palette.ink.setFill()
            NSRect(x: 0, y: bounds.maxY - 2, width: bounds.width, height: 2).fill()
        }
    }

    override var isFlipped: Bool { true }
}

/// The grid of one sheet, drawn by hand: headers in Paper Mono on paper, 1 px rules, the cells as the core shows them
/// (number formats applied, formulas calculated), with each cell's own font, fill and alignment.
final class SheetGridView: NSView {
    let workbook: Workbook
    private(set) var sheet = 0
    /// The selected cell (row, column).
    private(set) var selected = (0, 0)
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
        var w = Self.headerW
        for c in 0..<colCount { w += colWidth(c) }
        var h = Self.headerH
        for r in 0..<rowCount { h += rowHeight(r) }
        setFrameSize(NSSize(width: w, height: h))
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

    func colX(_ c: Int) -> CGFloat {
        var x = Self.headerW
        for i in 0..<c { x += colWidth(i) }
        return x
    }

    func rowY(_ r: Int) -> CGFloat {
        var y = Self.headerH
        for i in 0..<r { y += rowHeight(i) }
        return y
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
        // The selection: a 2 pt border in the accent colour.
        let (sr, sc) = selected
        let sel = NSRect(x: colX(sc), y: rowY(sr), width: colWidth(sc), height: rowHeight(sr))
        NSColor.controlAccentColor.setStroke()
        let path = NSBezierPath(rect: sel.insetBy(dx: 0, dy: 0))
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
        let (sr, sc) = selected
        for (c, cx, cw) in cols {
            let label = sheetColName(c: Int32(c)) as NSString
            let size = label.size(withAttributes: attrs)
            var a = attrs
            if c == sc { a[.foregroundColor] = Palette.ink }
            label.draw(at: NSPoint(x: cx + (cw - size.width) / 2, y: visible.minY + (Self.headerH - size.height) / 2), withAttributes: a)
            Palette.rule.setFill()
            NSRect(x: cx + cw - 1, y: visible.minY, width: 1, height: Self.headerH).fill()
        }
        for (r, ry, rh) in rows {
            let label = "\(r + 1)" as NSString
            let size = label.size(withAttributes: attrs)
            var a = attrs
            if r == sr { a[.foregroundColor] = Palette.ink }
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
        select(cell.0, cell.1)
    }

    func cellAt(_ p: NSPoint) -> (Int, Int)? {
        let visible = visibleRect
        if p.x < visible.minX + Self.headerW || p.y < visible.minY + Self.headerH { return nil }
        var x = Self.headerW, col = -1
        for c in 0..<colCount {
            x += colWidth(c)
            if p.x < x { col = c; break }
        }
        var y = Self.headerH, row = -1
        for r in 0..<rowCount {
            y += rowHeight(r)
            if p.y < y { row = r; break }
        }
        return row >= 0 && col >= 0 ? (row, col) : nil
    }

    func select(_ row: Int, _ col: Int) {
        selected = (max(0, min(row, rowCount - 1)), max(0, min(col, colCount - 1)))
        let rect = NSRect(x: colX(selected.1), y: rowY(selected.0), width: colWidth(selected.1), height: rowHeight(selected.0))
        scrollToVisible(rect.insetBy(dx: -Self.headerW, dy: -Self.headerH))
        needsDisplay = true
        onSelect?()
        let name = cellRefName(r: Int32(selected.0), c: Int32(selected.1))
        setAccessibilityValue("\(name), \(workbook.shown(sheet: sheet, row: selected.0, col: selected.1))")
    }

    override func keyDown(with event: NSEvent) {
        let (r, c) = selected
        let shift = event.modifierFlags.contains(.shift)
        switch event.specialKey {
        case .upArrow: select(r - 1, c)
        case .downArrow: select(r + 1, c)
        case .carriageReturn, .enter: select(shift ? r - 1 : r + 1, c)
        case .leftArrow: select(r, c - 1)
        case .rightArrow: select(r, c + 1)
        case .tab: select(r, c + 1)
        case .backTab: select(r, c - 1)
        case .delete, .deleteForward: setCell(r, c, "")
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

    /// Edit > Delete: clears the selected cell.
    @objc func delete(_ sender: Any?) {
        setCell(selected.0, selected.1, "")
    }

    /// Edit the selected cell in place: with `initial` replacing its content, or with what is typed in it now.
    func beginEditing(with initial: String?) {
        endEditing(commit: false)
        let (r, c) = selected
        let rect = NSRect(x: colX(c), y: rowY(r), width: max(colWidth(c), 60), height: rowHeight(r)).insetBy(dx: -1, dy: -1)
        let field = CellEditor(frame: rect)
        field.stringValue = initial ?? workbook.raw(sheet: sheet, row: r, col: c)
        field.font = NSFont.systemFont(ofSize: 11)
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
    func setCell(_ r: Int, _ c: Int, _ raw: String) {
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
        needsDisplay = true
        onChange?()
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
