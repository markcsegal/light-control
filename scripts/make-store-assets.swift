// Draws the Elgato Marketplace assets into store/:
//   app-icon.png (288×288), thumbnail.png and gallery-1…3.png (1920×960).
// Key images come from the plugin's own Icons.swift, so they match the deck.
//
//   mkdir -p .build/store && cp scripts/make-store-assets.swift .build/store/main.swift
//   swiftc -O .build/store/main.swift Sources/LightControlStreamDeck/Icons.swift -o .build/make-store-assets
//   .build/make-store-assets .
// (Top-level code is only allowed in a file named main.swift when compiling several files.)
import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let out = root.appendingPathComponent("store")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

let W = 1920, H = 960
let bg = NSColor(red: 0.075, green: 0.078, blue: 0.09, alpha: 1)
let textMain = NSColor.white
let textSub = NSColor(white: 1, alpha: 0.68)
let accent = NSColor(red: 1.0, green: 0.74, blue: 0.36, alpha: 1)

func canvas(_ w: Int, _ h: Int, _ draw: (CGRect) -> Void) -> Data {
    let raw = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    // Tag as sRGB so screenshots (Display P3) are colour-converted, not reinterpreted.
    let rep = raw.retagging(with: .sRGB)!
    rep.size = NSSize(width: w, height: h) // 1 point = 1 pixel
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    draw(CGRect(x: 0, y: 0, width: w, height: h))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

func background(_ r: CGRect) {
    bg.setFill(); r.fill()
    // Soft warm glow, top right.
    let g = NSGradient(colors: [accent.withAlphaComponent(0.16), accent.withAlphaComponent(0)])!
    g.draw(fromCenter: CGPoint(x: r.maxX - 360, y: r.maxY - 160), radius: 0,
           toCenter: CGPoint(x: r.maxX - 360, y: r.maxY - 160), radius: 900, options: [])
}

func text(_ s: String, at p: CGPoint, size: CGFloat, weight: NSFont.Weight = .bold,
          color: NSColor = textMain, width: CGFloat = 820, align: NSTextAlignment = .left) -> CGFloat {
    let para = NSMutableParagraphStyle()
    para.lineSpacing = size >= 60 ? 0 : size * 0.22
    para.alignment = align
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: para,
    ]
    let str = NSAttributedString(string: s, attributes: attrs)
    let rect = str.boundingRect(with: NSSize(width: width, height: 2000), options: [.usesLineFragmentOrigin])
    // p is the top-left corner (AppKit y is up).
    str.draw(with: CGRect(x: p.x, y: p.y - rect.height, width: width, height: rect.height),
             options: [.usesLineFragmentOrigin])
    return rect.height
}

/// Headline + body in the left column; returns nothing, positions are fixed for consistency.
func leftColumn(kicker: String, title: String, body: String) {
    var y: CGFloat = CGFloat(H) - 170
    y -= text(kicker.uppercased(), at: CGPoint(x: 130, y: y), size: 30, weight: .semibold, color: accent) + 26
    y -= text(title, at: CGPoint(x: 130, y: y), size: 76, width: 760) + 40
    _ = text(body, at: CGPoint(x: 130, y: y), size: 34, weight: .regular, color: textSub, width: 700)
}

func image(_ path: String) -> NSImage {
    guard let i = NSImage(contentsOf: root.appendingPathComponent(path)) else { fatalError("missing \(path)") }
    return i
}

func pngImage(_ d: Data) -> NSImage { NSImage(data: d)! }

/// Draw an image fitted inside a rect with rounded corners and a subtle shadow.
func place(_ img: NSImage, in r: CGRect, radius: CGFloat = 28, shadow: Bool = true) {
    let size = img.representations.first.map { NSSize(width: $0.pixelsWide, height: $0.pixelsHigh) } ?? img.size
    let scale = min(r.width / size.width, r.height / size.height)
    let w = size.width * scale, h = size.height * scale
    let dst = CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
    NSGraphicsContext.saveGraphicsState()
    if shadow {
        let s = NSShadow(); s.shadowBlurRadius = 40; s.shadowOffset = NSSize(width: 0, height: -12)
        s.shadowColor = NSColor.black.withAlphaComponent(0.55); s.set()
        NSColor.black.setFill(); NSBezierPath(roundedRect: dst, xRadius: radius, yRadius: radius).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: dst, xRadius: radius, yRadius: radius).addClip()
    img.draw(in: dst)
    NSGraphicsContext.restoreGraphicsState()
}

/// A rendered Stream Deck key (rounded like the hardware) with a caption below.
func key(_ glyph: Glyph, bg: CGColor, fg: CGColor = Icons.white, label: String, caption: String, x: CGFloat, y: CGFloat, size: CGFloat) {
    let png = Icons.png(glyph, size: Int(size), background: bg, foreground: fg, label: label)
    place(pngImage(png), in: CGRect(x: x, y: y, width: size, height: size), radius: size * 0.16)
    _ = text(caption, at: CGPoint(x: x - 40, y: y - 30), size: 26, weight: .medium, color: textSub,
             width: size + 80, align: .center)
}

