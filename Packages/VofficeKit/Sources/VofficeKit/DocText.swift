import AppKit
import CoreText

public extension NSAttributedString.Key {
    /// The index in `DocData.paras` of the paragraph a piece of text comes from (on every character of it).
    static let vofficePara = NSAttributedString.Key("in.visheshraghuvanshi.voffice.para")
    /// Set on the label of a list item ("1.\t", "•\t"): drawn, but not part of the paragraph's text.
    static let vofficeListLabel = NSAttributedString.Key("in.visheshraghuvanshi.voffice.listLabel")
    /// The paragraph a piece of text comes from (a `ParaInfo`), on every character of it and its line end.
    static let vofficeParaInfo = NSAttributedString.Key("in.visheshraghuvanshi.voffice.paraInfo")
    /// The run a piece of text comes from (a `RunInfo`): what the file said and how it was drawn.
    static let vofficeRunInfo = NSAttributedString.Key("in.visheshraghuvanshi.voffice.runInfo")
}

/// The paragraph of the file behind a piece of text, and how it was drawn, so an edit can be read back into the model.
/// Text typed after a Return carries the same object: a second paragraph with the same info is a new paragraph.
public final class ParaInfo: NSObject {
    public let para: DocPara
    public let alignment: NSTextAlignment
    /// A picture, table or text box: drawn as a block that the text editor does not change.
    public var isBlock: Bool { para.image != nil || para.table != nil || para.textBox != nil }

    init(para: DocPara, alignment: NSTextAlignment) {
        self.para = para
        self.alignment = alignment
    }
}

/// The run of the file behind a piece of text, with the font, colour and lines it was drawn with.
public final class RunInfo: NSObject {
    public let run: DocRun
    let font: NSFont
    let color: NSColor
    let underline: Int
    let strike: Int

    init(run: DocRun, attributes: [NSAttributedString.Key: Any]) {
        self.run = run
        font = attributes[.font] as? NSFont ?? NSFont.systemFont(ofSize: 11)
        color = attributes[.foregroundColor] as? NSColor ?? .black
        underline = attributes[.underlineStyle] as? Int ?? 0
        strike = attributes[.strikethroughStyle] as? Int ?? 0
    }
}

/// Paragraph styles in the order of the core's `PStyle` (the numbers cross the bridge).
public enum ParaStyle: UInt8, CaseIterable {
    case body = 0, title, subtitle, h1, h2, h3, h4, bullet, number, quote, code, h5, h6

    public var label: String {
        switch self {
        case .body: return "Body"
        case .title: return "Title"
        case .subtitle: return "Subtitle"
        case .h1: return "Heading 1"
        case .h2: return "Heading 2"
        case .h3: return "Heading 3"
        case .h4: return "Heading 4"
        case .h5: return "Heading 5"
        case .h6: return "Heading 6"
        case .bullet: return "Bulleted List"
        case .number: return "Numbered List"
        case .quote: return "Quote"
        case .code: return "Code"
        }
    }

    /// Styles in the order a style menu shows them (headings together).
    public static let menuOrder: [ParaStyle] = [.body, .title, .subtitle, .h1, .h2, .h3, .h4, .h5, .h6, .bullet, .number, .quote, .code]

    public var outline: Int {
        switch self {
        case .h1: return 1
        case .h2: return 2
        case .h3: return 3
        case .h4: return 4
        case .h5: return 5
        case .h6: return 6
        default: return 0
        }
    }
}

/// The document as AppKit text: one text paragraph per core paragraph, pictures and tables as attachments and text
/// tables, in the fonts, sizes, colours and spacing of the file. Pages always draw as paper (black text on white,
/// whatever the system appearance), as on Android.
public final class DocText {
    public let doc: DocData
    private var infos: [Int: ParaInfo] = [:]
    /// The width of the text column, in points.
    public let textWidth: CGFloat

    public init(doc: DocData) {
        self.doc = doc
        let page = pageSetupSane(page: doc.page)
        textWidth = CGFloat(max(72, page.w - page.left - page.right))
    }

