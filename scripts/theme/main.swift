// Generates the BootStick boot-menu theme: the PNGs, the Inter bitmap font (.pf2) and, optionally, a preview image.
//
//   make theme       (scripts/make-theme.sh) compiles and runs this, writing Resources/theme/
//
// usage: theme <outdir> <fontsdir> [--preview <png> --unifont <unicode.pf2 of Ventoy's GRUB>]
//
// The layout numbers here (menu position and size, item height and spacing, icon size) must agree with the
// theme.txt that Sources/Core/BootTheme.swift writes: the background has the logo, the waves and the info bar painted
// in the places where that theme.txt puts the menu. Fonts: Inter and Montserrat, SIL Open Font License (see
// assets/theme/fonts/).
import AppKit
import CoreText

let W = 1920, H = 1080
let out = CommandLine.arguments[1]
let fontsDir = CommandLine.arguments[2]
func option(_ name: String) -> String? {
    guard let i = CommandLine.arguments.firstIndex(of: name), i + 1 < CommandLine.arguments.count else { return nil }
    return CommandLine.arguments[i + 1]
}
let fm = FileManager.default
try? fm.createDirectory(atPath: out + "/icons", withIntermediateDirectories: true)
try? fm.createDirectory(atPath: out + "/fonts", withIntermediateDirectories: true)

// MARK: helpers
func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func ctx(_ w: Int, _ h: Int) -> CGContext {
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1)
    return c
}
func writePNG(_ img: CGImage, _ path: String) {
    try! NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
func png(_ c: CGContext, _ name: String) { writePNG(c.makeImage()!, "\(out)/\(name)") }
/// A PNG with no alpha channel (a quarter smaller for a full-screen background).
func pngOpaque(_ c: CGContext, _ name: String) { pngOpaqueTo(c, "\(out)/\(name)") }
func pngOpaqueTo(_ c: CGContext, _ path: String) {
    let o = CGContext(
        data: nil, width: c.width, height: c.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    o.draw(c.makeImage()!, in: CGRect(x: 0, y: 0, width: c.width, height: c.height))
    writePNG(o.makeImage()!, path)
}
func grad(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: stops.map { $0.1 } as CFArray, locations: stops.map { $0.0 })!
}
func rr(_ r: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil) }

func drawImage(_ c: CGContext, _ img: CGImage, in r: CGRect) {
    c.saveGState(); c.translateBy(x: r.minX, y: r.maxY); c.scaleBy(x: 1, y: -1)
    c.draw(img, in: CGRect(x: 0, y: 0, width: r.width, height: r.height)); c.restoreGState()
}

// MARK: fonts
for f in ["Inter", "Montserrat"] {
    CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: "\(fontsDir)/\(f).ttf") as CFURL, .process, nil)
}
func variable(_ family: String, weight: Int, size: CGFloat) -> CTFont {
    let base = CTFontCreateWithName(family as CFString, size, nil)
    let desc = CTFontDescriptorCreateCopyWithVariation(CTFontCopyFontDescriptor(base), 2003265652 as CFNumber, CGFloat(weight))
    return CTFontCreatePrewrittenWithDescriptor(desc, size)
}
func CTFontCreatePrewrittenWithDescriptor(_ d: CTFontDescriptor, _ s: CGFloat) -> CTFont { CTFontCreateWithFontDescriptor(d, s, nil) }

func text(_ c: CGContext, _ s: String, at p: CGPoint, font: CTFont, color: CGColor, align: NSTextAlignment = .left, kern: CGFloat = 0) {
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(cgColor: color)!, .kern: kern]
    let str = NSAttributedString(string: s, attributes: attrs)
    let line = CTLineCreateWithAttributedString(str)
    let width = CTLineGetTypographicBounds(line, nil, nil, nil)
    var x = p.x
    if align == .center { x -= CGFloat(width) / 2 } else if align == .right { x -= CGFloat(width) }
    c.saveGState()
    c.translateBy(x: x, y: p.y); c.scaleBy(x: 1, y: -1)  // p.y is the baseline
    c.textPosition = .zero
    CTLineDraw(line, c)
    c.restoreGState()
}
func textWidth(_ s: String, font: CTFont, kern: CGFloat = 0) -> CGFloat {
    let str = NSAttributedString(string: s, attributes: [.font: font, .kern: kern])
    return CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(str), nil, nil, nil))
}

// MARK: PF2 writer / reader (GRUB's bitmap font)
struct PF2Glyph { var w: Int, h: Int, x: Int, y: Int, adv: Int, bits: [UInt8] }
struct PF2 { var name: String, size: Int, asc: Int, desc: Int, glyphs: [UInt32: PF2Glyph] }