// MARK: app icon

let appIcon = Icons.png(.keyLight, size: 288, background: Icons.keyBackground)
try! appIcon.write(to: out.appendingPathComponent("app-icon.png"))

// MARK: thumbnail: the store card (icon, name, one line)

try! canvas(W, H) { r in
    background(r)
    let s: CGFloat = 340
    let light = Icons.png(.keyLight, size: Int(s), background: nil, mono: false)
    place(pngImage(light), in: CGRect(x: (CGFloat(W) - s) / 2, y: 470, width: s, height: s), shadow: false)
    _ = text("Light Control", at: CGPoint(x: 0, y: 440), size: 120, width: CGFloat(W), align: .center)
    _ = text("Your Key Light, on your Stream Deck", at: CGPoint(x: 0, y: 270), size: 46, weight: .medium,
             color: textSub, width: CGFloat(W), align: .center)
}.write(to: out.appendingPathComponent("thumbnail.png"))

// MARK: gallery 1: what it is

try! canvas(W, H) { r in
    background(r)
    leftColumn(kicker: "Light Control for Stream Deck",
               title: "Your Key Light, on your Stream Deck.",
               body: "Power, brightness and colour temperature, with the light's live state on every key.")
    place(image("docs/images/keys.png"), in: CGRect(x: 1000, y: 150, width: 800, height: 660))
}.write(to: out.appendingPathComponent("gallery-1.png"))

// MARK: gallery 2: live state

try! canvas(W, H) { r in
    background(r)
    _ = text("Every key shows what the light is doing", at: CGPoint(x: 0, y: CGFloat(H) - 120), size: 64,
             width: CGFloat(W), align: .center)
    _ = text("See the light's state at a glance. Hold a key to keep stepping.", at: CGPoint(x: 0, y: CGFloat(H) - 220),
             size: 34, weight: .regular, color: textSub, width: CGFloat(W), align: .center)
    let s: CGFloat = 230, gap: CGFloat = 60
    let x0 = (CGFloat(W) - (4 * s + 3 * gap)) / 2
    let y: CGFloat = 330
    key(.power, bg: Icons.lightOn(kelvin: 3100), fg: Icons.dark, label: "On 40%",
        caption: "Power key takes the light's colour", x: x0, y: y, size: s)
    key(.power, bg: Icons.keyBackground, fg: Icons.dim, label: "Off",
        caption: "Dimmed when off", x: x0 + (s + gap), y: y, size: s)
    key(.brightUp, bg: Icons.keyBackground, label: "40%",
        caption: "Brightness in 5% steps", x: x0 + 2 * (s + gap), y: y, size: s)
    key(.warmer, bg: Icons.keyBackground, fg: Icons.dim, label: "2900K",
        caption: "Faded at the end of the range", x: x0 + 3 * (s + gap), y: y, size: s)
}.write(to: out.appendingPathComponent("gallery-2.png"))

// MARK: gallery 3: direct, no extra app

try! canvas(W, H) { r in
    background(r)
    leftColumn(kicker: "Simple setup",
               title: "No extra app to install or keep running.",
               body: "Light Control talks to your Key Light directly over your local network and finds it automatically. With more than one light, every key controls them together.")
    // Stream Deck keys → network → light
    let s: CGFloat = 200
    let ky: CGFloat = 380
    let p1 = Icons.png(.power, size: Int(s), background: Icons.lightOn(kelvin: 3100), foreground: Icons.dark, label: "On 40%")
    place(pngImage(p1), in: CGRect(x: 1040, y: ky, width: s, height: s), radius: s * 0.16)
    // dashed link
    let path = NSBezierPath()
    path.move(to: CGPoint(x: 1040 + s + 40, y: ky + s / 2))
    path.line(to: CGPoint(x: 1560, y: ky + s / 2))
    path.lineWidth = 6; path.lineCapStyle = .round
    path.setLineDash([2, 22], count: 2, phase: 0)
    accent.withAlphaComponent(0.85).setStroke(); path.stroke()
    _ = text("Local network", at: CGPoint(x: 1040 + s, y: ky + s / 2 + 70), size: 26, weight: .medium,
             color: textSub, width: 1560 - 1040 - s + 40, align: .center)
    let light = Icons.png(.keyLight, size: 260, background: nil, mono: false)
    place(pngImage(light), in: CGRect(x: 1560, y: ky - 30, width: 260, height: 260), shadow: false)
}.write(to: out.appendingPathComponent("gallery-3.png"))

print("store assets written to \(out.path)")