    /// How a paragraph style looks in this document (the style id of the file first, then the app style, then body).
    public func look(of p: DocPara) -> DocLook {
        if let id = p.styleId, let l = doc.byId.first(where: { $0.id == id }) { return l.look }
        if let l = doc.byStyle.first(where: { $0.style == p.style }) { return l.look }
        return doc.byStyle.first(where: { $0.style == 0 })?.look
            ?? DocLook(font: "Calibri", sizePt: 11, color: 0, bold: false, italic: false, before: 0, after: 8, line: 1.08,
                       align: -1, ruleBelow: 0, contextual: false, keepNext: false, keepLines: false, widow: false)
    }

    /// The whole document.
    public func attributedString() -> NSAttributedString {
        let out = NSMutableAttributedString()
        let numbers = listNumbers()
        for (i, p) in doc.paras.enumerated() {
            out.append(paragraph(i, p, number: numbers.indices.contains(i) ? Int(numbers[i]) : 1))
            if i < doc.paras.count - 1 {
                out.append(NSAttributedString(string: "\n", attributes: paraBreakAttributes(i, p)))
            }
        }
        // Footnotes stay in the model (`doc.footnotes`); the editor does not show them yet, so they are never read
        // back as body text.
        return out
    }

    /// The number of each numbered-list item (the core counts them, with restarts and start values).
    func listNumbers() -> [Int32] {
        docListNumbersFrom(styles: doc.paras.map { Int32($0.style) }, levels: doc.paras.map(\.level),
                           blocks: doc.paras.map { $0.image != nil || $0.table != nil || $0.textBox != nil },
                           starts: doc.paras.map(\.start))
    }

    func paraBreakAttributes(_ i: Int, _ p: DocPara) -> [NSAttributedString.Key: Any] {
        let l = look(of: p)
        let style = paragraphStyle(p, l)
        var attrs: [NSAttributedString.Key: Any] = [.font: Self.font(family: l.font, size: CGFloat(l.sizePt), bold: l.bold, italic: l.italic),
                                                    .paragraphStyle: style, .vofficePara: i, .foregroundColor: NSColor.black]
        attrs[.vofficeParaInfo] = info(i, p, style)
        return attrs
    }

    /// One info object per paragraph, shared by all its characters.
    func info(_ index: Int, _ p: DocPara, _ style: NSParagraphStyle) -> ParaInfo {
        if let i = infos[index] { return i }
        let i = ParaInfo(para: p, alignment: style.alignment)
        infos[index] = i
        return i
    }

    func paragraph(_ i: Int, _ p: DocPara, number: Int) -> NSAttributedString {
        let l = look(of: p)
        let style = paragraphStyle(p, l)
        if let table = p.table {
            return tableText(table, index: i, look: l)
        }
        if let image = p.image {
            let s = NSMutableAttributedString(attributedString: pictureText(image))
            s.addAttributes([.paragraphStyle: style, .vofficePara: i, .vofficeParaInfo: info(i, p, style)],
                            range: NSRange(location: 0, length: s.length))
            return s
        }
        let out = NSMutableAttributedString()
        if let box = p.textBox {
            let s = NSMutableAttributedString(attributedString: textBoxText(box, index: i, look: l))
            s.addAttribute(.vofficeParaInfo, value: info(i, p, style), range: NSRange(location: 0, length: s.length))
            return s
        }
        let kind = ParaStyle(rawValue: p.style)
        if kind == .bullet || kind == .number {
            let label: String
            if kind == .bullet {
                let level = Int(max(0, p.level))
                let own = doc.bullets.indices.contains(level) ? doc.bullets[level] : ""
                label = own.isEmpty ? docListBullet(level: p.level) : own
            } else {
                label = docListNumber(level: p.level, n: Int32(number))
            }
            var attrs = runAttributes(p.runs.first, look: l)
            attrs[.paragraphStyle] = style
            attrs[.vofficePara] = i
            attrs[.vofficeListLabel] = true
            attrs[.vofficeParaInfo] = info(i, p, style)
            attrs.removeValue(forKey: .link)
            out.append(NSAttributedString(string: label + "\t", attributes: attrs))
        }
        for run in p.runs {
            var attrs = runAttributes(run, look: l)
            attrs[.vofficeRunInfo] = RunInfo(run: run, attributes: attrs)
            attrs[.paragraphStyle] = style
            attrs[.vofficePara] = i
            attrs[.vofficeParaInfo] = info(i, p, style)
            out.append(NSAttributedString(string: run.caps ? run.text.uppercased() : run.text, attributes: attrs))
        }
        if p.runs.isEmpty || out.length == 0 {
            // An empty paragraph still has its height: the newline after it carries the font.
            return out
        }
        return out
    }