func buildPF2(family: String, weight: Int, label: String, size: Int, threshold: CGFloat) -> PF2 {
    let font = variable(family, weight: weight, size: CGFloat(size))
    var glyphs: [UInt32: PF2Glyph] = [:]
    let ranges: [ClosedRange<UInt32>] = [0x20...0x7E, 0xA0...0x17F, 0x2013...0x2014, 0x2018...0x201D, 0x2022...0x2022, 0x2026...0x2026, 0x20AC...0x20AC]
    for range in ranges {
        for cp in range {
            guard let scalar = Unicode.Scalar(cp) else { continue }
            var chars = Array(String(scalar).utf16)
            var gl = [CGGlyph](repeating: 0, count: chars.count)
            guard CTFontGetGlyphsForCharacters(font, &chars, &gl, chars.count), gl[0] != 0 else { continue }
            var adv = CGSize.zero
            CTFontGetAdvancesForGlyphs(font, .horizontal, &gl, &adv, 1)
            guard let path = CTFontCreatePathForGlyph(font, gl[0], nil) else {
                glyphs[cp] = PF2Glyph(w: 0, h: 0, x: 0, y: 0, adv: Int(adv.width.rounded()), bits: []); continue
            }
            let b = path.boundingBoxOfPath
            if b.isEmpty { glyphs[cp] = PF2Glyph(w: 0, h: 0, x: 0, y: 0, adv: Int(adv.width.rounded()), bits: []); continue }
            let x0 = Int(floor(b.minX)), y0 = Int(floor(b.minY))
            let w = Int(ceil(b.maxX)) - x0, h = Int(ceil(b.maxY)) - y0
            // render at 4x vertically/horizontally for a better coverage estimate, then threshold per pixel
            let S = 4
            let g = CGContext(data: nil, width: w * S, height: h * S, bitsPerComponent: 8, bytesPerRow: w * S, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            g.scaleBy(x: CGFloat(S), y: CGFloat(S)); g.translateBy(x: CGFloat(-x0), y: CGFloat(-y0))
            g.setFillColor(gray: 1, alpha: 1); g.addPath(path); g.fillPath()
            let px = g.data!.assumingMemoryBound(to: UInt8.self)
            var bits = [UInt8](repeating: 0, count: (w * h + 7) / 8)
            for row in 0..<h {  // row 0 = top; CG gray bitmap row 0 is the top of the data too
                for col in 0..<w {
                    var sum = 0
                    for dy in 0..<S { for dx in 0..<S { sum += Int(px[(row * S + dy) * (w * S) + col * S + dx]) } }
                    if CGFloat(sum) / CGFloat(S * S * 255) >= threshold {
                        let i = row * w + col
                        bits[i / 8] |= UInt8(0x80 >> (i % 8))
                    }
                }
            }
            glyphs[cp] = PF2Glyph(w: w, h: h, x: x0, y: y0, adv: Int(adv.width.rounded()), bits: bits)
        }
    }
    return PF2(name: label, size: size, asc: Int(CTFontGetAscent(font).rounded()), desc: Int(CTFontGetDescent(font).rounded()), glyphs: glyphs)
}
func u16(_ v: Int) -> [UInt8] { [UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)] }
func u32(_ v: UInt32) -> [UInt8] { [UInt8(v >> 24), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)] }
func section(_ tag: String, _ body: [UInt8]) -> [UInt8] { Array(tag.utf8) + u32(UInt32(body.count)) + body }
func encode(_ f: PF2, family: String, bold: Bool) -> Data {
    var head: [UInt8] = []
    head += section("FILE", Array("PFF2".utf8))
    head += section("NAME", Array(f.name.utf8) + [0])
    head += section("FAMI", Array(family.utf8) + [0])
    head += section("WEIG", Array((bold ? "bold" : "normal").utf8) + [0])
    head += section("SLAN", Array("normal".utf8) + [0])
    head += section("PTSZ", u16(f.size))
    head += section("MAXW", u16(f.glyphs.values.map { $0.w }.max() ?? 0))
    head += section("MAXH", u16(f.glyphs.values.map { $0.h }.max() ?? 0))
    head += section("ASCE", u16(f.asc))
    head += section("DESC", u16(f.desc))
    let keys = f.glyphs.keys.sorted()
    let chixLen = keys.count * 9
    let dataStart = head.count + 8 + chixLen + 8
    var chix: [UInt8] = [], data: [UInt8] = []
    for k in keys {
        let g = f.glyphs[k]!
        chix += u32(k) + [0] + u32(UInt32(dataStart + data.count))
        data += u16(g.w) + u16(g.h) + u16(g.x & 0xFFFF) + u16(g.y & 0xFFFF) + u16(g.adv) + g.bits
    }
    var all = head
    all += Array("CHIX".utf8) + u32(UInt32(chixLen)) + chix
    all += Array("DATA".utf8) + u32(0xFFFF_FFFF) + data
    return Data(all)
}
func decodePF2(_ d: Data) -> PF2 {
    let b = [UInt8](d)
    func be32(_ o: Int) -> Int { Int(b[o]) << 24 | Int(b[o + 1]) << 16 | Int(b[o + 2]) << 8 | Int(b[o + 3]) }
    func be16(_ o: Int) -> Int { Int(b[o]) << 8 | Int(b[o + 1]) }
    func s16(_ o: Int) -> Int { let v = be16(o); return v >= 0x8000 ? v - 0x10000 : v }
    var name = "", size = 0, asc = 0, desc = 0
    var o = 0
    var glyphs: [UInt32: PF2Glyph] = [:]
    while o + 8 <= b.count {
        let tag = String(bytes: b[o..<o + 4], encoding: .ascii)!, len = be32(o + 4)
        if tag == "NAME" { name = String(bytes: b[o + 8..<o + 8 + len - 1], encoding: .utf8)! }
        if tag == "PTSZ" { size = be16(o + 8) }
        if tag == "ASCE" { asc = be16(o + 8) }
        if tag == "DESC" { desc = be16(o + 8) }
        if tag == "CHIX" {
            for k in 0..<len / 9 {
                let e = o + 8 + k * 9
                let cp = UInt32(be32(e)), off = be32(e + 5)
                let w = be16(off), h = be16(off + 2)
                glyphs[cp] = PF2Glyph(w: w, h: h, x: s16(off + 4), y: s16(off + 6), adv: be16(off + 8), bits: Array(b[off + 10..<off + 10 + (w * h + 7) / 8]))
            }
        }
        if tag == "DATA" { break }
        o += 8 + len
    }
    return PF2(name: name, size: size, asc: asc, desc: desc, glyphs: glyphs)
}
func drawBitmapText(_ c: CGContext, _ s: String, font: PF2, x: CGFloat, baseline: CGFloat, color: CGColor) {
    c.setFillColor(color)
    var pen = Int(x)
    for scalar in s.unicodeScalars {
        guard let g = font.glyphs[scalar.value] else { pen += font.size / 2; continue }
        for row in 0..<g.h {
            for col in 0..<g.w {
                let i = row * g.w + col
                if g.bits[i / 8] & UInt8(0x80 >> (i % 8)) != 0 {
                    // glyph y is the offset of the bottom row above the baseline
                    c.fill(CGRect(x: pen + g.x + col, y: Int(baseline) - (g.y + g.h) + row, width: 1, height: 1))
                }
            }
        }
        pen += g.adv
    }
}
func bitmapWidth(_ s: String, font: PF2) -> Int { s.unicodeScalars.reduce(0) { $0 + (font.glyphs[$1.value]?.adv ?? font.size / 2) } }

