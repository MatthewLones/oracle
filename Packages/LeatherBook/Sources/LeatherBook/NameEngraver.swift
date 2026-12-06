import Foundation
import CoreGraphics
import CoreText
import ImageIO

/// Stamps a name into the cover's leather texture maps.
///
/// This is a line-for-line port of `engrave()` in scripts/engrave.py (the version used to bake the
/// Blender previews), so what you saw in the renders is what the app produces:
///  - letters are pressed ~0.4 mm into the leather with a soft shoulder (blurred height field),
///  - the grain is flattened inside the impression (leather compresses under the die),
///  - pressed leather turns darker and glossier (burnished by heat),
///  - foil sits only in the core of each letter, breaks up a little in the grain pores,
///    is metallic and smooth, and leaves a leather shoulder visible around it.
///
/// All four output maps are full cover atlases (2560x1672), so the name is genuinely part of the
/// same texture as the grain, stitching and wear — not a decal on top.
public final class NameEngraver: @unchecked Sendable {
    public struct Maps: @unchecked Sendable {
        public let albedo: CGImage      // sRGB
        public let normal: CGImage      // tangent space, OpenGL (+Y up)
        public let roughness: CGImage   // gray
        public let metallic: CGImage    // gray
    }

    let spec: BookSpec
    let base: CoverPixels
    let fontDescriptor: CTFontDescriptor

    public init(variant: BookVariant, spec: BookSpec) throws {
        self.spec = spec
        func load(_ name: String, _ channels: Int) throws -> (Int, Int, [UInt8]) {
            guard let url = variant.url(name, "png") else { throw CocoaError(.fileNoSuchFile) }
            return try Self.loadPixels(url: url, channels: channels)
        }
        let (w, h, a) = try load("cover_albedo", 4)
        base = CoverPixels(width: w, height: h, albedo: a,
                           normal: try load("cover_normal", 4).2,
                           rough: try load("cover_roughness", 1).2,
                           metal: try load("cover_metallic", 1).2,
                           cavity: try load("cover_cavity", 1).2)
        precondition(w == spec.atlasWidth && h == spec.atlasHeight, "atlas size mismatch")

        guard let fontURL = Bundle.module.url(forResource: "Cinzel", withExtension: "ttf", subdirectory: "Shared"),
              let descs = CTFontManagerCreateFontDescriptorsFromURL(fontURL as CFURL) as? [CTFontDescriptor],
              let base = descs.first else { throw CocoaError(.fileNoSuchFile) }
        let wght = 0x7767_6874 as Int  // 'wght'
        fontDescriptor = CTFontDescriptorCreateCopyWithAttributes(
            base, [kCTFontVariationAttribute as String: [wght: spec.fontWeight]] as CFDictionary)
    }

    // MARK: - Engrave

    public func engrave(text: String, style: EngravingStyle, ornament: Bool = true) -> Maps {
        let cw = spec.nameCropW, ch = spec.nameCropH, M = spec.nameMargin
        var m0 = [Float](repeating: 0, count: cw * ch)
        if !text.trimmingCharacters(in: .whitespaces).isEmpty {
            let iw = cw - 2 * M
            let cov = textCoverage(text, w: iw, h: ch - 2 * M, ornament: ornament)
            for j in 0..<(ch - 2 * M) {
                for i in 0..<iw { m0[(j + M) * cw + i + M] = cov[j * iw + i] }
            }
        }
        let px = EngraverCore.composite(m0: m0, spec: spec, params: style.params, base: base)
        let w = base.width, h = base.height
        return Maps(
            albedo: Self.makeImage(px.albedo, w: w, h: h, channels: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!),
            normal: Self.makeImage(px.normal, w: w, h: h, channels: 4, space: CGColorSpaceCreateDeviceRGB()),
            roughness: Self.makeImage(px.rough, w: w, h: h, channels: 1, space: CGColorSpaceCreateDeviceGray()),
            metallic: Self.makeImage(px.metal, w: w, h: h, channels: 1, space: CGColorSpaceCreateDeviceGray()))
    }

    // MARK: - Text raster (matches text_coverage in engrave.py)

