import AppKit

/// Colours cross the core as ARGB integers (0xAARRGGBB in an Int32).
public enum Argb {
    /// The colour of an ARGB value. In document text a value with no alpha byte (0x00RRGGBB) is taken as opaque;
    /// `keepAlpha` keeps the alpha as it is (slide fills can be see-through).
    public static func color(_ argb: Int32, keepAlpha: Bool = false) -> NSColor {
        let v = UInt32(bitPattern: argb)
        var a = CGFloat((v >> 24) & 0xFF) / 255
        if a == 0 && !keepAlpha { a = 1 }
        let r = CGFloat((v >> 16) & 0xFF) / 255
        let g = CGFloat((v >> 8) & 0xFF) / 255
        let b = CGFloat(v & 0xFF) / 255
        return NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    /// The ARGB value of a colour (sRGB).
    public static func value(_ color: NSColor) -> Int32 {
        let c = color.usingColorSpace(.sRGB) ?? .black
        let a = UInt32((c.alphaComponent * 255).rounded()) & 0xFF
        let r = UInt32((c.redComponent * 255).rounded()) & 0xFF
        let g = UInt32((c.greenComponent * 255).rounded()) & 0xFF
        let b = UInt32((c.blueComponent * 255).rounded()) & 0xFF
        return Int32(bitPattern: (a << 24) | (r << 16) | (g << 8) | b)
    }
}
