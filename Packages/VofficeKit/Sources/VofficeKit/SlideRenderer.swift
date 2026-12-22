import AppKit
import CoreGraphics

/// Draws a slide of the core's plain deck records with Core Graphics: background, shapes from the core's preset
/// outlines (filled, outlined, shaded, mirrored, with arrow heads), pictures (cropped and cut to the outline), tables,
/// simple charts and text (shrunk to fit when the file asks for it). The same rules as the Android renderer.
///
/// The context must be flipped: the origin at the top left of the slide and y going down.
public enum SlideRenderer {
    /// `states`: the look of animated shapes at one moment of the slide show (the core's `SlideTimeline.stateAt`), by
    /// shape key. A shape that is not in it is drawn as it is.
    public static func draw(_ slide: DeckSlide, wPt: Float, in ctx: CGContext, size: CGSize,
                            states: [Int32: SlideShapeState] = [:]) {
        let w = size.width, h = size.height
        let bg = slide.bg.map { Argb.color($0, keepAlpha: true) } ?? .white
        ctx.setFillColor(bg.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))
        let dark = luminance(bg) < 0.4
        let k = w / CGFloat(max(wPt, 1))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        for shape in slide.shapes {
            let box = CGRect(x: CGFloat(shape.x) * w, y: CGFloat(shape.y) * h, width: CGFloat(shape.w) * w, height: CGFloat(shape.h) * h)
            let state = shape.key.flatMap { states[$0] }
            if let state, !state.visible || state.opacity <= 0 { continue }
            ctx.saveGState()
            var rotation = CGFloat(shape.rotation)
            if let state {
                ctx.translateBy(x: CGFloat(state.dx) * w, y: CGFloat(state.dy) * h)
                if state.scale != 1 {
                    ctx.translateBy(x: box.midX, y: box.midY)
                    ctx.scaleBy(x: CGFloat(state.scale), y: CGFloat(state.scale))
                    ctx.translateBy(x: -box.midX, y: -box.midY)
                }
                rotation += CGFloat(state.rotationDeg)
                if state.opacity < 1 {
                    ctx.setAlpha(CGFloat(state.opacity))
                    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                }
            }
            if rotation != 0 {
                ctx.translateBy(x: box.midX, y: box.midY)
                ctx.rotate(by: rotation * .pi / 180)
                ctx.translateBy(x: -box.midX, y: -box.midY)
            }
            if let shadow = shape.look?.shadow { drawShadow(ctx, shape, shadow, box, k) }
            let fill = fillOf(shape)
            let line = shape.table == nil ? lineOf(shape, k) : nil
            if let picture = shape.image {
                if let fill { drawOutline(ctx, shape, box, fill: fill, line: nil) }
                if shape.opacity > 0 { drawPicture(ctx, shape, picture, box) }
                if let line { drawOutline(ctx, shape, box, fill: nil, line: line) }
            } else if fill != nil || line != nil {
                drawOutline(ctx, shape, box, fill: fill, line: line)
            }
            if let table = shape.table {
                drawTable(ctx, table, box, k, line: shape.line.map { Argb.color($0, keepAlpha: true) } ?? NSColor(white: 0.2, alpha: 1), dark: dark)
            }
            if let chart = shape.chart { drawChart(ctx, chart, box, k, dark: dark) }
            if !shape.lines.isEmpty {
                let onDark = fill.map { luminance($0.color) < 0.4 } ?? dark
                drawText(shape, box, k, dark: onDark)
            }
            if let state, state.opacity < 1 { ctx.endTransparencyLayer() }
            ctx.restoreGState()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    /// The slide as a picture `pixelWidth` wide (thumbnails, the slide show, export).
    public static func image(_ slide: DeckSlide, deck: SlideDeck, pixelWidth: Int) -> CGImage? {
        let aspect = CGFloat(max(deck.hPt, 1)) / CGFloat(max(deck.wPt, 1))
        let pw = max(1, pixelWidth), ph = max(1, Int((CGFloat(pw) * aspect).rounded()))
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(ph))
        ctx.scaleBy(x: 1, y: -1)
        draw(slide, wPt: deck.wPt, in: ctx, size: CGSize(width: pw, height: ph))
        return ctx.makeImage()
    }

