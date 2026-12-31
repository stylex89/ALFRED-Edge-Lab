// Vector source for the macOS icon. Run Tools/MakeIcon.sh from the repository.
import AppKit
import ImageIO

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let center = CGPoint(x: 512, y: 512)
let mint = 0x54E2C2

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    func channel(_ shift: Int) -> CGFloat { CGFloat((hex >> shift) & 255) / 255 }
    return CGColor(colorSpace: space, components: [channel(16), channel(8), channel(0), alpha])!
}

func disk(_ radius: CGFloat, _ point: CGPoint = center) -> CGPath {
    CGPath(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius,
                             width: radius * 2, height: radius * 2), transform: nil)
}

// Long, nearly flat shoulders flow into each corner.
func tile(inset: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let h = 412 - inset, r = 205 - inset, tangent = r * 0.656
    for side in 0..<4 {
        let t = CGAffineTransform(translationX: 512, y: 512).rotated(by: CGFloat(side) * .pi / 2)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y).applying(t) }
        if side == 0 { path.move(to: p(h - r, -h)) }
        else { path.addLine(to: p(h - r, -h)) }
        path.addCurve(to: p(h, -h + r),
                      control1: p(h - r + tangent, -h),
                      control2: p(h, -h + r - tangent))
    }
    path.closeSubpath()
    return path
}

func paint(_ c: CGContext, size: Int) {
    let compact = size <= 64
    let tiny = size <= 32
    let unit = CGFloat(c.width) / 1024
    c.scaleBy(x: unit, y: unit)
    c.setLineCap(.round)

    func fill(_ path: CGPath, _ tint: CGColor) {
        c.addPath(path)
        c.setFillColor(tint)
        c.fillPath()
    }

    func stroke(_ path: CGPath, _ width: CGFloat, _ tint: CGColor) {
        c.addPath(path)
        c.setStrokeColor(tint)
        c.setLineWidth(width)
        c.strokePath()
    }

    func gradient(_ path: CGPath, _ colors: [Int], from a: CGPoint, to b: CGPoint) {
        let g = CGGradient(colorsSpace: space, colors: colors.map { color($0) } as CFArray, locations: nil)!
        c.saveGState()
        c.addPath(path)
        c.clip()
        c.drawLinearGradient(g, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()
    }

    func glow(_ path: CGPath, _ width: CGFloat, _ tint: Int, blur: CGFloat, opacity: CGFloat) {
        c.saveGState()
        c.setShadow(offset: .zero, blur: blur * unit, color: color(tint, opacity))
        stroke(path, width, color(tint))
        c.restoreGState()
    }

    func polar(_ radius: CGFloat, angle: CGFloat) -> CGPoint {
        CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
    }

    func tick(_ angle: CGFloat, from inner: CGFloat, to outer: CGFloat,
              width: CGFloat, tint: CGColor) {
        let p = CGMutablePath()
        p.move(to: polar(inner, angle: angle))
        p.addLine(to: polar(outer, angle: angle))
        stroke(p, width, tint)
    }

    // The full-size artboard includes the margin and shadow around the tile.
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -15 * unit), blur: 30 * unit,
                color: color(0x020712, 0.43))
    fill(tile(inset: 0), color(0x0B1522))
    c.restoreGState()
    gradient(tile(inset: 0), [0x788EA5, 0x394961, 0x18283F, 0x050D19],
             from: CGPoint(x: 388, y: 920), to: CGPoint(x: 621, y: 104))
    gradient(tile(inset: 7), [0x314660, 0x18283D, 0x0C1726],
             from: CGPoint(x: 270, y: 904), to: CGPoint(x: 714, y: 120))
    if !compact { stroke(tile(inset: 11), 2, color(0xABC9E1, 0.22)) }

    // Recessed bezel and glass.
    gradient(disk(351), [0x070E1D, 0x192A3C, 0x486078],
             from: CGPoint(x: 495, y: 857), to: CGPoint(x: 550, y: 157))
    gradient(disk(344), [0x0A1424, 0x132A39, 0x0B192C],
             from: CGPoint(x: 460, y: 850), to: CGPoint(x: 550, y: 185))
    if !compact {
        stroke(disk(336), 3, color(0x35526B, 0.45))
        stroke(disk(144), 4, color(0x72CECC, 0.18))
    }

    let radius: CGFloat = tiny ? 256 : 238
    let ringWidth: CGFloat = tiny ? 47 : (compact ? 34 : 24)
    if !tiny {
        let count = compact ? 16 : 40
        for index in 0..<count where index % (count / 4) != 0 {
            let major = compact || index % 5 == 0
            let angle = CGFloat(index) * 2 * .pi / CGFloat(count)
            tick(angle, from: major ? 274 : 288, to: 305,
                 width: compact ? 16 : (major ? 12 : 7),
                 tint: color(major ? 0xAED9E2 : 0x668AA1))
        }
    }

    glow(disk(radius), ringWidth, mint, blur: 31, opacity: 0.52)
    if !compact { stroke(disk(radius + ringWidth / 2 - 2), 3, color(0xD5FFF2, 0.72)) }
    for i in 0..<4 {
        let angle = CGFloat(i) * .pi / 2
        if !tiny {
            tick(angle, from: 55, to: 175, width: compact ? 11 : 6,
                 tint: color(0x8AB6C7, 0.6))
        }
        tick(angle, from: tiny ? 167 : 186, to: 311,
             width: tiny ? 44 : (compact ? 29 : 21), tint: color(0x85F4DB))
    }
    fill(disk(tiny ? 29 : 19), color(0xCCFFF1))

    // Displaced stick cap casts a soft shadow over the inner scale.
    let marker = CGPoint(x: 631, y: 614)
    let cap: CGFloat = tiny ? 87 : (compact ? 78 : 74)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -9 * unit), blur: 23 * unit,
                color: color(0x000B18, 0.84))
    fill(disk(cap + 8, marker), color(0x0C233A))
    c.restoreGState()
    gradient(disk(cap, marker), [0xD0F5FF, 0x78D4FF, 0x358DE5],
             from: CGPoint(x: marker.x - 20, y: marker.y + cap),
             to: CGPoint(x: marker.x + 14, y: marker.y - cap))
    if !tiny {
        stroke(disk(cap - 3, marker), 5, color(0xBFF0FF))
        gradient(disk(cap - 18, marker), [0x4CA9EF, 0x85DEFF],
                 from: CGPoint(x: marker.x, y: marker.y + cap),
                 to: CGPoint(x: marker.x, y: marker.y - cap))
    }
}

