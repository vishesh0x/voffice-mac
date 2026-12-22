import AppKit

/// Reads edited AppKit text back into the core's paragraphs: the other half of `DocText`.
///
/// Each paragraph of the text carries the `ParaInfo` of the paragraph it came from, and each run its `RunInfo`. A run
/// keeps everything the file said about it, and takes from the text only what the person changed: bold, italic, size,
/// font family, colour, underline, strikethrough, highlight and link. So a font that the Mac does not have (Calibri)
/// is written back as Calibri, not as the font it was drawn with. Pictures, tables and text boxes are written back as
/// they came (the text editor does not change them).
public enum DocTextReader {
    public static func paras(from text: NSAttributedString, doc: DocData) -> [DocPara] {
        let string = text.string as NSString
        var out: [DocPara] = []
        var seen = Set<ObjectIdentifier>()
        var lastInfo: ParaInfo?
        var location = 0
        while location <= string.length {
            let range: NSRange
            if location == string.length {
                // The last paragraph may be empty (the text ends with a line end).
                if string.length > 0, string.character(at: string.length - 1) != 0x0A { break }
                range = NSRange(location: location, length: 0)
            } else {
                range = string.paragraphRange(for: NSRange(location: location, length: 0))
            }
            let probe = min(range.location, max(0, text.length - 1))
            let info = text.length > 0 ? (text.attribute(.vofficeParaInfo, at: probe, effectiveRange: nil) as? ParaInfo) ?? lastInfo : lastInfo
            let contentRange = NSRange(location: range.location, length: max(0, range.length - lineEndLength(string, range)))
            if let info, info.isBlock {
                // A picture, table or text box: once, as it came.
                if !seen.contains(ObjectIdentifier(info)) {
                    seen.insert(ObjectIdentifier(info))
                    out.append(info.para)
                }
            } else {
                var para = info?.para ?? DocText.emptyPara
                if let info, seen.contains(ObjectIdentifier(info)) {
                    // A paragraph made by Return: the same style, a fresh paragraph (no page break, no list restart).
                    para.pageBreak = false
                    para.sectionBreak = false
                    para.dropCap = false
                    para.start = 0
                    para.standIn = false
                }
                if let info { seen.insert(ObjectIdentifier(info)) }
                para.runs = runs(text, contentRange)
                if contentRange.length > 0 || range.length > 0,
                   let style = text.attribute(.paragraphStyle, at: probe, effectiveRange: nil) as? NSParagraphStyle,
                   let info, style.alignment != info.alignment {
                    para.align = alignCode(style.alignment)
                }
                out.append(para)
            }
            lastInfo = info
            if range.length == 0 { break }
            location = NSMaxRange(range)
        }
        if out.isEmpty { out.append(DocText.emptyPara) }
        return out
    }

    static func lineEndLength(_ s: NSString, _ r: NSRange) -> Int {
        guard r.length > 0 else { return 0 }
        let last = s.character(at: NSMaxRange(r) - 1)
        if last == 0x0A || last == 0x2029 || last == 0x0D {
            if last == 0x0A, r.length > 1, s.character(at: NSMaxRange(r) - 2) == 0x0D { return 2 }
            return 1
        }
        return 0
    }

    static func alignCode(_ a: NSTextAlignment) -> Int32 {
        switch a {
        case .center: return 1
        case .right: return 2
        case .justified: return 3
        default: return 0
        }
    }

    /// The runs of one paragraph's text (its list label left out), merged by the core where they are alike.
    static func runs(_ text: NSAttributedString, _ range: NSRange) -> [DocRun] {
        guard range.length > 0 else { return [] }
        var out: [DocRun] = []
        var previous: DocRun?
        text.enumerateAttributes(in: range, options: []) { attrs, r, _ in
            if attrs[.vofficeListLabel] != nil { return }
            let piece = (text.string as NSString).substring(with: r)
            let info = attrs[.vofficeRunInfo] as? RunInfo
            var run = info?.run ?? previous ?? DocText.plainRun("")
            // Text shown in capitals keeps its own case where it was not changed.
            if let info, run.caps, piece == info.run.text.uppercased() { run.text = info.run.text } else { run.text = piece }
            if let info { apply(attrs, to: &run, drawn: info) }
            out.append(run)
            previous = run
        }
        return runsNorm(runs: out)
    }

    /// Takes the changes the person made (the text's attributes against how the run was drawn) into the run.
    static func apply(_ attrs: [NSAttributedString.Key: Any], to run: inout DocRun, drawn: RunInfo) {
        if let font = attrs[.font] as? NSFont {
            let traits = NSFontManager.shared.traits(of: font)
            let drawnTraits = NSFontManager.shared.traits(of: drawn.font)
            if traits.contains(.boldFontMask) != drawnTraits.contains(.boldFontMask) { run.b = traits.contains(.boldFontMask) }
            if traits.contains(.italicFontMask) != drawnTraits.contains(.italicFontMask) { run.i = traits.contains(.italicFontMask) }
            if run.va == 0, abs(font.pointSize - drawn.font.pointSize) > 0.01 { run.size = Float(font.pointSize) }
            if font.familyName != drawn.font.familyName, let family = font.familyName { run.font = family }
        }
        if run.rev == 0 {
            let color = attrs[.foregroundColor] as? NSColor ?? .black
            if !same(color, drawn.color) { run.color = Argb.value(color) }
            let underline = attrs[.underlineStyle] as? Int ?? 0
            if underline != drawn.underline {
                run.u = underline != 0
                run.uStyle = underline == NSUnderlineStyle.double.rawValue ? 1 : 0
            }
            let strike = attrs[.strikethroughStyle] as? Int ?? 0
            if strike != drawn.strike {
                run.strike = strike != 0 && strike != NSUnderlineStyle.double.rawValue
                run.doubleStrike = strike == NSUnderlineStyle.double.rawValue
            }
        }
        if let bg = attrs[.backgroundColor] as? NSColor { run.hl = Argb.value(bg) } else { run.hl = 0 }
        if let url = attrs[.link] as? URL { run.link = url.absoluteString } else if let s = attrs[.link] as? String { run.link = s }
        else if run.link.map({ !$0.hasPrefix("#") }) ?? false { run.link = nil }
    }

    static func same(_ a: NSColor, _ b: NSColor) -> Bool {
        Argb.value(a) == Argb.value(b)
    }
}

extension DocText {
    /// A run with no direct formatting.
    public static func plainRun(_ text: String) -> DocRun {
        DocRun(text: text, b: false, i: false, u: false, size: 0, color: 0, font: nil, strike: false, hl: 0, va: 0, link: nil, rev: 0,
               uStyle: 0, spacing: 0, smallCaps: false, doubleStrike: false, caps: false)
    }
}
