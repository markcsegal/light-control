import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// All plugin artwork is drawn in code (no third-party or SF Symbol assets),
/// both for the static manifest PNGs and for live key images.
enum Glyph {
    case power, brightUp, brightDown, warmer, cooler, keyLight
}

enum Icons {
    static let keyBackground = CGColor(red: 0.11, green: 0.11, blue: 0.13, alpha: 1)
    static let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
    static let dim = CGColor(red: 1, green: 1, blue: 1, alpha: 0.45)
    static let dark = CGColor(red: 0.10, green: 0.08, blue: 0.05, alpha: 1)
    static let amber = CGColor(red: 1.0, green: 0.70, blue: 0.30, alpha: 1)
    static let blue = CGColor(red: 0.45, green: 0.68, blue: 1.0, alpha: 1)

    /// Background for "light is on", tinted by the light's colour temperature
    /// (2900 K warm amber … 7000 K cool white).
    static func lightOn(kelvin: Int) -> CGColor {
        let t = CGFloat(min(max(kelvin, 2900), 7000) - 2900) / 4100 // 0 warm … 1 cool
        let warm = (r: 1.00, g: 0.74, b: 0.36), cool = (r: 0.86, g: 0.92, b: 1.00)
        return CGColor(red: warm.r + (cool.r - warm.r) * t, green: warm.g + (cool.g - warm.g) * t,
                       blue: warm.b + (cool.b - warm.b) * t, alpha: 1)
    }

    /// Square PNG. `background` nil = transparent (action-list icons).
    /// With `label`, the glyph is drawn smaller in the top part and the label is
    /// rendered below it, shrunk to fit (Stream Deck titles can't be sized).
    static func png(_ glyph: Glyph, size: Int, background: CGColor?, foreground: CGColor = white,
                    label: String? = nil, mono: Bool? = nil) -> Data {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let s = CGFloat(size)
        if let bg = background {
            ctx.setFillColor(bg)
            ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
        }
        if let label {
            drawText(ctx, label, in: CGRect(x: s * 0.06, y: s * 0.06, width: s * 0.88, height: s * 0.22),
                     maxSize: s * 0.19, color: foreground)
        }
        ctx.saveGState()
        if label != nil {
            ctx.translateBy(x: s * 0.17, y: s * 0.27)
            ctx.scaleBy(x: s * 0.66, y: s * 0.66)
        } else {
            ctx.scaleBy(x: s, y: s) // draw in unit space, y up
        }
        ctx.setFillColor(foreground)
        ctx.setStrokeColor(foreground)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        // Transparent background = action-list icon: Elgato requires those white-only.
        draw(glyph, ctx, fg: foreground, cutout: background ?? keyBackground, mono: mono ?? (background == nil))
        ctx.restoreGState()

        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
        return data as Data
    }