func surface(_ size: Int) -> CGContext {
    CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
              space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

func render(size: Int) -> Data {
    // Supersampling preserves the circular scale at Finder's smaller sizes.
    let art = surface(max(512, size * 2))
    paint(art, size: size)
    let output = surface(size)
    output.interpolationQuality = .high
    output.draw(art.makeImage()!, in: CGRect(x: 0, y: 0, width: size, height: size))
    let rep = NSBitmapImageRep(cgImage: output.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

guard (2...3).contains(CommandLine.arguments.count) else { fatalError("Expected .iconset folder and optional .icns destination") }
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let variants = [16, 32, 128, 256, 512].flatMap { points in
    [1, 2].map { scale in
        let suffix = scale == 1 ? "" : "@2x"
        let file = folder.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
        return (url: file, size: points * scale, dpi: 72 * scale)
    }
}
if CommandLine.arguments.count == 2 {
    for variant in variants {
        try render(size: variant.size).write(to: variant.url, options: .atomic)
    }
} else {
    // ImageIO can encode all ten variants when iconutil cannot use Launch Services.
    let url = URL(fileURLWithPath: CommandLine.arguments[2])
    guard let output = CGImageDestinationCreateWithURL(url as CFURL, "com.apple.icns" as CFString,
                                                       variants.count, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    for variant in variants {
        guard let source = CGImageSourceCreateWithURL(variant.url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == variant.size, image.height == variant.size else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let properties = [kCGImagePropertyDPIWidth: variant.dpi, kCGImagePropertyDPIHeight: variant.dpi]
        CGImageDestinationAddImage(output, image, properties as CFDictionary)
    }
    guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
}