    func paragraphStyle(_ p: DocPara, _ l: DocLook) -> NSParagraphStyle {
        let s = NSMutableParagraphStyle()
        let align = p.align != 0 ? p.align : (l.align >= 0 ? l.align : 0)
        switch align {
        case 1: s.alignment = .center
        case 2: s.alignment = .right
        case 3: s.alignment = .justified
        default: s.alignment = .natural
        }
        s.paragraphSpacingBefore = CGFloat(p.before ?? l.before)
        s.paragraphSpacing = CGFloat(p.after ?? l.after)
        let line = CGFloat(p.line ?? l.line)
        s.lineHeightMultiple = line > 0 ? min(max(line, 0.6), 4) : 1
        var indent = CGFloat(p.indent)
        var first = CGFloat(p.firstLine)
        let kind = ParaStyle(rawValue: p.style)
        if kind == .bullet || kind == .number {
            // A hanging label: the text starts at a tab stop, the label in the margin before it.
            let step: CGFloat = 18
            let level = CGFloat(max(0, p.level))
            indent = max(indent, step * (level + 1))
            first = -step
            s.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
            s.defaultTabInterval = step
        } else if kind == .quote {
            indent = max(indent, 24)
        }
        s.headIndent = indent
        s.firstLineHeadIndent = max(0, indent + first)
        return s
    }