    // MARK: Fills and lines

    struct Fill {
        var color: NSColor
        var gradient: (kind: UInt8, stops: [SlideStop], angle: Float)?
    }

    struct Line {
        var color: NSColor
        var width: CGFloat
        var dash: [CGFloat]
    }

    static func fillOf(_ s: DeckShape) -> Fill? {
        guard let f = s.look?.fill else {
            return s.fill.map { Fill(color: Argb.color($0, keepAlpha: true)) }
        }
        let stops = f.stops.sorted { $0.pos < $1.pos }
        switch f.kind {
        case 1: return Fill(color: Argb.color(f.color, keepAlpha: true))
        case 2, 3:
            if stops.count < 2 { return Fill(color: Argb.color(stops.first?.color ?? f.color, keepAlpha: true)) }
            return Fill(color: Argb.color(stops[0].color, keepAlpha: true), gradient: (f.kind, stops, f.angleDeg))
        default: return nil
        }
    }

    static func lineOf(_ s: DeckShape, _ k: CGFloat) -> Line? {
        var width = max(1.2 * k, 1)
        if s.lineW > 0 { width = max(CGFloat(s.lineW) * k, 1) }
        guard let l = s.look?.line else {
            return s.line.map { Line(color: Argb.color($0, keepAlpha: true), width: width, dash: []) }
        }
        guard let c = l.color else { return nil }
        if l.widthPt > 0 { width = max(CGFloat(l.widthPt) * k, 1) }
        let dash = slideDashPattern(dash: l.dash).map { CGFloat($0) * width }
        return Line(color: Argb.color(c, keepAlpha: true), width: width, dash: dash)
    }

    static func luminance(_ c: NSColor) -> CGFloat {
        let s = c.usingColorSpace(.sRGB) ?? .white
        return 0.299 * s.redComponent + 0.587 * s.greenComponent + 0.114 * s.blueComponent
    }

    // MARK: Outlines

    static func path(_ cmds: [SlidePathCmd]) -> CGPath {
        let p = CGMutablePath()
        for c in cmds {
            let q = c.p.map { CGFloat($0) }
            switch c.op {
            case 0 where q.count >= 2: p.move(to: CGPoint(x: q[0], y: q[1]))
            case 1 where q.count >= 2: p.addLine(to: CGPoint(x: q[0], y: q[1]))
            case 2 where q.count >= 6:
                p.addCurve(to: CGPoint(x: q[4], y: q[5]), control1: CGPoint(x: q[0], y: q[1]), control2: CGPoint(x: q[2], y: q[3]))
            case 3 where q.count >= 4: p.addQuadCurve(to: CGPoint(x: q[2], y: q[3]), control: CGPoint(x: q[0], y: q[1]))
            case 4: p.closeSubpath()
            default: break
            }
        }
        return p
    }

    static func shaded(_ c: NSColor, _ shade: Int8) -> NSColor {
        guard shade != 0, let s = c.usingColorSpace(.sRGB) else { return c }
        if shade < 0 {
            return NSColor(srgbRed: s.redComponent * 0.6, green: s.greenComponent * 0.6, blue: s.blueComponent * 0.6, alpha: s.alphaComponent)
        }
        return NSColor(srgbRed: s.redComponent + (1 - s.redComponent) * 0.4, green: s.greenComponent + (1 - s.greenComponent) * 0.4,
                       blue: s.blueComponent + (1 - s.blueComponent) * 0.4, alpha: s.alphaComponent)
    }

