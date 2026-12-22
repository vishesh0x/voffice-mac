import AppKit
import SwiftUI
import VofficeKit

/// The colour tokens of the design guide (section 5.1), from the asset catalog. View code never writes a hex value.
enum Palette {
    static let paper = NSColor(named: "paper")!
    static let ink = NSColor(named: "ink")!
    static let inkSecondary = NSColor(named: "inkSecondary")!
    static let rule = NSColor(named: "rule")!
    static let ruleStrong = NSColor(named: "ruleStrong")!
    static let desk = NSColor(named: "desk")!
    static let card = NSColor(named: "card")!
    static let vermilion = NSColor(named: "vermilion")!
    static let vermilionText = NSColor(named: "vermilionText")!
    static let vermilionWash = NSColor(named: "vermilionWash")!

    /// The file-type ink of a family: a spine on a thumbnail or a dot in a list, never a large area.
    static func kind(_ family: DocumentFamily?) -> NSColor {
        switch family {
        case .document: return NSColor(named: "kindDoc")!
        case .sheet: return NSColor(named: "kindSheet")!
        case .slides: return NSColor(named: "kindSlides")!
        case .pdf: return NSColor(named: "kindPDF")!
        case nil: return Palette.inkSecondary
        }
    }

    /// The picture ink (only for picture files).
    static let kindImage = NSColor(named: "kindImage")!
}

extension Color {
    static let paper = Color(nsColor: Palette.paper)
    static let ink = Color(nsColor: Palette.ink)
    static let inkSecondary = Color(nsColor: Palette.inkSecondary)
    static let rule = Color(nsColor: Palette.rule)
    static let desk = Color(nsColor: Palette.desk)
    static let card = Color(nsColor: Palette.card)
    static let vermilion = Color(nsColor: Palette.vermilion)
}

/// The two brand fonts (guide section 5.3). The chrome uses the system font; these are for app-drawn content only.
/// Both files are variable fonts, so a weight is a value of their "wght" axis.
enum BrandFont {
    static let paperMono = "Paper Mono"
    static let atkinson = "Atkinson Hyperlegible Next"

    static func font(_ family: String, size: CGFloat, weight: CGFloat) -> NSFont {
        let wght: Int = 0x7767_6874 // the OpenType tag 'wght'
        let descriptor = NSFontDescriptor(fontAttributes: [
            .family: family,
            .variation: [NSNumber(value: wght): NSNumber(value: Double(weight))],
        ])
        // Scripts the brand fonts do not have (Devanagari, CJK ...) fall back to the system font.
        let cascade = descriptor.addingAttributes([.cascadeList: [NSFont.systemFont(ofSize: size).fontDescriptor]])
        return NSFont(descriptor: cascade, size: size) ?? NSFont.systemFont(ofSize: size)
    }

    // The type scale of the guide (section 5.3).
    static var heading1: NSFont { font(paperMono, size: 22, weight: 500) }
    static var heading2: NSFont { font(paperMono, size: 15, weight: 600) }
    static var label: NSFont { font(paperMono, size: 10, weight: 600) }
    static var name: NSFont { font(atkinson, size: 13, weight: 500) }
    static var nameLarge: NSFont { font(atkinson, size: 15, weight: 600) }
    static var body: NSFont { font(atkinson, size: 13, weight: 400) }
    static var data: NSFont { font(paperMono, size: 11, weight: 400) }
    static var dataLarge: NSFont { font(paperMono, size: 13, weight: 500) }
}

extension Font {
    static var vHeading1: Font { Font(BrandFont.heading1 as CTFont) }
    static var vHeading2: Font { Font(BrandFont.heading2 as CTFont) }
    static var vLabel: Font { Font(BrandFont.label as CTFont) }
    static var vName: Font { Font(BrandFont.name as CTFont) }
    static var vBody: Font { Font(BrandFont.body as CTFont) }
    static var vData: Font { Font(BrandFont.data as CTFont) }
    static var vDataLarge: Font { Font(BrandFont.dataLarge as CTFont) }

    /// The Library's list styles, scaled by Settings > General > Text size in lists.
    static func vListName(_ size: Int) -> Font {
        Font(BrandFont.font(BrandFont.atkinson, size: 13 * Prefs.listScale(size), weight: 500) as CTFont)
    }
    static func vListBody(_ size: Int) -> Font {
        Font(BrandFont.font(BrandFont.atkinson, size: 13 * Prefs.listScale(size), weight: 400) as CTFont)
    }
    static func vListData(_ size: Int) -> Font {
        Font(BrandFont.font(BrandFont.paperMono, size: 11 * Prefs.listScale(size), weight: 400) as CTFont)
    }
}

/// Dates in lists, short (guide 5.3): the time for today, the day and month this year, the year too for another year.
enum ShortDate {
    static func string(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if cal.component(.year, from: date) == cal.component(.year, from: Date()) {
            return date.formatted(.dateTime.day().month(.abbreviated))
        }
        return date.formatted(.dateTime.day().month(.abbreviated).year())
    }
}

/// The Voffice mark: one strip of paper folded into a V (paths from docs/brand/voffice-mark.svg; never redrawn by hand).
struct VofficeMark: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width / 60, size.height / 54)
            let t = CGAffineTransform(translationX: -24, y: -26).concatenating(CGAffineTransform(scaleX: s, y: s))
            ctx.fill(Path(Self.inkArm).applying(t), with: .color(.ink))
            ctx.fill(Path(Self.vermilionArm).applying(t), with: .color(.vermilion))
        }
        .aspectRatio(60.0 / 54.0, contentMode: .fit)
        .accessibilityLabel("Voffice")
    }

    static let inkArm = polygon("44.27,76.05 44.42,76.32 44.62,76.55 44.86,76.74 45.14,76.88 45.43,76.97 45.73,77.00 60.84,77.00 61.16,76.97 61.46,76.87 61.74,76.72 61.98,76.52 62.18,76.27 62.33,75.99 62.42,75.68 62.44,75.37 62.40,75.05 62.30,74.75 42.38,30.00 42.23,29.73 42.02,29.49 41.77,29.30 41.49,29.16 41.19,29.08 40.88,29.06 40.57,29.09 40.27,29.19 27.66,34.81 27.39,34.96 27.15,35.17 26.96,35.41 26.82,35.69 26.74,36.00 26.71,36.31 26.75,36.62 26.85,36.92")
    static let vermilionArm = polygon("45.70,74.75 45.60,75.05 45.56,75.37 45.58,75.68 45.67,75.99 45.82,76.27 46.02,76.52 46.26,76.72 46.54,76.87 46.84,76.97 47.16,77.00 62.27,77.00 62.57,76.97 62.86,76.88 63.14,76.74 63.38,76.55 63.58,76.32 63.73,76.05 81.15,36.92 81.25,36.62 81.29,36.31 81.26,36.00 81.18,35.69 81.04,35.41 80.85,35.17 80.61,34.96 80.34,34.81 67.73,29.19 67.43,29.09 67.12,29.06 66.81,29.08 66.51,29.16 66.23,29.30 65.98,29.49 65.77,29.73 65.62,30.00")

    static func polygon(_ points: String) -> CGPath {
        let p = CGMutablePath()
        let pts = points.split(separator: " ").compactMap { pair -> CGPoint? in
            let xy = pair.split(separator: ",").compactMap { Double($0) }
            return xy.count == 2 ? CGPoint(x: xy[0], y: xy[1]) : nil
        }
        guard let first = pts.first else { return p }
        p.move(to: first)
        for q in pts.dropFirst() { p.addLine(to: q) }
        p.closeSubpath()
        return p
    }
}