    /// The attributes of a run of text over the look of its paragraph.
    func runAttributes(_ run: DocRun?, look l: DocLook) -> [NSAttributedString.Key: Any] {
        var attrs: [NSAttributedString.Key: Any] = [:]
        let size = CGFloat((run?.size ?? 0) > 0 ? run!.size : l.sizePt)
        var font = Self.font(family: run?.font ?? l.font, size: size, bold: (run?.b ?? false) || l.bold,
                             italic: (run?.i ?? false) || l.italic)
        if let run, run.va != 0 {
            font = NSFontManager.shared.convert(font, toSize: size * 0.65)
            attrs[.baselineOffset] = run.va == 1 ? size * 0.35 : -size * 0.15
        }
        if let run, run.smallCaps {
            let d = font.fontDescriptor.addingAttributes([.featureSettings: [
                [NSFontDescriptor.FeatureKey.typeIdentifier: kLowerCaseType,
                 NSFontDescriptor.FeatureKey.selectorIdentifier: kLowerCaseSmallCapsSelector],
            ]])
            font = NSFont(descriptor: d, size: font.pointSize) ?? font
        }
        attrs[.font] = font
        let color = (run?.color ?? 0) != 0 ? run!.color : l.color
        attrs[.foregroundColor] = color != 0 ? Argb.color(color) : NSColor.black
        guard let run else { return attrs }
        if run.hl != 0 { attrs[.backgroundColor] = Argb.color(run.hl) }
        if run.u {
            switch run.uStyle {
            case 1: attrs[.underlineStyle] = NSUnderlineStyle.double.rawValue
            case 2: attrs[.underlineStyle] = NSUnderlineStyle([.single, .patternDot]).rawValue
            case 3: attrs[.underlineStyle] = NSUnderlineStyle([.thick, .patternDot]).rawValue
            case 4: attrs[.underlineStyle] = NSUnderlineStyle([.single, .patternDash]).rawValue
            default: attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
        }
        if run.strike { attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        if run.doubleStrike { attrs[.strikethroughStyle] = NSUnderlineStyle.double.rawValue }
        if run.spacing != 0 { attrs[.kern] = CGFloat(run.spacing) }
        if let link = run.link, !link.isEmpty, !link.hasPrefix("#"), let url = URL(string: link) {
            attrs[.link] = url
        }
        switch run.rev {
        case 1:
            attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
            attrs[.underlineColor] = Self.revisionColor
            attrs[.foregroundColor] = Self.revisionColor
        case 2:
            attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            attrs[.strikethroughColor] = Self.revisionColor
            attrs[.foregroundColor] = Self.revisionColor
        default: break
        }
        return attrs
    }

    /// Tracked changes are drawn in the app's vermilion, the editor's red pencil.
    static let revisionColor = NSColor(srgbRed: 0xC4 / 255.0, green: 0x42 / 255.0, blue: 0x1A / 255.0, alpha: 1)

    func pictureText(_ image: DocImage) -> NSAttributedString {
        guard let picture = NSImage(data: image.bytes), picture.size.width > 0, picture.size.height > 0 else {
            return NSAttributedString(string: "\u{FFFC}")
        }
        let width = min(textWidth, max(4, CGFloat(image.frac) * textWidth))
        let height = width * picture.size.height / picture.size.width
        let attachment = NSTextAttachment()
        attachment.image = picture
        attachment.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        return NSAttributedString(attachment: attachment)
    }

    func textBoxText(_ box: DocTextBox, index: Int, look l: DocLook) -> NSAttributedString {
        let block = NSTextBlock()
        block.setWidth(0.5, type: .absoluteValueType, for: .border)
        block.setBorderColor(NSColor(white: 0.55, alpha: 1))
        block.setWidth(8, type: .absoluteValueType, for: .padding)
        if box.fill != 0 { block.backgroundColor = Argb.color(box.fill) }
        let style = NSMutableParagraphStyle()
        style.textBlocks = [block]
        var attrs = runAttributes(nil, look: l)
        attrs[.paragraphStyle] = style
        attrs[.vofficePara] = index
        return NSAttributedString(string: box.text, attributes: attrs)
    }

    /// A table as AppKit text-table blocks: one paragraph per cell, rich cells with their own runs.
    func tableText(_ t: DocTable, index: Int, look l: DocLook) -> NSAttributedString {
        let rows = t.rows.count
        let cols = t.rows.map(\.count).max() ?? 0
        guard rows > 0, cols > 0 else { return NSAttributedString(string: "") }
        let table = NSTextTable()
        table.numberOfColumns = cols
        table.collapsesBorders = true
        table.layoutAlgorithm = .fixedLayoutAlgorithm
        table.setContentWidth(100, type: .percentageValueType)
        let fractions = tableFractions(widths: t.widths, colCount: Int32(cols))
        let out = NSMutableAttributedString()
        var covered = Set<Int>()
        for span in t.spans where span.rowSpan > 1 || span.colSpan > 1 {
            for r in Int(span.row)..<Int(span.row + max(1, span.rowSpan)) {
                for c in Int(span.col)..<Int(span.col + max(1, span.colSpan)) where !(r == Int(span.row) && c == Int(span.col)) {
                    covered.insert(r * 10_000 + c)
                }
            }
        }
        for r in 0..<rows {
            for c in 0..<cols where !covered.contains(r * 10_000 + c) {
                let span = t.spans.first { Int($0.row) == r && Int($0.col) == c }
                let block = NSTextTableBlock(table: table, startingRow: r, rowSpan: Int(max(1, span?.rowSpan ?? 1)),
                                             startingColumn: c, columnSpan: Int(max(1, span?.colSpan ?? 1)))
                if fractions.indices.contains(c) {
                    block.setValue(CGFloat(fractions[c]) * 100, type: .percentageValueType, for: .width)
                }
                if t.borders {
                    block.setWidth(0.5, type: .absoluteValueType, for: .border)
                    block.setBorderColor(NSColor(white: 0.45, alpha: 1))
                }
                block.setWidth(CGFloat(max(2, t.cellPad)), type: .absoluteValueType, for: .padding)
                if let fill = t.shading.first(where: { Int($0.row) == r && Int($0.col) == c }), fill.value != 0 {
                    block.backgroundColor = Argb.color(fill.value)
                }
                if let v = t.vAlign.first(where: { Int($0.row) == r && Int($0.col) == c }) {
                    block.verticalAlignment = v.value == 1 ? .middleAlignment : v.value == 2 ? .bottomAlignment : .topAlignment
                }
                out.append(cellText(t, row: r, col: c, block: block, index: index, look: l))
            }
        }
        return out
    }

    func cellText(_ t: DocTable, row: Int, col: Int, block: NSTextTableBlock, index: Int, look l: DocLook) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let rich = t.rich.first { Int($0.row) == row && Int($0.col) == col }
        let paras: [(runs: [DocRun], align: Int32)]
        if let rich, !rich.paras.isEmpty {
            paras = rich.paras.map { ($0.runs, $0.align) }
        } else {
            let text = t.rows.indices.contains(row) && t.rows[row].indices.contains(col) ? t.rows[row][col] : ""
            paras = [([DocRun(text: text, b: false, i: false, u: false, size: 0, color: 0, font: nil, strike: false, hl: 0,
                              va: 0, link: nil, rev: 0, uStyle: 0, spacing: 0, smallCaps: false, doubleStrike: false,
                              caps: false)], 0)]
        }
        for p in paras {
            let style = NSMutableParagraphStyle()
            style.textBlocks = [block]
            style.alignment = p.align == 1 ? .center : p.align == 2 ? .right : p.align == 3 ? .justified : .natural
            for run in p.runs {
                var attrs = runAttributes(run, look: l)
                attrs[.paragraphStyle] = style
                attrs[.vofficePara] = index
                attrs[.vofficeParaInfo] = info(index, doc.paras[index], NSParagraphStyle.default)
                out.append(NSAttributedString(string: run.text, attributes: attrs))
            }
            // Each cell paragraph ends with a newline: AppKit ends a table cell at the end of its last paragraph.
            var end = runAttributes(nil, look: l)
            end[.paragraphStyle] = style
            end[.vofficePara] = index
            end[.vofficeParaInfo] = info(index, doc.paras[index], NSParagraphStyle.default)
            out.append(NSAttributedString(string: "\n", attributes: end))
        }
        return out
    }

    func footnotes() -> NSAttributedString {
        let out = NSMutableAttributedString(string: "\n")
        let body = look(of: doc.paras.first ?? DocText.emptyPara)
        for (k, note) in doc.footnotes.enumerated() {
            var attrs = runAttributes(nil, look: body)
            attrs[.font] = Self.font(family: body.font, size: CGFloat(max(8, body.sizePt - 2)), bold: false, italic: false)
            out.append(NSAttributedString(string: "\n\(k + 1)  \(note)", attributes: attrs))
        }
        return out
    }

    static let emptyPara = DocPara(style: 0, styleId: nil, runs: [], align: 0, image: nil, table: nil, before: nil, after: nil,
                                   line: nil, indent: 0, firstLine: 0, pageBreak: false, level: 0, joined: false,
                                   standIn: false, dropCap: false, sectionBreak: false, textBox: nil, mark: nil, start: 0,
                                   keepNext: nil, keepLines: nil, widow: nil)

    /// A font for a family name from a file. When the Mac does not have the family (Calibri, Cambria, Arial Narrow ...),
    /// the core says which generic face it is drawn with: the system sans-serif, a serif, or a monospaced face.
    public static func font(family: String, size: CGFloat, bold: Bool, italic: Bool) -> NSFont {
        let size = min(max(size, 1), 400)
        let light = docFontIsLight(name: family)
        var traits: NSFontTraitMask = []
        if bold { traits.insert(.boldFontMask) }
        if italic { traits.insert(.italicFontMask) }
        let weight = bold ? 9 : (light ? 3 : 5)
        if let f = NSFontManager.shared.font(withFamily: family, traits: traits, weight: weight, size: size) {
            return f
        }
        var base: NSFont
        switch docFontFamily(name: family) {
        case 1:
            let d = NSFont.systemFont(ofSize: size).fontDescriptor.withDesign(.serif)
            base = d.flatMap { NSFont(descriptor: $0, size: size) } ?? NSFont(name: "Times New Roman", size: size)
                ?? NSFont.systemFont(ofSize: size)
        case 2:
            base = NSFont.monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular)
        default:
            base = NSFont.systemFont(ofSize: size, weight: bold ? .bold : (light ? .light : .regular))
        }
        if bold { base = NSFontManager.shared.convert(base, toHaveTrait: .boldFontMask) }
        if italic { base = NSFontManager.shared.convert(base, toHaveTrait: .italicFontMask) }
        return base
    }
}