// MARK: palette
let blue: UInt32 = 0x3B82F6, violet: UInt32 = 0xA855F7, cyan: UInt32 = 0x38BDF8, magenta: UInt32 = 0xD946EF

// MARK: background
func wave(_ c: CGContext, _ build: (CGMutablePath) -> Void, fill: [(CGFloat, CGColor)], from: CGPoint, to: CGPoint, edge: CGColor, glow: CGColor) {
    let p = CGMutablePath(); build(p)
    c.saveGState(); c.addPath(p); c.clip()
    c.drawLinearGradient(grad(fill), start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.restoreGState()
    c.saveGState()
    c.setShadow(offset: .zero, blur: 28, color: glow)
    c.addPath(p); c.setStrokeColor(edge); c.setLineWidth(2.5); c.strokePath()
    c.restoreGState()
}
func drawUSB(_ c: CGContext, center: CGPoint, scale s: CGFloat, angle: CGFloat) {
    c.saveGState()
    c.translateBy(x: center.x, y: center.y); c.rotate(by: angle); c.scaleBy(x: s, y: s)
    c.setShadow(offset: CGSize(width: 0, height: 10), blur: 30, color: rgb(0x1F78E0, 0.6))
    // connector
    let plug = CGRect(x: 58, y: -20, width: 56, height: 40)
    c.addPath(rr(plug, 5)); c.setFillColor(rgb(0xDDE6F5)); c.fillPath()
    c.setShadow(offset: .zero, blur: 0, color: nil)
    c.setFillColor(rgb(0x2A3358)); c.fill(CGRect(x: 90, y: -11, width: 14, height: 8)); c.fill(CGRect(x: 90, y: 3, width: 14, height: 8))
    // body
    let body = rr(CGRect(x: -80, y: -34, width: 150, height: 68), 26)
    c.saveGState(); c.addPath(body); c.clip()
    c.drawLinearGradient(grad([(0, rgb(0x7DE3FF)), (0.5, rgb(0x3B9BF0)), (1, rgb(0x1F5FE0))]), start: CGPoint(x: -80, y: -34), end: CGPoint(x: 70, y: 34), options: [])
    c.drawLinearGradient(grad([(0, rgb(0xFFFFFF, 0.45)), (0.5, rgb(0xFFFFFF, 0))]), start: CGPoint(x: 0, y: -34), end: CGPoint(x: 0, y: 4), options: [])
    c.restoreGState()
    // lanyard hole
    c.setFillColor(rgb(0x1B1F45)); c.fillEllipse(in: CGRect(x: -64, y: -9, width: 18, height: 18))
    c.restoreGState()
}
func drawBackground(into c: CGContext) {
    c.drawLinearGradient(grad([(0, rgb(0x03050F)), (0.55, rgb(0x070B24)), (1, rgb(0x050615))]), start: .zero, end: CGPoint(x: 0, y: H), options: [])
    // soft colour pools
    c.drawRadialGradient(grad([(0, rgb(0x1F5FE0, 0.30)), (1, rgb(0x1F5FE0, 0))]), startCenter: CGPoint(x: 260, y: 120), startRadius: 0, endCenter: CGPoint(x: 260, y: 120), endRadius: 560, options: [])
    c.drawRadialGradient(grad([(0, rgb(0x22B8E6, 0.22)), (1, rgb(0x22B8E6, 0))]), startCenter: CGPoint(x: 1750, y: 1000), startRadius: 0, endCenter: CGPoint(x: 1750, y: 1000), endRadius: 700, options: [])
    // left swoosh (two ribbons)
    wave(c, { p in
        p.move(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: 430, y: 0))
        p.addCurve(to: CGPoint(x: 0, y: 410), control1: CGPoint(x: 330, y: 170), control2: CGPoint(x: 130, y: 330)); p.closeSubpath()
    }, fill: [(0, rgb(0x1E3A8A, 0.85)), (1, rgb(0x2563EB, 0.06))], from: CGPoint(x: 0, y: 0), to: CGPoint(x: 300, y: 330), edge: rgb(0x60A5FA, 1), glow: rgb(0x3B82F6, 1))
    wave(c, { p in
        p.move(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: 250, y: 0))
        p.addCurve(to: CGPoint(x: 0, y: 250), control1: CGPoint(x: 190, y: 110), control2: CGPoint(x: 80, y: 200)); p.closeSubpath()
    }, fill: [(0, rgb(0x1D4ED8, 0.7)), (1, rgb(0x3B82F6, 0.05))], from: CGPoint(x: 0, y: 0), to: CGPoint(x: 200, y: 200), edge: rgb(0x93C5FD, 0.9), glow: rgb(0x60A5FA, 1))
    // right flank
    wave(c, { p in
        p.move(to: CGPoint(x: W, y: 470)); p.addCurve(to: CGPoint(x: 1560, y: 1080), control1: CGPoint(x: 1900, y: 720), control2: CGPoint(x: 1740, y: 920))
        p.addLine(to: CGPoint(x: W, y: 1080)); p.closeSubpath()
    }, fill: [(0, rgb(0x1239A8, 0.08)), (1, rgb(0x22B8E6, 0.65))], from: CGPoint(x: 1700, y: 520), to: CGPoint(x: 1820, y: 1060), edge: rgb(0x7DE3FF, 1), glow: rgb(0x38BDF8, 1))
    wave(c, { p in
        p.move(to: CGPoint(x: W, y: 640)); p.addCurve(to: CGPoint(x: 1700, y: 1080), control1: CGPoint(x: 1900, y: 800), control2: CGPoint(x: 1800, y: 960))
        p.addLine(to: CGPoint(x: W, y: 1080)); p.closeSubpath()
    }, fill: [(0, rgb(0x1F5FE0, 0.05)), (1, rgb(0x52D4F5, 0.5))], from: CGPoint(x: 1800, y: 640), to: CGPoint(x: 1880, y: 1060), edge: rgb(0xA5F3FC, 0.9), glow: rgb(0x22D3EE, 1))
    // bottom ridges
    wave(c, { p in
        p.move(to: CGPoint(x: 0, y: H)); p.addLine(to: CGPoint(x: 0, y: 880))
        p.addCurve(to: CGPoint(x: 760, y: 1000), control1: CGPoint(x: 220, y: 820), control2: CGPoint(x: 460, y: 1040))
        p.addCurve(to: CGPoint(x: 1500, y: 930), control1: CGPoint(x: 1000, y: 980), control2: CGPoint(x: 1250, y: 880))
        p.addCurve(to: CGPoint(x: W, y: 960), control1: CGPoint(x: 1700, y: 970), control2: CGPoint(x: 1820, y: 940))
        p.addLine(to: CGPoint(x: W, y: H)); p.closeSubpath()
    }, fill: [(0, rgb(0x1239A8, 0.6)), (0.55, rgb(0x1F5FE0, 0.5)), (1, rgb(0x22B8E6, 0.55))], from: CGPoint(x: 0, y: 0), to: CGPoint(x: W, y: 0), edge: rgb(0x9BE7FF, 1), glow: rgb(0x3B82F6, 1))
    wave(c, { p in
        p.move(to: CGPoint(x: 0, y: H)); p.addLine(to: CGPoint(x: 0, y: 990))
        p.addCurve(to: CGPoint(x: 900, y: 1040), control1: CGPoint(x: 300, y: 950), control2: CGPoint(x: 600, y: 1060))
        p.addCurve(to: CGPoint(x: W, y: 1000), control1: CGPoint(x: 1300, y: 1020), control2: CGPoint(x: 1700, y: 1050))
        p.addLine(to: CGPoint(x: W, y: H)); p.closeSubpath()
    }, fill: [(0, rgb(0x050B2B, 0.95)), (1, rgb(0x0A0620, 0.95))], from: CGPoint(x: 0, y: 900), to: CGPoint(x: 0, y: 1080), edge: rgb(0x60A5FA, 0.45), glow: rgb(0x3B82F6, 0.5))
    // vignette
    c.drawRadialGradient(grad([(0, rgb(0, 0)), (1, rgb(0, 0.5))]), startCenter: CGPoint(x: 960, y: 520), startRadius: 600, endCenter: CGPoint(x: 960, y: 520), endRadius: 1300, options: [.drawsAfterEndLocation])

    // the line where Ventoy's "menu_tip" shows the selected image's facts (x64 · ISO · size · date)
    let bar = CGRect(x: MENU_LEFT, y: MENU_TOP + CGFloat(VISIBLE) * (CGFloat(ITEM_H) + ITEM_GAP) + 10, width: MENU_W - 28, height: 56)
    c.addPath(rr(bar, 28)); c.setFillColor(rgb(0x0B1030, 0.82)); c.fillPath()
    c.addPath(rr(bar.insetBy(dx: 0.5, dy: 0.5), 28)); c.setStrokeColor(rgb(0x52D4F5, 0.35)); c.setLineWidth(1); c.strokePath()

    // header: usb + wordmark (Montserrat ExtraBold) + tagline
    let wm = variable("Montserrat", weight: 800, size: 104)
    let wBoot = textWidth("Boot", font: wm, kern: -2), wStick = textWidth("Stick", font: wm, kern: -2)
    let iconW: CGFloat = 150
    let total = iconW + 24 + wBoot + wStick
    let left = (CGFloat(W) - total) / 2
    drawUSB(c, center: CGPoint(x: left + 60, y: 96), scale: 0.78, angle: -0.62)
    let base: CGFloat = 128
    let tx = left + iconW + 24
    text(c, "Boot", at: CGPoint(x: tx, y: base), font: wm, color: rgb(0xFFFFFF), kern: -2)
    // gradient "Stick"
    let mask = ctx(W, H)
    text(mask, "Stick", at: CGPoint(x: tx + wBoot, y: base), font: wm, color: rgb(0xFFFFFF), kern: -2)
    c.saveGState()
    c.translateBy(x: 0, y: CGFloat(H)); c.scaleBy(x: 1, y: -1)
    c.clip(to: CGRect(x: 0, y: 0, width: W, height: H), mask: mask.makeImage()!)
    c.drawLinearGradient(grad([(0, rgb(0x52D4F5)), (1, rgb(0x2F7BFF))]), start: CGPoint(x: tx + wBoot, y: 0), end: CGPoint(x: tx + wBoot + wStick, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.restoreGState()
    text(c, "M U L T I - B O O T   U S B   ·   B A S E D   O N   V E N T O Y", at: CGPoint(x: 960, y: 180), font: variable("Inter", weight: 500, size: 21), color: rgb(0xB9C3E6), align: .center, kern: 3)
}

// MARK: slicing helper (9-slice with fixed-size corners)
func writeSlices(prefix: String, folder: String = "", left: Int, right: Int, top: Int, bottom: Int, midW: Int, midH: Int, draw: (CGContext, CGRect) -> Void) {
    let w = left + midW + right, h = top + midH + bottom
    let c = ctx(w, h); draw(c, CGRect(x: 0, y: 0, width: w, height: h))
    let img = c.makeImage()!
    let xs = [0, left, left + midW], ws = [left, midW, right]
    let ys = [0, top, top + midH], hs = [top, midH, bottom]
    let names = [["nw", "n", "ne"], ["w", "c", "e"], ["sw", "s", "se"]]
    for r in 0..<3 { for col in 0..<3 {
        writePNG(img.cropping(to: CGRect(x: xs[col], y: ys[r], width: ws[col], height: hs[r]))!, "\(out)/\(folder)\(prefix)_\(names[r][col]).png")
    } }
}

// Layout shared with Sources/Core/BootTheme.swift (theme.txt): the menu is 18% / 23% / 64% wide of a 1920x1080 screen.
let ITEM_H = 80
let ITEM_GAP: CGFloat = 4
let VISIBLE = 7
let MENU_LEFT = 0.18 * CGFloat(W), MENU_W = 0.64 * CGFloat(W), MENU_TOP = 0.23 * CGFloat(H)
func drawCard(_ c: CGContext, _ r: CGRect) {
    let r = r.insetBy(dx: 5, dy: 5)
    let p = rr(r.insetBy(dx: 0.5, dy: 0.5), 15)
    c.addPath(p); c.setFillColor(rgb(0x0D1233, 0.78)); c.fillPath()
    c.saveGState(); c.addPath(p); c.clip()
    c.drawLinearGradient(grad([(0, rgb(0xFFFFFF, 0.07)), (0.5, rgb(0xFFFFFF, 0))]), start: CGPoint(x: 0, y: r.minY), end: CGPoint(x: 0, y: r.midY), options: [])
    c.restoreGState()
    c.addPath(p); c.setStrokeColor(rgb(0x8EA2FF, 0.20)); c.setLineWidth(1); c.strokePath()
}
func drawSelected(_ c: CGContext, _ r: CGRect) {
    // outer glow
    let inner = r.insetBy(dx: 5, dy: 5)
    let p = rr(inner, 15)
    c.saveGState(); c.setShadow(offset: .zero, blur: 12, color: rgb(0x38BDF8, 0.95))
    c.addPath(p); c.setFillColor(rgb(0x0E2A7A)); c.fillPath(); c.restoreGState()
    c.saveGState(); c.addPath(p); c.clip()
    c.drawLinearGradient(grad([(0, rgb(0x1239A8, 0.96)), (0.55, rgb(0x1A56D0, 0.96)), (1, rgb(0x1F78E0, 0.96))]), start: CGPoint(x: r.minX, y: 0), end: CGPoint(x: r.maxX, y: 0), options: [])
    c.drawLinearGradient(grad([(0, rgb(0xFFFFFF, 0.16)), (0.5, rgb(0xFFFFFF, 0))]), start: CGPoint(x: 0, y: inner.minY), end: CGPoint(x: 0, y: inner.midY), options: [])
    c.restoreGState()
    c.addPath(p); c.setLineWidth(2)
    c.saveGState(); c.replacePathWithStrokedPath(); c.clip()
    c.drawLinearGradient(grad([(0, rgb(0x9BE7FF)), (0.6, rgb(0x52D4F5)), (1, rgb(0x7DB6FF))]), start: CGPoint(x: r.minX, y: 0), end: CGPoint(x: r.maxX, y: 0), options: [])
    c.restoreGState()
    // arrow (play triangle) near the right end
    let ax = r.maxX - 44, ay = r.midY
    c.setFillColor(rgb(0xFFFFFF))
    c.move(to: CGPoint(x: ax, y: ay - 11)); c.addLine(to: CGPoint(x: ax + 18, y: ay)); c.addLine(to: CGPoint(x: ax, y: ay + 11)); c.closePath(); c.fillPath()
}
func drawSlider(_ c: CGContext, _ r: CGRect) {
    c.addPath(rr(r, r.width / 2)); c.setFillColor(rgb(0x6FC8FF, 0.9)); c.fillPath()
}
func drawTrack(_ c: CGContext, _ r: CGRect) {
    c.addPath(rr(r, r.width / 2)); c.setFillColor(rgb(0xFFFFFF, 0.10)); c.fillPath()
}
func drawIcon(_ c: CGContext, size: CGFloat, kind: String) {
    let g = grad([(0, rgb(0x7DE3FF)), (0.5, rgb(0x2F8BFF)), (1, rgb(0x1F5FE0))])
    func fillGradient(_ path: CGPath) {
        c.saveGState(); c.addPath(path); c.clip()
        c.drawLinearGradient(g, start: .zero, end: CGPoint(x: size, y: size), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]); c.restoreGState()
    }
    switch kind {
    case "windows":  // four panes
        let s = size * 0.42, gap = size * 0.06, o = (size - 2 * s - gap) / 2
        for (i, j) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
            fillGradient(rr(CGRect(x: o + CGFloat(i) * (s + gap), y: o + CGFloat(j) * (s + gap), width: s, height: s), 4))
        }
    case "linux":  // terminal prompt
        let box = rr(CGRect(x: 2, y: 5, width: size - 4, height: size - 10), 9)
        fillGradient(box)
        c.setStrokeColor(rgb(0x0A1230)); c.setLineWidth(4); c.setLineCap(.round); c.setLineJoin(.round)
        c.move(to: CGPoint(x: size * 0.26, y: size * 0.34)); c.addLine(to: CGPoint(x: size * 0.42, y: size * 0.5)); c.addLine(to: CGPoint(x: size * 0.26, y: size * 0.66)); c.strokePath()
        c.move(to: CGPoint(x: size * 0.52, y: size * 0.68)); c.addLine(to: CGPoint(x: size * 0.74, y: size * 0.68)); c.strokePath()
    case "tools":  // gear
        let cx = size / 2, cy = size / 2
        let path = CGMutablePath()
        for i in 0..<8 {
            let a = CGFloat(i) * .pi / 4
            path.addPath(rr(CGRect(x: -size * 0.07, y: -size * 0.5 + 1, width: size * 0.14, height: size * 0.22), 3), transform: CGAffineTransform(translationX: cx, y: cy).rotated(by: a))
        }
        path.addEllipse(in: CGRect(x: cx - size * 0.33, y: cy - size * 0.33, width: size * 0.66, height: size * 0.66))
        fillGradient(path)
        c.setFillColor(rgb(0x0A1230)); c.fillEllipse(in: CGRect(x: cx - size * 0.14, y: cy - size * 0.14, width: size * 0.28, height: size * 0.28))
    case "folder":
        let body = CGMutablePath()
        body.addPath(rr(CGRect(x: 2, y: size * 0.30, width: size - 4, height: size * 0.58), 8))
        body.addPath(rr(CGRect(x: 2, y: size * 0.16, width: size * 0.42, height: size * 0.28), 6))
        fillGradient(body)
    case "back":  // chevron in a rounded square
        fillGradient(rr(CGRect(x: 2, y: 2, width: size - 4, height: size - 4), 12))
        c.setStrokeColor(rgb(0x0A1230)); c.setLineWidth(5); c.setLineCap(.round); c.setLineJoin(.round)
        c.move(to: CGPoint(x: size * 0.58, y: size * 0.27)); c.addLine(to: CGPoint(x: size * 0.36, y: size * 0.5)); c.addLine(to: CGPoint(x: size * 0.58, y: size * 0.73)); c.strokePath()
    default:  // disc
        let r = CGRect(x: 2, y: 2, width: size - 4, height: size - 4)
        fillGradient(CGPath(ellipseIn: r, transform: nil))
        c.setFillColor(rgb(0x0A1230)); c.fillEllipse(in: CGRect(x: size / 2 - size * 0.17, y: size / 2 - size * 0.17, width: size * 0.34, height: size * 0.34))
        c.setStrokeColor(rgb(0xFFFFFF, 0.55)); c.setLineWidth(2)
        c.addArc(center: CGPoint(x: size / 2, y: size / 2), radius: size * 0.34, startAngle: -2.6, endAngle: -1.6, clockwise: false); c.strokePath()
    }
}

