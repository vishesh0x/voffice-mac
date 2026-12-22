import Foundation

/// A presentation: the core's `DeckHandle` keeps the package and edits it in place (Android does the same), and gives
/// the slides as plain records (`deck()`) for drawing.
public final class SlideFile {
    public let handle: DeckHandle
    public var format: FileFormat

    init(handle: DeckHandle, format: FileFormat) {
        self.handle = handle
        self.format = format
    }

    /// A new 16:9 presentation with one title slide; `theme` picks one of the core's built-in themes.
    public static func new(theme: Int = 0) throws -> SlideFile {
        let empty = SlideDeck(slides: [DeckSlide(shapes: [], bg: nil, notes: "", transition: 0, hidden: false, fx: nil, anims: [])],
                              wPt: 960, hPt: 540)
        do {
            let handle = try DeckHandle.pptx(entries: try deckPackageEntries(data: pptxWriteDeck(deck: empty)))
            let themes = slideBuiltinThemes()
            if themes.indices.contains(theme) { handle.applyTheme(theme: themes[theme]) }
            let layouts = slideLayoutIds()
            if let title = layouts.first, handle.addSlide(after: 0, layout: Int32(title), texts: ["", ""]) {
                handle.delete(i: 0)
            }
            return SlideFile(handle: handle, format: FileFormat("pptx"))
        } catch {
            throw FileProblem.from(error)
        }
    }

    /// Reads a presentation from its bytes; `name` is a hint for the format.
    public static func read(_ data: Data, name: String) throws -> SlideFile {
        try checkSize(data)
        let format = FileFormat.detect(name: name, data: data)
        if format.id == "unsupported" || format.family != .slides { throw FileProblem.unsupported }
        do {
            switch format.id {
            case "odp":
                let zipped = format.isFlatOdf(data) ? try flatOdfZip(bytes: data) : data
                return SlideFile(handle: try DeckHandle.odp(entries: try deckPackageEntries(data: zipped)), format: format)
            case "ppt":
                // The old binary format opens as a modern copy: the core reads its slides, writes them as .pptx,
                // and the copy is edited and saved as .pptx.
                let pptx = pptxWriteDeck(deck: LegacySlides.deck(try readLegacyPpt(data: data)))
                return SlideFile(handle: try DeckHandle.pptx(entries: try deckPackageEntries(data: pptx)), format: format)
            default:
                return SlideFile(handle: try DeckHandle.pptx(entries: try deckPackageEntries(data: data)), format: format)
            }
        } catch {
            throw FileProblem.from(error)
        }
    }

    /// The package as it is now, for Undo (`restored(_:)` reads it back).
    public func snapshot() -> Data { handle.write() }

    /// A presentation of the same kind from bytes that `snapshot()` gave.
    public func restored(_ bytes: Data) throws -> SlideFile {
        do {
            let entries = try deckPackageEntries(data: bytes)
            let h = format.id == "odp" ? try DeckHandle.odp(entries: entries) : try DeckHandle.pptx(entries: entries)
            return SlideFile(handle: h, format: format)
        } catch {
            throw FileProblem.from(error)
        }
    }

    /// The slides as plain records, to draw.
    public func deck() -> SlideDeck { handle.deck() }

    /// The bytes of the presentation. The handle writes its own package kind (.pptx or .odp); saving a .pptx deck as
    /// .odp (or the other way) goes through the plain records.
    public func write(name: String) throws -> Data {
        let wantsOdp = name.lowercased().hasSuffix(".odp")
        let isOdp = format.id == "odp"
        if wantsOdp == isOdp { return handle.write() }
        return wantsOdp ? odpWriteDeck(deck: handle.deck()) : pptxWriteDeck(deck: handle.deck())
    }
}

/// Legacy PowerPoint 97-2003 slides (the core's reader) as the plain deck records the writers take.
enum LegacySlides {
    static func deck(_ d: LegacyDeck) -> SlideDeck {
        SlideDeck(slides: d.slides.map { s in
            DeckSlide(shapes: s.shapes.map(shape), bg: s.bg, notes: s.notes, transition: s.transition, hidden: s.hidden,
                      fx: nil, anims: [])
        }, wPt: d.wPt, hPt: d.hPt)
    }

    static func shape(_ s: LegacyShape) -> DeckShape {
        DeckShape(
            x: s.x, y: s.y, w: s.w, h: s.h,
            lines: s.lines.map { l in
                DeckLine(text: l.text, sizePt: l.sizePt, bold: l.bold, bullet: l.bullet, color: l.color, refId: nil,
                         italic: l.italic, align: l.align, level: l.level, bulletChar: l.bulletChar, underline: l.underline,
                         prefix: "", font: l.font, spacing: l.spacing, spaceBefore: 0, spaceAfter: 0)
            },
            fill: s.fill,
            image: s.image.map { DeckPicture(bytes: $0.bytes, width: $0.width, height: $0.height) },
            center: false, geom: s.geom, anchor: s.anchor, line: s.line, table: nil, chart: nil, rotation: s.rotation,
            look: nil, key: nil, build: s.build, effect: s.effect, flipH: false, flipV: false, adj: [], head: 0, tail: 0,
            lineW: 0, name: nil, link: nil, media: nil, altText: nil, crop: nil, connector: nil, opacity: 1, textFit: 0,
            insets: [], wrap: true)
    }
}