    /// Centered single line, bold system font, shrunk until it fits the rect.
    static func drawText(_ ctx: CGContext, _ text: String, in rect: CGRect, maxSize: CGFloat, color: CGColor) {
        var size = maxSize
        var line: CTLine
        repeat {
            let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)!
            let attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            ]
            line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
            if CTLineGetBoundsWithOptions(line, []).width <= rect.width || size < 6 { break }
            size -= 1
        } while true
        let b = CTLineGetBoundsWithOptions(line, [])
        ctx.saveGState()
        ctx.textPosition = CGPoint(x: rect.midX - b.width / 2 - b.minX, y: rect.midY - b.height / 2 - b.minY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    static func dataURL(_ png: Data) -> String { "data:image/png;base64," + png.base64EncodedString() }

    // MARK: drawing (unit square, origin bottom-left)

    private static func triangle(_ c: CGContext, center p: CGPoint, size s: CGFloat, angle: CGFloat) {
        let pts = [CGPoint(x: s, y: 0), CGPoint(x: -s * 0.6, y: s * 0.75), CGPoint(x: -s * 0.6, y: -s * 0.75)]
            .map { CGPoint(x: p.x + $0.x * cos(angle) - $0.y * sin(angle), y: p.y + $0.x * sin(angle) + $0.y * cos(angle)) }
        c.beginPath()
        c.addLines(between: pts)
        c.closePath()
        c.fillPath()
    }

    private static func draw(_ g: Glyph, _ c: CGContext, fg: CGColor, cutout: CGColor, mono: Bool) {
        switch g {
        case .power:
            c.setLineWidth(0.075)
            c.addArc(center: CGPoint(x: 0.5, y: 0.47), radius: 0.28,
                     startAngle: .pi / 2 + 0.62, endAngle: .pi / 2 - 0.62, clockwise: false)
            c.strokePath()
            c.move(to: CGPoint(x: 0.5, y: 0.52)); c.addLine(to: CGPoint(x: 0.5, y: 0.84)); c.strokePath()
        case .brightUp, .brightDown:
            c.fillEllipse(in: CGRect(x: 0.33, y: 0.33, width: 0.34, height: 0.34))
            c.setLineWidth(0.06)
            for i in 0..<8 {
                let a = CGFloat(i) * .pi / 4
                c.move(to: CGPoint(x: 0.5 + 0.26 * cos(a), y: 0.5 + 0.26 * sin(a)))
                c.addLine(to: CGPoint(x: 0.5 + 0.38 * cos(a), y: 0.5 + 0.38 * sin(a)))
            }
            c.strokePath()
            if mono { c.setBlendMode(.clear) } else { c.setStrokeColor(cutout) }
            c.setLineWidth(0.06)
            c.move(to: CGPoint(x: 0.42, y: 0.5)); c.addLine(to: CGPoint(x: 0.58, y: 0.5))
            if g == .brightUp { c.move(to: CGPoint(x: 0.5, y: 0.42)); c.addLine(to: CGPoint(x: 0.5, y: 0.58)) }
            c.strokePath()
            c.setBlendMode(.normal)
        case .warmer, .cooler:
            if mono {
                // Outlined dot with a solid arrow.
                c.setLineWidth(0.06)
                c.strokeEllipse(in: CGRect(x: 0.20, y: 0.20, width: 0.60, height: 0.60))
                triangle(c, center: CGPoint(x: 0.5, y: 0.5), size: 0.16, angle: g == .warmer ? .pi / 2 : -.pi / 2)
                return
            }
            let tint = g == .warmer ? amber : blue
            let dimmed = fg.alpha < 1 // dimmed key: fade the colour too
            c.setFillColor(dimmed ? tint.copy(alpha: 0.35)! : tint)
            c.fillEllipse(in: CGRect(x: 0.22, y: 0.22, width: 0.56, height: 0.56))
            c.setFillColor(dimmed ? cutout : (fg == white ? keyBackground : fg))
            triangle(c, center: CGPoint(x: 0.5, y: 0.5), size: 0.16, angle: g == .warmer ? .pi / 2 : -.pi / 2)
        case .keyLight:
            // A panel light on a pole, with a soft glow.
            c.addPath(CGPath(roundedRect: CGRect(x: 0.16, y: 0.50, width: 0.68, height: 0.34),
                             cornerWidth: 0.06, cornerHeight: 0.06, transform: nil))
            c.fillPath()
            // Glowing face: amber on the plugin icon, a cut-out in the white-only category icon.
            if mono { c.setBlendMode(.clear) } else { c.setFillColor(amber) }
            c.addPath(CGPath(roundedRect: CGRect(x: 0.21, y: 0.55, width: 0.58, height: 0.24),
                             cornerWidth: 0.03, cornerHeight: 0.03, transform: nil))
            c.fillPath()
            c.setBlendMode(.normal)
            c.setFillColor(fg)
            c.fill(CGRect(x: 0.465, y: 0.18, width: 0.07, height: 0.32))
            c.addPath(CGPath(roundedRect: CGRect(x: 0.30, y: 0.12, width: 0.40, height: 0.07),
                             cornerWidth: 0.03, cornerHeight: 0.03, transform: nil))
            c.fillPath()
        }
    }
}