// MARK: footer / pill
struct Key { let cap: String; let label: String }
func drawFooter(_ keys: [Key], width: Int, height: Int) -> CGContext {
    let c = ctx(width, height)
    c.addPath(rr(CGRect(x: 0.5, y: 0.5, width: CGFloat(width) - 1, height: CGFloat(height) - 1), CGFloat(height) / 2)); c.setFillColor(rgb(0x0B1030, 0.82)); c.fillPath()
    c.addPath(rr(CGRect(x: 0.5, y: 0.5, width: CGFloat(width) - 1, height: CGFloat(height) - 1), CGFloat(height) / 2)); c.setStrokeColor(rgb(0x8EA2FF, 0.25)); c.setLineWidth(1); c.strokePath()
    let capFont = variable("Inter", weight: 700, size: 19), lblFont = variable("Inter", weight: 500, size: 21)
    // measure to distribute evenly
    var widths: [CGFloat] = []
    for k in keys { widths.append(max(textWidth(k.cap, font: capFont) + 22, 44) + 12 + textWidth(k.label, font: lblFont)) }
    let gap = (CGFloat(width) - 64 - widths.reduce(0, +)) / CGFloat(keys.count - 1)
    var x: CGFloat = 32
    for (i, k) in keys.enumerated() {
        let capW = max(textWidth(k.cap, font: capFont) + 22, 44)
        let cap = CGRect(x: x, y: CGFloat(height) / 2 - 17, width: capW, height: 34)
        c.addPath(rr(cap, 9)); c.setFillColor(rgb(0xFFFFFF, 0.06)); c.fillPath()
        c.addPath(rr(cap.insetBy(dx: 0.5, dy: 0.5), 9)); c.setStrokeColor(rgb(0xC7D2FF, 0.6)); c.setLineWidth(1.4); c.strokePath()
        text(c, k.cap, at: CGPoint(x: cap.midX, y: cap.midY + 7), font: capFont, color: rgb(0xFFFFFF), align: .center)
        text(c, k.label, at: CGPoint(x: cap.maxX + 12, y: cap.midY + 8), font: lblFont, color: rgb(0xD5DCF5))
        x += widths[i] + gap
    }
    return c
}

