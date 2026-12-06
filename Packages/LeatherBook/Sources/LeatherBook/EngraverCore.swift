import Foundation

// Pure-Swift part of the engraver (no Apple frameworks), so it can be unit-tested anywhere.
// It is a line-for-line port of engrave() in scripts/engrave.py.

/// Shared numbers exported from scripts/bookspec.py so Swift and the Blender bake agree exactly.
public struct BookSpec: Codable, Sendable {
    public let atlasWidth: Int
    public let atlasHeight: Int
    public let pxPerMetre: Double
    public let nameCropX: Int
    public let nameCropY: Int
    public let nameCropW: Int
    public let nameCropH: Int
    public let nameMargin: Int
    public let depthM: Double
    public let shoulderSigmaM: Double
    public let foilSigmaM: Double
    public let flatten: Double
    public let supersample: Int
    public let capHeightFraction: Double
    public let fitWidthFraction: Double
    public let tracking: Double
    public let fontWeight: Double
    public let pageCenter: [Float]
    public let pageWidth: Float
    public let pageHeight: Float
    public let bookCenter: [Float]
    public let bookSize: [Float]
    public let openDurationFrames: Int
    public let fps: Int
}

/// Finish parameters (mirrors STYLES in engrave.py).
public struct EngraveParams: Sendable {
    public var foil: Float
    public var colorLinear: SIMD3<Float>
    public var darken: Float
    public var gloss: Float
}

/// Un-engraved cover maps, row 0 = top of the image.
struct CoverPixels: Sendable {
    let width: Int
    let height: Int
    let albedo: [UInt8]   // RGBX, sRGB
    let normal: [UInt8]   // RGBX
    let rough: [UInt8]
    let metal: [UInt8]
    let cavity: [UInt8]
}

struct EngravedPixels {
    var albedo: [UInt8]
    var normal: [UInt8]
    var rough: [UInt8]
    var metal: [UInt8]
}

enum EngraverCore {
    /// `m0` is the text coverage over the crop (nameCropW x nameCropH, margin included).
    static func composite(m0: [Float], spec: BookSpec, params p: EngraveParams, base: CoverPixels) -> EngravedPixels {
        let cw = spec.nameCropW, ch = spec.nameCropH
        let cx0 = spec.nameCropX, cy0 = spec.nameCropY
        let P = Float(spec.pxPerMetre)

        var e = gaussian(m0, w: cw, h: ch, sigma: spec.shoulderSigmaM * spec.pxPerMetre)
        for k in e.indices { e[k] = min(max(e[k], 0), 1) }
        let mf = p.foil > 0 ? gaussian(m0, w: cw, h: ch, sigma: spec.foilSigmaM * spec.pxPerMetre) : []
        let depth = Float(spec.depthM)
        let flatten = Float(spec.flatten)
        let lut = srgbToLinearLUT

        var out = EngravedPixels(albedo: base.albedo, normal: base.normal, rough: base.rough, metal: base.metal)
        let W = base.width

        for j in 0..<ch {
            let jm = max(j - 1, 0), jp = min(j + 1, ch - 1)
            for i in 0..<cw {
                let im = max(i - 1, 0), ip = min(i + 1, cw - 1)
                let k = j * cw + i
                let ek = e[k]
                // he = -depth * e ; central differences (rows go down => flip y)
                let dhdx = (-depth * e[j * cw + ip] + depth * e[j * cw + im]) * 0.5 * P
                let dhdy = -(-depth * e[jp * cw + i] + depth * e[jm * cw + i]) * 0.5 * P
                let ne = norm3(SIMD3<Float>(-dhdx, -dhdy, 1))

                let ax = cx0 + i, ay = cy0 + j
                let a4 = (ay * W + ax) * 4, a1 = ay * W + ax

                var nb = SIMD3<Float>(Float(base.normal[a4]), Float(base.normal[a4 + 1]), Float(base.normal[a4 + 2])) / 255 * 2 - 1
                nb = nb * (1 - flatten * ek) + SIMD3<Float>(0, 0, 1) * (flatten * ek)
                nb = norm3(nb)
                var n = norm3(SIMD3<Float>(nb.x + ne.x, nb.y + ne.y, nb.z * ne.z))

                var A = SIMD3<Float>(lut[Int(base.albedo[a4])], lut[Int(base.albedo[a4 + 1])], lut[Int(base.albedo[a4 + 2])])
                A *= (1 - (1 - p.darken) * ek)
                var R = Float(base.rough[a1]) / 255 * (1 - (1 - p.gloss) * ek)
                var Mt = Float(base.metal[a1]) / 255
                let cav = Float(base.cavity[a1]) / 255

                if p.foil > 0 {
                    let breakup = 0.72 + 0.28 * smoothstep(0.05, 0.35, cav)
                    let f = smoothstep(0.38, 0.7, mf[k] * breakup) * p.foil
                    let fc = p.colorLinear * (0.92 + 0.08 * cav)
                    A = A * (1 - f) + fc * f
                    Mt = max(Mt, f)
                    R = R * (1 - f) + 0.34 * f
                    n = norm3(n * (1 - f) + ne * f)
                }

                out.albedo[a4] = UInt8(linearToSrgb(A.x) * 255 + 0.5)
                out.albedo[a4 + 1] = UInt8(linearToSrgb(A.y) * 255 + 0.5)
                out.albedo[a4 + 2] = UInt8(linearToSrgb(A.z) * 255 + 0.5)
                out.normal[a4] = UInt8(min(max((n.x * 0.5 + 0.5) * 255 + 0.5, 0), 255))
                out.normal[a4 + 1] = UInt8(min(max((n.y * 0.5 + 0.5) * 255 + 0.5, 0), 255))
                out.normal[a4 + 2] = UInt8(min(max((n.z * 0.5 + 0.5) * 255 + 0.5, 0), 255))
                out.rough[a1] = UInt8(min(max(R, 0), 1) * 255 + 0.5)
                out.metal[a1] = UInt8(min(max(Mt, 0), 1) * 255 + 0.5)
            }
        }
        return out
    }