    static func drawOutline(_ ctx: CGContext, _ s: DeckShape, _ box: CGRect, fill: Fill?, line: Line?) {
        let o = slideShapeOutline(name: s.geom, w: Float(box.width), h: Float(box.height), adj: s.adj)
        ctx.saveGState()
        ctx.translateBy(x: box.minX, y: box.minY)
        if s.flipH || s.flipV {
            ctx.translateBy(x: box.width / 2, y: box.height / 2)
            ctx.scaleBy(x: s.flipH ? -1 : 1, y: s.flipV ? -1 : 1)
            ctx.translateBy(x: -box.width / 2, y: -box.height / 2)
        }
        for part in o.paths {
            let p = path(part.cmds)
            if let fill, part.fill, !o.open {
                if let g = fill.gradient {
                    drawGradient(ctx, p, g, size: box.size)
                } else {
                    ctx.addPath(p)
                    ctx.setFillColor(shaded(fill.color, part.shade).cgColor)
                    ctx.fillPath()
                }
            }
            if let line, part.stroke {
                stroke(ctx, p, line)
            }
        }
        if let line, o.open, s.head > 0 || s.tail > 0, let ends = ends(o.paths) {
            for (kind, at) in [(s.head, 0), (s.tail, 4)] where kind > 0 {
                let a = slideArrowHead(kind: UInt8(clamping: kind), fromX: ends[at + 2], fromY: ends[at + 3], tipX: ends[at],
                                       tipY: ends[at + 1], lineWidth: Float(line.width))
                let p = path(a.cmds)
                if a.fill {
                    ctx.addPath(p)
                    ctx.setFillColor(line.color.cgColor)
                    ctx.fillPath()
                }
                if a.stroke { stroke(ctx, p, Line(color: line.color, width: line.width, dash: [])) }
            }
        }
        ctx.restoreGState()
    }

    static func stroke(_ ctx: CGContext, _ p: CGPath, _ line: Line) {
        ctx.addPath(p)
        ctx.setStrokeColor(line.color.cgColor)
        ctx.setLineWidth(line.width)
        ctx.setLineJoin(.round)
        ctx.setLineDash(phase: 0, lengths: line.dash)
        ctx.strokePath()
        ctx.setLineDash(phase: 0, lengths: [])
    }