// MARK: run
let itemFontPF2 = buildPF2(family: "Inter", weight: 600, label: "Inter SemiBold 26", size: 26, threshold: 0.42)
try! encode(itemFontPF2, family: "Inter", bold: true).write(to: URL(fileURLWithPath: "\(out)/fonts/Inter-SemiBold-26.pf2"))
// what was just written is what the preview draws with
let itemFont = decodePF2(try! Data(contentsOf: URL(fileURLWithPath: "\(out)/fonts/Inter-SemiBold-26.pf2")))

let bg = ctx(W, H); drawBackground(into: bg); pngOpaque(bg, "background.png")
writeSlices(prefix: "item", left: 24, right: 24, top: 24, bottom: 24, midW: 8, midH: ITEM_H - 48, draw: drawCard)
writeSlices(prefix: "select", left: 24, right: 64, top: 24, bottom: 24, midW: 8, midH: ITEM_H - 48, draw: drawSelected)
writeSlices(prefix: "slider", left: 3, right: 3, top: 3, bottom: 3, midW: 2, midH: 2, draw: { c, r in drawSlider(c, r) })
writeSlices(prefix: "track", left: 3, right: 3, top: 3, bottom: 3, midW: 2, midH: 2, draw: { c, r in drawTrack(c, r) })
var icons: [String: CGContext] = [:]
for k in ["iso", "windows", "linux", "tools", "folder", "back"] {
    let c = ctx(48, 48); drawIcon(c, size: 48, kind: k); png(c, "icons/\(k).png"); icons[k] = c
}

