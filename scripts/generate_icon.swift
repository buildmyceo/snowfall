#!/usr/bin/env swift
import Foundation
import AppKit

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output-iconset-dir>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        NSGraphicsContext.restoreGraphicsState()
        return nil
    }

    let s = CGFloat(pixelSize)
    let scale = s / 1024.0
    ctx.scaleBy(x: scale, y: scale)

    // macOS Big Sur / Tahoe squircle padding (~100px inset on 1024)
    let inset: CGFloat = 96
    let box = CGRect(x: inset, y: inset, width: 1024 - inset * 2, height: 1024 - inset * 2)
    let cornerRadius: CGFloat = 188
    let squircle = CGPath(roundedRect: box, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Drop shadow behind icon squircle
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 34, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.setFillColor(NSColor(red: 0.08, green: 0.16, blue: 0.34, alpha: 1).cgColor)
    ctx.addPath(squircle)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    // Winter twilight gradient sky
    let cs = CGColorSpaceCreateDeviceRGB()
    if let skyGrad = CGGradient(colorsSpace: cs, colors: [
        NSColor(red: 0.06, green: 0.12, blue: 0.28, alpha: 1).cgColor,
        NSColor(red: 0.12, green: 0.28, blue: 0.56, alpha: 1).cgColor,
        NSColor(red: 0.24, green: 0.50, blue: 0.80, alpha: 1).cgColor
    ] as CFArray, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(skyGrad, start: CGPoint(x: 512, y: 940), end: CGPoint(x: 512, y: 96), options: [])
    }

    // Soft moonlit winter glow
    if let glow = CGGradient(colorsSpace: cs, colors: [
        NSColor(red: 0.72, green: 0.90, blue: 1.0, alpha: 0.36).cgColor,
        NSColor(red: 0.72, green: 0.90, blue: 1.0, alpha: 0.0).cgColor
    ] as CFArray, locations: [0, 1]) {
        ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 500), startRadius: 20, endCenter: CGPoint(x: 512, y: 500), endRadius: 430, options: [])
    }

    // Falling snowflakes
    let flakes: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
        (240, 760, 14, 0.9), (350, 820, 9, 0.7), (710, 780, 15, 0.92),
        (780, 640, 10, 0.75), (220, 560, 11, 0.8), (660, 520, 8, 0.65),
        (290, 420, 13, 0.85), (760, 410, 12, 0.82), (410, 740, 7, 0.6),
        (600, 830, 11, 0.82), (820, 740, 8, 0.65), (200, 690, 9, 0.7)
    ]
    for (fx, fy, fr, fa) in flakes {
        ctx.setFillColor(NSColor.white.withAlphaComponent(fa).cgColor)
        ctx.fillEllipse(in: CGRect(x: fx - fr, y: fy - fr, width: fr * 2, height: fr * 2))
    }

    // Rolling snow hill at bottom
    let hill = CGMutablePath()
    hill.move(to: CGPoint(x: 80, y: 80))
    hill.addLine(to: CGPoint(x: 80, y: 295))
    hill.addQuadCurve(to: CGPoint(x: 944, y: 270), control: CGPoint(x: 512, y: 370))
    hill.addLine(to: CGPoint(x: 944, y: 80))
    hill.closeSubpath()
    ctx.saveGState()
    ctx.addPath(hill)
    ctx.clip()
    if let snowGrad = CGGradient(colorsSpace: cs, colors: [
        NSColor(red: 0.99, green: 1.0, blue: 1.0, alpha: 1).cgColor,
        NSColor(red: 0.80, green: 0.89, blue: 0.98, alpha: 1).cgColor
    ] as CFArray, locations: [0, 1]) {
        ctx.drawLinearGradient(snowGrad, start: CGPoint(x: 512, y: 350), end: CGPoint(x: 512, y: 96), options: [])
    }
    ctx.restoreGState()

    // Snowman body spheres (base, mid, head)
    func drawSnowSphere(center: CGPoint, radius: CGFloat) {
        ctx.saveGState()
        let path = CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2), transform: nil)
        ctx.addPath(path)
        ctx.clip()
        if let g = CGGradient(colorsSpace: cs, colors: [
            NSColor.white.cgColor,
            NSColor(red: 0.88, green: 0.94, blue: 0.99, alpha: 1).cgColor,
            NSColor(red: 0.72, green: 0.84, blue: 0.96, alpha: 1).cgColor
        ] as CFArray, locations: [0, 0.65, 1]) {
            ctx.drawRadialGradient(
                g,
                startCenter: CGPoint(x: center.x - radius * 0.3, y: center.y + radius * 0.35),
                startRadius: radius * 0.1,
                endCenter: center,
                endRadius: radius * 1.15,
                options: [.drawsAfterEndLocation]
            )
        }
        ctx.restoreGState()
    }

    // Twig arms
    ctx.setStrokeColor(NSColor(red: 0.42, green: 0.25, blue: 0.14, alpha: 1).cgColor)
    ctx.setLineWidth(18)
    ctx.setLineCap(.round)
    ctx.move(to: CGPoint(x: 424, y: 470)); ctx.addLine(to: CGPoint(x: 318, y: 540))
    ctx.move(to: CGPoint(x: 352, y: 518)); ctx.addLine(to: CGPoint(x: 332, y: 562))
    ctx.move(to: CGPoint(x: 600, y: 470)); ctx.addLine(to: CGPoint(x: 706, y: 552))
    ctx.move(to: CGPoint(x: 672, y: 526)); ctx.addLine(to: CGPoint(x: 696, y: 576))
    ctx.strokePath()

    drawSnowSphere(center: CGPoint(x: 512, y: 318), radius: 132)
    drawSnowSphere(center: CGPoint(x: 512, y: 486), radius: 98)
    drawSnowSphere(center: CGPoint(x: 512, y: 626), radius: 74)

    // Coal buttons
    ctx.setFillColor(NSColor(red: 0.12, green: 0.14, blue: 0.18, alpha: 1).cgColor)
    for by in [456.0, 494.0, 532.0] {
        ctx.fillEllipse(in: CGRect(x: 500, y: by - 12, width: 24, height: 24))
    }

    // Crimson Scarf
    ctx.setFillColor(NSColor(red: 0.88, green: 0.16, blue: 0.22, alpha: 1).cgColor)
    let tail = CGPath(roundedRect: CGRect(x: 534, y: 470, width: 38, height: 96), cornerWidth: 14, cornerHeight: 14, transform: nil)
    ctx.addPath(tail); ctx.fillPath()
    let collar = CGPath(roundedRect: CGRect(x: 446, y: 546, width: 132, height: 34), cornerWidth: 16, cornerHeight: 16, transform: nil)
    ctx.addPath(collar); ctx.fillPath()

    // Face: eyes, rosy cheeks, smile, carrot nose
    ctx.setFillColor(NSColor(red: 1.0, green: 0.45, blue: 0.55, alpha: 0.45).cgColor)
    ctx.fillEllipse(in: CGRect(x: 452, y: 602, width: 32, height: 22))
    ctx.fillEllipse(in: CGRect(x: 540, y: 602, width: 32, height: 22))

    ctx.setFillColor(NSColor(red: 0.10, green: 0.11, blue: 0.15, alpha: 1).cgColor)
    ctx.fillEllipse(in: CGRect(x: 476, y: 636, width: 20, height: 20))
    ctx.fillEllipse(in: CGRect(x: 528, y: 636, width: 20, height: 20))

    // Carrot nose
    let nose = CGMutablePath()
    nose.move(to: CGPoint(x: 510, y: 630))
    nose.addLine(to: CGPoint(x: 580, y: 616))
    nose.addLine(to: CGPoint(x: 510, y: 604))
    nose.closeSubpath()
    ctx.setFillColor(NSColor(red: 0.98, green: 0.48, blue: 0.08, alpha: 1).cgColor)
    ctx.addPath(nose); ctx.fillPath()

    // Top hat
    ctx.setFillColor(NSColor(red: 0.12, green: 0.13, blue: 0.17, alpha: 1).cgColor)
    let hatBody = CGPath(roundedRect: CGRect(x: 456, y: 694, width: 112, height: 92), cornerWidth: 14, cornerHeight: 14, transform: nil)
    ctx.addPath(hatBody); ctx.fillPath()
    ctx.setFillColor(NSColor(red: 0.86, green: 0.16, blue: 0.22, alpha: 1).cgColor)
    ctx.fill(CGRect(x: 456, y: 696, width: 112, height: 18))
    ctx.setFillColor(NSColor(red: 0.10, green: 0.11, blue: 0.15, alpha: 1).cgColor)
    let brim = CGPath(roundedRect: CGRect(x: 422, y: 678, width: 180, height: 24), cornerWidth: 12, cornerHeight: 12, transform: nil)
    ctx.addPath(brim); ctx.fillPath()

    // Subtle glass inner border
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.28).cgColor)
    ctx.setLineWidth(6)
    ctx.addPath(squircle)
    ctx.strokePath()

    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, px) in specs {
    if let data = renderIcon(pixelSize: px) {
        try data.write(to: iconsetURL.appendingPathComponent(name))
    }
}
print("Generated iconset at", iconsetURL.path)