    func textCoverage(_ text: String, w: Int, h: Int, ornament: Bool) -> [Float] {
        let SS = spec.supersample
        let W2 = w * SS, H2 = h * SS
        var buf = [UInt8](repeating: 0, count: W2 * H2)
        let upper = text.uppercased()

        func font(_ size: CGFloat) -> CTFont { CTFontCreateWithFontDescriptor(fontDescriptor, size, nil) }
        func capRatio() -> CGFloat {
            let f = font(1000)
            var ch: [UniChar] = Array("H".utf16); var g = CGGlyph()
            CTFontGetGlyphsForCharacters(f, &ch, &g, 1)
            var r = CGRect.zero
            CTFontGetBoundingRectsForGlyphs(f, .horizontal, &g, &r, 1)
            return r.height / 1000
        }
        func advances(_ f: CTFont) -> [CGFloat] {
            upper.map { c in
                let line = CTLineCreateWithAttributedString(
                    NSAttributedString(string: String(c), attributes: [NSAttributedString.Key(kCTFontAttributeName as String): f]))
                return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            }
        }

        let capTarget = CGFloat(H2) * CGFloat(spec.capHeightFraction)
        var size = floor(capTarget / capRatio())
        var f = font(size)
        var adv = advances(f)
        var trk = size * CGFloat(spec.tracking)
        var tw = adv.reduce(0, +) + trk * CGFloat(max(upper.count - 1, 0))
        let maxW = CGFloat(W2) * CGFloat(spec.fitWidthFraction)
        if tw > maxW {
            size = floor(size * maxW / tw); f = font(size); adv = advances(f)
            trk = size * CGFloat(spec.tracking)
            tw = adv.reduce(0, +) + trk * CGFloat(max(upper.count - 1, 0))
        }
        let cap = capRatio() * size

        buf.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: W2, height: H2, bitsPerComponent: 8, bytesPerRow: W2,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)
            ctx.setFillColor(gray: 1, alpha: 1)
            // CG origin is bottom-left: baseline so that caps are vertically centred
            var x = (CGFloat(W2) - tw) / 2
            let baseline = (CGFloat(H2) - cap) / 2
            for (c, a) in zip(upper, adv) {
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(c), attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): f,
                    NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true]))
                ctx.textPosition = CGPoint(x: x, y: baseline)
                CTLineDraw(line, ctx)
                x += a + trk
            }
            if ornament {
                let lw = max(1, CGFloat(Int(0.45e-3 * spec.pxPerMetre * Double(SS))))
                let half = min(tw, maxW) * 0.32
                let cx = CGFloat(W2) / 2
                // symmetric about the centre, so top-left vs bottom-left origin doesn't matter
                for yy in [(CGFloat(H2) - cap) / 2 - cap * 0.42, (CGFloat(H2) + cap) / 2 + cap * 0.42] {
                    ctx.fill(CGRect(x: cx - half, y: yy - lw / 2, width: 2 * half, height: lw))
                    for sx in [-1.0, 1.0] as [CGFloat] {
                        let ex = cx + sx * (half + lw * 2.2), s = lw * 1.8
                        ctx.beginPath()
                        ctx.move(to: CGPoint(x: ex - s, y: yy)); ctx.addLine(to: CGPoint(x: ex, y: yy - s))
                        ctx.addLine(to: CGPoint(x: ex + s, y: yy)); ctx.addLine(to: CGPoint(x: ex, y: yy + s))
                        ctx.closePath(); ctx.fillPath()
                    }
                }
            }
        }

        // box-downsample SSxSS (row 0 of the bitmap is the top of the image)
        var out = [Float](repeating: 0, count: w * h)
        let norm = 1 / Float(SS * SS * 255)
        for j in 0..<h {
            for i in 0..<w {
                var s: Int = 0
                for dj in 0..<SS {
                    let row = (j * SS + dj) * W2 + i * SS
                    for di in 0..<SS { s += Int(buf[row + di]) }
                }
                out[j * w + i] = Float(s) * norm
            }
        }
        return out
    }

    // MARK: - Helpers

    static func loadPixels(url: URL, channels: Int) throws -> (Int, Int, [UInt8]) {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { throw CocoaError(.fileReadCorruptFile) }
        let w = img.width, h = img.height
        var data = [UInt8](repeating: 0, count: w * h * channels)
        // draw in the image's own colour space so no conversion touches the values (normals!)
        let space: CGColorSpace
        if channels == 4 {
            space = (img.colorSpace?.model == .rgb ? img.colorSpace : nil) ?? CGColorSpaceCreateDeviceRGB()
        } else {
            space = (img.colorSpace?.model == .monochrome ? img.colorSpace : nil) ?? CGColorSpaceCreateDeviceGray()
        }
        let info = channels == 4 ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.none.rawValue
        try data.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * channels, space: space, bitmapInfo: info)
            else { throw CocoaError(.fileReadCorruptFile) }
            ctx.interpolationQuality = .none
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return (w, h, data)
    }

    static func makeImage(_ bytes: [UInt8], w: Int, h: Int, channels: Int, space: CGColorSpace) -> CGImage {
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let info: CGBitmapInfo = channels == 4 ? CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)
                                               : CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue)
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8 * channels, bytesPerRow: w * channels,
                       space: space, bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: true,
                       intent: .defaultIntent)!
    }
}