// The footer is a separate image per language (Ventoy's own key hints are not translatable, so the theme draws its own).
let footerLabels: [String: [String]] = [
    "en": ["Select", "Boot", "Memdisk", "Power", "Tree view", "Local boot", "Tools", "Ext. menu"],
    "pt": ["Selecionar", "Iniciar", "Memdisk", "Energia", "Árvore", "Boot local", "Ferramentas", "Menu ext."],
    "es": ["Seleccionar", "Iniciar", "Memdisk", "Energía", "Árbol", "Arranque local", "Herramientas", "Menú ext."],
]
let footerCaps = ["↑↓", "Enter", "F1", "F2", "F3", "F4", "F5", "F6"]
let FOOTER_W = 1766, FOOTER_H = 65  // 92% x 6% of the screen
var footers: [String: CGContext] = [:]
for (lang, labels) in footerLabels {
    let f = drawFooter(zip(footerCaps, labels).map { Key(cap: $0, label: $1) }, width: FOOTER_W, height: FOOTER_H)
    png(f, "footer_\(lang).png"); footers[lang] = f
}

// ---------- preview: what GRUB composes (only with --preview) ----------
if let previewPath = option("--preview"), let unifontPath = option("--unifont") {
    let unifont = decodePF2(try! Data(contentsOf: URL(fileURLWithPath: unifontPath)))
    let pv = ctx(W, H); drawBackground(into: pv)
    let sbw: CGFloat = 10
    let isos: [(String, String, String)] = [
        ("Win11_25H2_English_x64.iso", "windows", "x64  ·  ISO  ·  5.42 GB  ·  modified 12/11/2026"),
        ("ubuntu-26.04-desktop-amd64.iso", "linux", ""), ("archlinux-2026.11.01-x86_64.iso", "linux", ""),
        ("debian-13.1.0-amd64-netinst.iso", "linux", ""), ("fedora-workstation-live-43-x86_64.iso", "linux", ""),
        ("gparted-live-1.7.0-amd64.iso", "tools", ""), ("memtest86plus-8.00.iso", "tools", ""),
        ("Rescuezilla-2.6-64bit.iso", "iso", ""), ("systemrescue-12.00-amd64.iso", "tools", "")]
    for i in 0..<VISIBLE {
        let y = MENU_TOP + CGFloat(i) * (CGFloat(ITEM_H) + ITEM_GAP)
        let r = CGRect(x: MENU_LEFT, y: y, width: MENU_W - sbw - 18, height: CGFloat(ITEM_H))
        let isSel = i == 0
        if isSel { drawSelected(pv, r) } else { drawCard(pv, r) }
        drawImage(pv, icons[isos[i].1]!.makeImage()!, in: CGRect(x: r.minX + 26, y: r.minY + (r.height - 44) / 2, width: 44, height: 44))
        let base = r.minY + (r.height - CGFloat(itemFont.asc + itemFont.desc)) / 2 + CGFloat(itemFont.asc)
        drawBitmapText(pv, isos[i].0, font: itemFont, x: r.minX + 26 + 44 + 20, baseline: base, color: isSel ? rgb(0xFFFFFF) : rgb(0xDCE3F8))
    }
    let barY = MENU_TOP + CGFloat(VISIBLE) * (CGFloat(ITEM_H) + ITEM_GAP) + 10
    drawBitmapText(pv, isos[0].2, font: unifont, x: MENU_LEFT + 32, baseline: barY + 28 + 6, color: rgb(0xBFEFFF))
    let trackH = CGFloat(VISIBLE) * (CGFloat(ITEM_H) + ITEM_GAP) - ITEM_GAP
    let track = CGRect(x: MENU_LEFT + MENU_W - sbw, y: MENU_TOP, width: sbw, height: trackH)
    drawTrack(pv, track)
    let thumbH = trackH * CGFloat(VISIBLE) / CGFloat(isos.count)
    drawSlider(pv, CGRect(x: track.minX, y: track.minY, width: sbw, height: thumbH))
    drawImage(pv, footers["en"]!.makeImage()!, in: CGRect(x: 0.04 * CGFloat(W), y: 0.92 * CGFloat(H), width: CGFloat(FOOTER_W), height: CGFloat(FOOTER_H)))
    pngOpaqueTo(pv, previewPath)
}
print("theme written to \(out)")