    static func drawGradient(_ ctx: CGContext, _ p: CGPath, _ g: (kind: UInt8, stops: [SlideStop], angle: Float), size: CGSize) {
        let colors = g.stops.map { Argb.color($0.color, keepAlpha: true).cgColor } as CFArray
        var locations = g.stops.map { CGFloat(min(max($0.pos, 0), 1)) }
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: &locations) else { return }
        ctx.saveGState()
        ctx.addPath(p)
        ctx.clip()
        if g.kind == 2 {
            let l = slideGradientLine(angleDeg: g.angle, w: Float(size.width), h: Float(size.height)).map { CGFloat($0) }
            if l.count >= 4 {
                ctx.drawLinearGradient(gradient, start: CGPoint(x: l[0], y: l[1]), end: CGPoint(x: l[2], y: l[3]),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
        } else {
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let r = CGFloat(slideRadialRadius(w: Float(size.width), h: Float(size.height)))
            ctx.drawRadialGradient(gradient, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [.drawsAfterEndLocation])
        }
        ctx.restoreGState()
    }

    /// The two ends of the first stroked part, each with the point its line comes from (for arrow heads).
    static func ends(_ paths: [SlideSubPath]) -> [Float]? {
        guard let cmds = paths.first(where: { $0.stroke })?.cmds.filter({ $0.op != 4 }), cmds.count >= 2 else { return nil }
        func end(_ c: SlidePathCmd) -> [Float] { Array(c.p.suffix(2)) }
        let s = end(cmds[0])
        let s2 = Array(cmds[1].p.prefix(2))
        let e = end(cmds[cmds.count - 1])
        let last = cmds[cmds.count - 1].p
        let e2 = last.count >= 4 ? Array(last[(last.count - 4)..<(last.count - 2)]) : end(cmds[cmds.count - 2])
        guard s.count == 2, s2.count == 2, e.count == 2, e2.count == 2 else { return nil }
        return s + s2 + e + e2
    }

    static func drawShadow(_ ctx: CGContext, _ s: DeckShape, _ shadow: SlideShadow, _ box: CGRect, _ k: CGFloat) {
        let off = slideShadowOffset(shadow: shadow).map { CGFloat($0) * k }
        guard off.count >= 2 else { return }
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: off[0], height: off[1]), blur: CGFloat(shadow.blurPt) * k,
                      color: Argb.color(shadow.color, keepAlpha: true).cgColor)
        if s.image != nil {
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fill(box)
        } else if let fill = fillOf(s) {
            drawOutline(ctx, s, box, fill: Fill(color: fill.color.withAlphaComponent(1)), line: nil)
        }
        ctx.restoreGState()
    }

    // MARK: Pictures

    static func drawPicture(_ ctx: CGContext, _ s: DeckShape, _ picture: DeckPicture, _ box: CGRect) {
        guard let image = NSImage(data: picture.bytes), let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let cr = s.crop
        let fx0 = CGFloat(cr?.left ?? 0), fx1 = 1 - CGFloat(cr?.right ?? 0)
        let fy0 = CGFloat(cr?.top ?? 0), fy1 = 1 - CGFloat(cr?.bottom ?? 0)
        guard fx1 - fx0 > 0.001, fy1 - fy0 > 0.001, box.width > 0, box.height > 0 else { return }
        // The whole picture's rectangle, so that the crop window lands on the box.
        let sx = box.width / (fx1 - fx0), sy = box.height / (fy1 - fy0)
        let whole = CGRect(x: box.minX - fx0 * sx, y: box.minY - fy0 * sy, width: sx, height: sy)
        ctx.saveGState()
        ctx.clip(to: box)
        if s.geom != "rect" {
            let o = slideShapeOutline(name: s.geom, w: Float(box.width), h: Float(box.height), adj: s.adj)
            if !o.open {
                let clip = CGMutablePath()
                for part in o.paths where part.fill {
                    clip.addPath(path(part.cmds), transform: CGAffineTransform(translationX: box.minX, y: box.minY))
                }
                if !clip.isEmpty {
                    ctx.addPath(clip)
                    ctx.clip()
                }
            }
        }
        ctx.setAlpha(CGFloat(min(max(s.opacity, 0), 1)))
        // The context is flipped; a CGImage draws upside down in it unless it is flipped back.
        ctx.translateBy(x: whole.minX, y: whole.maxY)
        ctx.scaleBy(x: s.flipH ? -1 : 1, y: s.flipV ? 1 : -1)
        let dst = CGRect(x: s.flipH ? -whole.width : 0, y: s.flipV ? -whole.height : 0, width: whole.width, height: whole.height)
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: dst)
        ctx.restoreGState()
    }

    // MARK: Text

    static func fontName(_ name: String?) -> String { name ?? "Calibri" }

    static func drawText(_ s: DeckShape, _ box: CGRect, _ k: CGFloat, dark: Bool) {
        let ins = s.insets.count == 4 ? s.insets.map { CGFloat($0) } : [7.2, 3.6, 7.2, 3.6]
        let inner = CGRect(x: box.minX + ins[0] * k, y: box.minY + ins[1] * k,
                           width: max(4, box.width - (ins[0] + ins[2]) * k), height: max(1, box.height - (ins[1] + ins[3]) * k))
        let shrink = s.textFit == -1 || s.textFit == 1
        var scale: CGFloat = 1
        var text = NSAttributedString()
        var height: CGFloat = 0
        for _ in 0..<10 {
            text = attributed(s, k: k * scale, dark: dark)
            let fitWidth = s.wrap ? inner.width : 10_000
            height = text.boundingRect(with: CGSize(width: fitWidth, height: 100_000), options: [.usesLineFragmentOrigin]).height
            if !shrink || height <= inner.height { break }
            scale *= 0.9
        }
        let anchor = s.anchor >= 0 ? s.anchor : (s.center ? 1 : 0)
        var y = inner.minY
        if anchor == 1 { y = inner.minY + (inner.height - height) / 2 }
        if anchor == 2 { y = inner.maxY - height }
        var rect = CGRect(x: inner.minX, y: y, width: inner.width, height: max(height, 1))
        if !s.wrap {
            rect = rect.insetBy(dx: -2_000, dy: 0)
        }
        text.draw(with: rect, options: [.usesLineFragmentOrigin])
    }

    static func attributed(_ s: DeckShape, k: CGFloat, dark: Bool) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for (i, line) in s.lines.enumerated() {
            let size = max(2, CGFloat(line.sizePt) * k)
            let font = DocText.font(family: fontName(line.font), size: size, bold: line.bold, italic: line.italic)
            let color = line.color.map { Argb.color($0, keepAlpha: true) } ?? (dark ? NSColor.white : NSColor(white: 0.07, alpha: 1))
            let style = NSMutableParagraphStyle()
            let align = line.align >= 0 ? line.align : (s.center ? 1 : 0)
            style.alignment = align == 1 ? .center : align == 2 ? .right : align == 3 ? .justified : .left
            let indent = CGFloat(line.level) * 27 * k + (line.bullet ? size * 1.1 : 0)
            style.headIndent = indent
            style.firstLineHeadIndent = line.bullet ? indent - size * 1.1 : indent
            if line.bullet { style.tabStops = [NSTextTab(textAlignment: .left, location: indent)] }
            style.lineHeightMultiple = 0.95 * CGFloat(line.spacing > 0 ? line.spacing : 1)
            let next = i + 1 < s.lines.count ? s.lines[i + 1] : nil
            if line.spaceAfter < 0 && (next == nil || next!.spaceBefore < 0) {
                style.paragraphSpacing = size * 0.3
            } else {
                style.paragraphSpacing = (CGFloat(max(0, line.spaceAfter)) + CGFloat(max(0, next?.spaceBefore ?? 0))) * k
            }
            if s.wrap == false { style.lineBreakMode = .byClipping }
            var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
            if line.underline { attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            var text = line.prefix + line.text
            if line.bullet { text = (line.bulletChar.isEmpty ? "•" : line.bulletChar) + "\t" + text }
            out.append(NSAttributedString(string: text, attributes: attrs))
            if i < s.lines.count - 1 { out.append(NSAttributedString(string: "\n", attributes: attrs)) }
        }
        return out
    }

    // MARK: Tables and charts

    static func drawTable(_ ctx: CGContext, _ t: DeckTable, _ box: CGRect, _ k: CGFloat, line: NSColor, dark: Bool) {
        let rows = t.rows
        guard !rows.isEmpty else { return }
        let cols = max(1, rows.map(\.count).max() ?? 1)
        let cw = box.width / CGFloat(cols), rh = box.height / CGFloat(rows.count)
        if t.fills.isEmpty {
            ctx.setFillColor((dark ? NSColor(white: 1, alpha: 0.2) : NSColor(white: 0, alpha: 0.08)).cgColor)
            ctx.fill(CGRect(x: box.minX, y: box.minY, width: box.width, height: rh))
        }
        let size = min(rh * 0.45, 18 * k)
        for (r, cells) in rows.enumerated() {
            for (c, value) in cells.enumerated() {
                let cell = CGRect(x: box.minX + CGFloat(c) * cw, y: box.minY + CGFloat(r) * rh, width: cw, height: rh)
                var onDark = dark
                if t.fills.indices.contains(r), t.fills[r].indices.contains(c), let f = t.fills[r][c] {
                    let fill = Argb.color(f, keepAlpha: true)
                    ctx.setFillColor(fill.cgColor)
                    ctx.fill(cell)
                    onDark = luminance(fill) < 0.55
                }
                let font = r == 0 ? NSFont.boldSystemFont(ofSize: max(2, size)) : NSFont.systemFont(ofSize: max(2, size))
                let style = NSMutableParagraphStyle()
                style.lineBreakMode = .byTruncatingTail
                let text = NSAttributedString(string: value.replacingOccurrences(of: "\n", with: " "), attributes: [
                    .font: font, .foregroundColor: onDark ? NSColor.white : NSColor(white: 0.07, alpha: 1), .paragraphStyle: style,
                ])
                let textH = font.ascender - font.descender
                text.draw(with: CGRect(x: cell.minX + 5 * k, y: cell.midY - textH / 2, width: max(1, cw - 10 * k), height: textH + 2),
                          options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            }
        }
        ctx.setStrokeColor(line.cgColor)
        ctx.setLineWidth(max(k, 1))
        for r in 0...rows.count {
            ctx.move(to: CGPoint(x: box.minX, y: box.minY + CGFloat(r) * rh))
            ctx.addLine(to: CGPoint(x: box.maxX, y: box.minY + CGFloat(r) * rh))
        }
        for c in 0...cols {
            ctx.move(to: CGPoint(x: box.minX + CGFloat(c) * cw, y: box.minY))
            ctx.addLine(to: CGPoint(x: box.minX + CGFloat(c) * cw, y: box.maxY))
        }
        ctx.strokePath()
    }

    static let chartColors: [Int32] = [Int32(bitPattern: 0xFF4472C4), Int32(bitPattern: 0xFFED7D31), Int32(bitPattern: 0xFFA5A5A5),
                                       Int32(bitPattern: 0xFFFFC000), Int32(bitPattern: 0xFF5B9BD5), Int32(bitPattern: 0xFF70AD47)]

    /// A clustered column chart of the chart's series (the Android renderer's simple form).
    static func drawChart(_ ctx: CGContext, _ chart: DeckChart, _ box: CGRect, _ k: CGFloat, dark: Bool) {
        let values = chart.series.flatMap(\.values)
        guard !values.isEmpty, !chart.categories.isEmpty else { return }
        let maxV = max(values.max() ?? 1, 0), minV = min(values.min() ?? 0, 0)
        let range = max(maxV - minV, 1e-9)
        let plot = box.insetBy(dx: box.width * 0.08, dy: box.height * 0.12)
        let zeroY = plot.maxY - CGFloat((0 - minV) / range) * plot.height
        let groupW = plot.width / CGFloat(chart.categories.count)
        let n = max(1, chart.series.count)
        let barW = groupW * 0.7 / CGFloat(n)
        for (si, series) in chart.series.enumerated() {
            ctx.setFillColor(Argb.color(chartColors[si % chartColors.count], keepAlpha: true).cgColor)
            for (ci, v) in series.values.enumerated() where ci < chart.categories.count {
                let x = plot.minX + CGFloat(ci) * groupW + groupW * 0.15 + CGFloat(si) * barW
                let y = plot.maxY - CGFloat((v - minV) / range) * plot.height
                ctx.fill(CGRect(x: x, y: min(y, zeroY), width: barW, height: abs(zeroY - y)))
            }
        }
        ctx.setStrokeColor((dark ? NSColor(white: 0.85, alpha: 1) : NSColor(white: 0.4, alpha: 1)).cgColor)
        ctx.setLineWidth(max(k * 0.75, 0.5))
        ctx.move(to: CGPoint(x: plot.minX, y: zeroY))
        ctx.addLine(to: CGPoint(x: plot.maxX, y: zeroY))
        ctx.strokePath()
        if !chart.title.isEmpty {
            let font = NSFont.systemFont(ofSize: max(2, 14 * k), weight: .semibold)
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            NSAttributedString(string: chart.title, attributes: [.font: font, .paragraphStyle: style,
                                                                 .foregroundColor: dark ? NSColor.white : NSColor(white: 0.1, alpha: 1)])
                .draw(with: CGRect(x: box.minX, y: box.minY, width: box.width, height: box.height * 0.12), options: [.usesLineFragmentOrigin])
        }
    }
}