    /// Separable gaussian, clamp-to-edge; identical kernel to gaussian_sep() in engrave.py.
    static func gaussian(_ src: [Float], w: Int, h: Int, sigma: Double) -> [Float] {
        let r = Int((sigma * 3).rounded(.up))
        var k = (-r...r).map { Float(exp(-0.5 * pow(Double($0) / sigma, 2))) }
        let sum = k.reduce(0, +)
        k = k.map { $0 / sum }
        var tmp = [Float](repeating: 0, count: w * h)
        var out = [Float](repeating: 0, count: w * h)
        src.withUnsafeBufferPointer { s in
            tmp.withUnsafeMutableBufferPointer { t in
                for j in 0..<h {
                    for i in 0..<w {
                        var acc: Float = 0
                        for q in -r...r { acc += k[q + r] * s[j * w + min(max(i + q, 0), w - 1)] }
                        t[j * w + i] = acc
                    }
                }
            }
        }
        tmp.withUnsafeBufferPointer { t in
            out.withUnsafeMutableBufferPointer { o in
                for j in 0..<h {
                    for i in 0..<w {
                        var acc: Float = 0
                        for q in -r...r { acc += k[q + r] * t[min(max(j + q, 0), h - 1) * w + i] }
                        o[j * w + i] = acc
                    }
                }
            }
        }
        return out
    }

    @inline(__always) static func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }
}

let srgbToLinearLUT: [Float] = (0..<256).map { srgbToLinear(Float($0) / 255) }

@inline(__always) func norm3(_ v: SIMD3<Float>) -> SIMD3<Float> {
    v / (v * v).sum().squareRoot()
}

func srgbHexToLinear(_ hex: UInt32) -> SIMD3<Float> {
    let r = Float((hex >> 16) & 0xFF) / 255, g = Float((hex >> 8) & 0xFF) / 255, b = Float(hex & 0xFF) / 255
    return SIMD3(srgbToLinear(r), srgbToLinear(g), srgbToLinear(b))
}

@inline(__always) func srgbToLinear(_ c: Float) -> Float {
    c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4)
}

@inline(__always) func linearToSrgb(_ c: Float) -> Float {
    let x = min(max(c, 0), 1)
    return x <= 0.0031308 ? x * 12.92 : 1.055 * powf(x, 1 / 2.4) - 0.055
}
