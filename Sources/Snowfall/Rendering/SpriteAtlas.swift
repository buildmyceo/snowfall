import Foundation
import CoreGraphics
import Metal
import AppKit
import simd
import SnowfallCore

enum SpriteID: Int, CaseIterable {
    case topHat = 0
    case santaHat
    case beanie
    case crown
    case earmuffs
    case scarfCollar
    case scarfTail
    case armLeft
    case armRight
    case coalEye
    case blinkEye
    case coalSmile
    case carrotNose
    case sunglasses
    case rosyCheeks
    case pipe
    case candyCane
    case bowtie
    case coalButton
    case splat
    case selectionHalo
    case bulldozerBody
    case bulldozerWheel
    case bulldozerSnowPile
    case bulldozerBeaconGlow
    case miniTruckPaint
    case miniTruckTrim
    case miniTruckWheel
    case ropeSegment
}

final class SpriteAtlas {
    let texture: MTLTexture
    private let cols = 6
    private let rows = 5
    private let tileSize = 256

    init(device: MTLDevice) throws {
        let width = cols * tileSize
        let height = rows * tileSize

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            throw NSError(domain: "Snowfall.SpriteAtlas", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to allocate sprite atlas context"])
        }

        ctx.clear(CGRect(x: 0, y: 0, width: width, height: height))

        // Flip CGContext so (0, 0) is TOP-LEFT with +Y downward, matching Metal texture UV layout directly
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)

        for sprite in SpriteID.allCases {
            let col = sprite.rawValue % cols
            let row = sprite.rawValue / cols
            let originX = CGFloat(col * tileSize)
            let originY = CGFloat(row * tileSize)

            ctx.saveGState()
            ctx.clip(to: CGRect(x: originX, y: originY, width: CGFloat(tileSize), height: CGFloat(tileSize)))
            ctx.translateBy(x: originX, y: originY)
            Self.draw(sprite: sprite, in: ctx, size: CGFloat(tileSize))
            ctx.restoreGState()
        }

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: width,
            height: height,
            mipmapped: true
        )
        desc.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: desc), let data = ctx.data else {
            throw NSError(domain: "Snowfall.SpriteAtlas", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to create Metal atlas texture"])
        }
        tex.replace(
            region: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0,
            withBytes: data,
            bytesPerRow: width * 4
        )

        // Generate mipmaps for buttery-smooth scaling at small and large snowman sizes
        if let queue = device.makeCommandQueue(), let cmd = queue.makeCommandBuffer(), let blit = cmd.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: tex)
            blit.endEncoding()
            cmd.commit()
            cmd.waitUntilCompleted()
        }

        self.texture = tex
    }

    func uvRect(for sprite: SpriteID) -> SIMD4<Float> {
        let col = sprite.rawValue % cols
        let row = sprite.rawValue / cols
        let pad: Float = 2.0
        let w = Float(cols * tileSize)
        let h = Float(rows * tileSize)
        let u0 = (Float(col * tileSize) + pad) / w
        let v0 = (Float(row * tileSize) + pad) / h
        let u1 = (Float((col + 1) * tileSize) - pad) / w
        let v1 = (Float((row + 1) * tileSize) - pad) / h
        return SIMD4<Float>(u0, v0, u1, v1)
    }

    // MARK: - Vector Illustrations (Top-Left Origin, 256x256 tile)

    private static func draw(sprite: SpriteID, in ctx: CGContext, size s: CGFloat) {
        switch sprite {
        case .topHat:
            drawTopHat(ctx, s)
        case .santaHat:
            drawSantaHat(ctx, s)
        case .beanie:
            drawBeanie(ctx, s)
        case .crown:
            drawCrown(ctx, s)
        case .earmuffs:
            drawEarmuffs(ctx, s)
        case .scarfCollar:
            drawScarfCollar(ctx, s)
        case .scarfTail:
            drawScarfTail(ctx, s)
        case .armLeft:
            drawArm(ctx, s, isRight: false)
        case .armRight:
            drawArm(ctx, s, isRight: true)
        case .coalEye:
            drawCoalEye(ctx, s)
        case .blinkEye:
            drawBlinkEye(ctx, s)
        case .coalSmile:
            drawCoalSmile(ctx, s)
        case .carrotNose:
            drawCarrotNose(ctx, s)
        case .sunglasses:
            drawSunglasses(ctx, s)
        case .rosyCheeks:
            drawRosyCheeks(ctx, s)
        case .pipe:
            drawPipe(ctx, s)
        case .candyCane:
            drawCandyCane(ctx, s)
        case .bowtie:
            drawBowtie(ctx, s)
        case .coalButton:
            drawCoalButton(ctx, s)
        case .splat:
            drawSplat(ctx, s)
        case .selectionHalo:
            drawSelectionHalo(ctx, s)
        case .bulldozerBody:
            drawBulldozerBody(ctx, s)
        case .bulldozerWheel:
            drawBulldozerWheel(ctx, s)
        case .bulldozerSnowPile:
            drawBulldozerSnowPile(ctx, s)
        case .bulldozerBeaconGlow:
            drawBulldozerBeaconGlow(ctx, s)
        case .miniTruckPaint:
            drawMiniTruckPaint(ctx, s)
        case .miniTruckTrim:
            drawMiniTruckTrim(ctx, s)
        case .miniTruckWheel:
            drawMiniTruckWheel(ctx, s)
        case .ropeSegment:
            drawRopeSegment(ctx, s)
        }
    }

    private static func drawTopHat(_ ctx: CGContext, _ s: CGFloat) {
        // Crown body
        let body = CGMutablePath()
        body.move(to: CGPoint(x: 68, y: 184))
        body.addLine(to: CGPoint(x: 80, y: 54))
        body.addQuadCurve(to: CGPoint(x: 176, y: 54), control: CGPoint(x: 128, y: 42))
        body.addLine(to: CGPoint(x: 188, y: 184))
        body.closeSubpath()

        ctx.saveGState()
        ctx.addPath(body)
        ctx.clip()
        drawLinearGradient(ctx, from: CGPoint(x: 70, y: 50), to: CGPoint(x: 190, y: 180), colors: [
            NSColor(red: 0.25, green: 0.27, blue: 0.34, alpha: 1).cgColor,
            NSColor(red: 0.11, green: 0.12, blue: 0.16, alpha: 1).cgColor,
            NSColor(red: 0.06, green: 0.07, blue: 0.10, alpha: 1).cgColor
        ])
        // Gloss highlight stripe
        ctx.setFillColor(NSColor(white: 1.0, alpha: 0.14).cgColor)
        ctx.fill(CGRect(x: 92, y: 46, width: 20, height: 140))
        ctx.restoreGState()

        // Crimson ribbon
        let ribbon = CGRect(x: 69, y: 150, width: 118, height: 24)
        ctx.setFillColor(NSColor(red: 0.84, green: 0.16, blue: 0.22, alpha: 1).cgColor)
        ctx.fill(ribbon)
        // Gold buckle
        ctx.setStrokeColor(NSColor(red: 0.96, green: 0.78, blue: 0.24, alpha: 1).cgColor)
        ctx.setLineWidth(5)
        ctx.stroke(CGRect(x: 114, y: 149, width: 28, height: 26))

        // Curved Brim
        let brim = CGPath(roundedRect: CGRect(x: 34, y: 176, width: 188, height: 26), cornerWidth: 13, cornerHeight: 13, transform: nil)
        ctx.setFillColor(NSColor(red: 0.12, green: 0.13, blue: 0.18, alpha: 1).cgColor)
        ctx.addPath(brim)
        ctx.fillPath()
        ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.18).cgColor)
        ctx.setLineWidth(2.5)
        ctx.addPath(brim)
        ctx.strokePath()
    }

    private static func drawSantaHat(_ ctx: CGContext, _ s: CGFloat) {
        // Red cone drooping right
        let cone = CGMutablePath()
        cone.move(to: CGPoint(x: 48, y: 182))
        cone.addCurve(to: CGPoint(x: 162, y: 58), control1: CGPoint(x: 64, y: 84), control2: CGPoint(x: 112, y: 46))
        cone.addCurve(to: CGPoint(x: 214, y: 128), control1: CGPoint(x: 196, y: 66), control2: CGPoint(x: 218, y: 98))
        cone.addCurve(to: CGPoint(x: 196, y: 148), control1: CGPoint(x: 210, y: 144), control2: CGPoint(x: 202, y: 148))
        cone.addCurve(to: CGPoint(x: 184, y: 182), control1: CGPoint(x: 190, y: 148), control2: CGPoint(x: 188, y: 168))
        cone.closeSubpath()

        ctx.saveGState()
        ctx.addPath(cone)
        ctx.clip()
        drawLinearGradient(ctx, from: CGPoint(x: 60, y: 60), to: CGPoint(x: 200, y: 185), colors: [
            NSColor(red: 0.94, green: 0.22, blue: 0.26, alpha: 1).cgColor,
            NSColor(red: 0.72, green: 0.08, blue: 0.13, alpha: 1).cgColor
        ])
        ctx.restoreGState()

        // Fluffy white fur cuff
        for bx in stride(from: 52.0, through: 186.0, by: 22.0) {
            drawSoftSnowCircle(ctx, center: CGPoint(x: bx, y: 182), radius: 22)
        }
        // Dangling pom-pom
        drawSoftSnowCircle(ctx, center: CGPoint(x: 214, y: 132), radius: 22)
    }

    private static func drawBeanie(_ ctx: CGContext, _ s: CGFloat) {
        // Pom-pom
        drawSoftSnowCircle(ctx, center: CGPoint(x: 128, y: 46), radius: 24)

        // Dome
        let dome = CGMutablePath()
        dome.move(to: CGPoint(x: 52, y: 170))
        dome.addCurve(to: CGPoint(x: 204, y: 170), control1: CGPoint(x: 54, y: 52), control2: CGPoint(x: 202, y: 52))
        dome.closeSubpath()

        ctx.saveGState()
        ctx.addPath(dome)
        ctx.clip()
        drawLinearGradient(ctx, from: CGPoint(x: 60, y: 60), to: CGPoint(x: 196, y: 175), colors: [
            NSColor(red: 0.22, green: 0.64, blue: 0.78, alpha: 1).cgColor,
            NSColor(red: 0.12, green: 0.42, blue: 0.56, alpha: 1).cgColor
        ])
        // Cream stripe
        ctx.setFillColor(NSColor(red: 0.98, green: 0.95, blue: 0.88, alpha: 0.92).cgColor)
        ctx.fill(CGRect(x: 40, y: 118, width: 176, height: 18))
        ctx.restoreGState()

        // Ribbed cuff
        let cuffRect = CGRect(x: 44, y: 158, width: 168, height: 38)
        let cuff = CGPath(roundedRect: cuffRect, cornerWidth: 16, cornerHeight: 16, transform: nil)
        ctx.setFillColor(NSColor(red: 0.15, green: 0.48, blue: 0.62, alpha: 1).cgColor)
        ctx.addPath(cuff)
        ctx.fillPath()
        ctx.setStrokeColor(NSColor(red: 0.08, green: 0.28, blue: 0.38, alpha: 0.5).cgColor)
        ctx.setLineWidth(3)
        for rx in stride(from: 62.0, through: 194.0, by: 14.0) {
            ctx.move(to: CGPoint(x: rx, y: 162))
            ctx.addLine(to: CGPoint(x: rx, y: 192))
        }
        ctx.strokePath()
    }

    private static func drawCrown(_ ctx: CGContext, _ s: CGFloat) {
        let crown = CGMutablePath()
        crown.move(to: CGPoint(x: 56, y: 192))
        crown.addLine(to: CGPoint(x: 46, y: 92))
        crown.addLine(to: CGPoint(x: 90, y: 134))
        crown.addLine(to: CGPoint(x: 128, y: 66))
        crown.addLine(to: CGPoint(x: 166, y: 134))
        crown.addLine(to: CGPoint(x: 210, y: 92))
        crown.addLine(to: CGPoint(x: 200, y: 192))
        crown.closeSubpath()

        ctx.saveGState()
        ctx.addPath(crown)
        ctx.clip()
        drawLinearGradient(ctx, from: CGPoint(x: 60, y: 70), to: CGPoint(x: 200, y: 190), colors: [
            NSColor(red: 1.0, green: 0.88, blue: 0.34, alpha: 1).cgColor,
            NSColor(red: 0.88, green: 0.62, blue: 0.10, alpha: 1).cgColor
        ])
        ctx.restoreGState()

        ctx.setStrokeColor(NSColor(red: 0.66, green: 0.42, blue: 0.04, alpha: 1).cgColor)
        ctx.setLineWidth(4)
        ctx.addPath(crown)
        ctx.strokePath()

        // Gems
        let gems: [(CGPoint, NSColor)] = [
            (CGPoint(x: 128, y: 158), NSColor(red: 0.9, green: 0.14, blue: 0.25, alpha: 1)),
            (CGPoint(x: 86, y: 162), NSColor(red: 0.18, green: 0.62, blue: 0.96, alpha: 1)),
            (CGPoint(x: 170, y: 162), NSColor(red: 0.18, green: 0.62, blue: 0.96, alpha: 1))
        ]
        for (pt, col) in gems {
            ctx.setFillColor(col.cgColor)
            ctx.fillEllipse(in: CGRect(x: pt.x - 10, y: pt.y - 10, width: 20, height: 20))
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.75).cgColor)
            ctx.fillEllipse(in: CGRect(x: pt.x - 5, y: pt.y - 6, width: 6, height: 6))
        }
    }

    private static func drawEarmuffs(_ ctx: CGContext, _ s: CGFloat) {
        // Headband arch
        ctx.setStrokeColor(NSColor(red: 0.20, green: 0.22, blue: 0.28, alpha: 1).cgColor)
        ctx.setLineWidth(14)
        ctx.setLineCap(.round)
        ctx.addArc(center: CGPoint(x: 128, y: 154), radius: 90, startAngle: .pi * 1.04, endAngle: -.pi * 0.04, clockwise: false)
        ctx.strokePath()

        // Fuzzy red ear cups
        for cx in [38.0, 218.0] {
            ctx.setFillColor(NSColor(red: 0.86, green: 0.16, blue: 0.24, alpha: 1).cgColor)
            ctx.fillEllipse(in: CGRect(x: cx - 28, y: 126, width: 56, height: 74))
            ctx.setFillColor(NSColor(red: 1.0, green: 0.45, blue: 0.50, alpha: 0.45).cgColor)
            ctx.fillEllipse(in: CGRect(x: cx - 16, y: 138, width: 24, height: 34))
        }
    }

    private static func drawScarfCollar(_ ctx: CGContext, _ s: CGFloat) {
        // Grayscale white-shaded so Metal tintColor styles any colorway!
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 34, y: 92))
        path.addQuadCurve(to: CGPoint(x: 222, y: 92), control: CGPoint(x: 128, y: 126))
        path.addQuadCurve(to: CGPoint(x: 214, y: 156), control: CGPoint(x: 228, y: 126))
        path.addQuadCurve(to: CGPoint(x: 42, y: 156), control: CGPoint(x: 128, y: 186))
        path.addQuadCurve(to: CGPoint(x: 34, y: 92), control: CGPoint(x: 28, y: 126))
        path.closeSubpath()

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        drawLinearGradient(ctx, from: CGPoint(x: 40, y: 90), to: CGPoint(x: 210, y: 170), colors: [
            NSColor(white: 1.0, alpha: 1).cgColor,
            NSColor(white: 0.82, alpha: 1).cgColor
        ])
        // Subtle knit stripe pattern
        ctx.setStrokeColor(NSColor(white: 0.65, alpha: 0.45).cgColor)
        ctx.setLineWidth(6)
        for sx in stride(from: 56.0, through: 204.0, by: 28.0) {
            ctx.move(to: CGPoint(x: sx, y: 96))
            ctx.addLine(to: CGPoint(x: sx - 8, y: 174))
        }
        ctx.strokePath()
        ctx.restoreGState()

        ctx.setStrokeColor(NSColor(white: 0.55, alpha: 0.55).cgColor)
        ctx.setLineWidth(3)
        ctx.addPath(path)
        ctx.strokePath()
    }

    private static func drawScarfTail(_ ctx: CGContext, _ s: CGFloat) {
        // Anchored near top-left/center (128, 34), draping down-right
        let tail = CGMutablePath()
        tail.move(to: CGPoint(x: 102, y: 30))
        tail.addCurve(to: CGPoint(x: 164, y: 210), control1: CGPoint(x: 120, y: 96), control2: CGPoint(x: 154, y: 155))
        tail.addLine(to: CGPoint(x: 106, y: 216))
        tail.addCurve(to: CGPoint(x: 78, y: 42), control1: CGPoint(x: 96, y: 146), control2: CGPoint(x: 82, y: 92))
        tail.closeSubpath()

        ctx.saveGState()
        ctx.addPath(tail)
        ctx.clip()
        drawLinearGradient(ctx, from: CGPoint(x: 80, y: 30), to: CGPoint(x: 160, y: 215), colors: [
            NSColor(white: 0.96, alpha: 1).cgColor,
            NSColor(white: 0.78, alpha: 1).cgColor
        ])
        // Stripes
        ctx.setFillColor(NSColor(white: 0.64, alpha: 0.45).cgColor)
        ctx.fill(CGRect(x: 80, y: 164, width: 100, height: 14))
        ctx.restoreGState()

        // Fringed tassels
        ctx.setStrokeColor(NSColor(white: 0.92, alpha: 1).cgColor)
        ctx.setLineWidth(5)
        ctx.setLineCap(.round)
        for tx in stride(from: 112.0, through: 160.0, by: 11.0) {
            ctx.move(to: CGPoint(x: tx, y: 214))
            ctx.addLine(to: CGPoint(x: tx + 3, y: 238))
        }
        ctx.strokePath()
    }

    private static func drawArm(_ ctx: CGContext, _ s: CGFloat, isRight: Bool) {
        ctx.saveGState()
        if !isRight {
            ctx.translateBy(x: s, y: 0)
            ctx.scaleBy(x: -1, y: 1)
        }
        // Main twig extending from (26, 150) to (214, 92)
        ctx.setStrokeColor(NSColor(red: 0.42, green: 0.26, blue: 0.14, alpha: 1).cgColor)
        ctx.setLineCap(.round)
        ctx.setLineWidth(14)
        ctx.move(to: CGPoint(x: 24, y: 152))
        ctx.addQuadCurve(to: CGPoint(x: 196, y: 98), control: CGPoint(x: 110, y: 138))
        ctx.strokePath()

        // Side twigs
        ctx.setLineWidth(9)
        ctx.move(to: CGPoint(x: 156, y: 112))
        ctx.addLine(to: CGPoint(x: 184, y: 66))
        ctx.move(to: CGPoint(x: 178, y: 104))
        ctx.addLine(to: CGPoint(x: 224, y: 114))
        ctx.move(to: CGPoint(x: 190, y: 100))
        ctx.addLine(to: CGPoint(x: 226, y: 78))
        ctx.strokePath()

        // Subtle warm bark highlight
        ctx.setStrokeColor(NSColor(red: 0.62, green: 0.42, blue: 0.25, alpha: 0.6).cgColor)
        ctx.setLineWidth(4)
        ctx.move(to: CGPoint(x: 34, y: 147))
        ctx.addQuadCurve(to: CGPoint(x: 184, y: 96), control: CGPoint(x: 110, y: 132))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func drawCoalEye(_ ctx: CGContext, _ s: CGFloat) {
        ctx.setFillColor(NSColor(red: 0.10, green: 0.11, blue: 0.15, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: 56, y: 56, width: 144, height: 144))
        ctx.setFillColor(NSColor.white.withAlphaComponent(0.88).cgColor)
        ctx.fillEllipse(in: CGRect(x: 86, y: 80, width: 38, height: 38))
        ctx.fillEllipse(in: CGRect(x: 138, y: 128, width: 16, height: 16))
    }

    private static func drawBlinkEye(_ ctx: CGContext, _ s: CGFloat) {
        ctx.setStrokeColor(NSColor(red: 0.12, green: 0.13, blue: 0.18, alpha: 1).cgColor)
        ctx.setLineWidth(24)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: 56, y: 142))
        ctx.addQuadCurve(to: CGPoint(x: 200, y: 142), control: CGPoint(x: 128, y: 86))
        ctx.strokePath()
    }

    private static func drawCoalSmile(_ ctx: CGContext, _ s: CGFloat) {
        let pts: [CGPoint] = [
            CGPoint(x: 54, y: 108),
            CGPoint(x: 86, y: 138),
            CGPoint(x: 128, y: 150),
            CGPoint(x: 170, y: 138),
            CGPoint(x: 202, y: 108)
        ]
        for pt in pts {
            ctx.setFillColor(NSColor(red: 0.12, green: 0.13, blue: 0.17, alpha: 1).cgColor)
            ctx.fillEllipse(in: CGRect(x: pt.x - 16, y: pt.y - 16, width: 32, height: 32))
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.35).cgColor)
            ctx.fillEllipse(in: CGRect(x: pt.x - 8, y: pt.y - 9, width: 9, height: 9))
        }
    }

    private static func drawCarrotNose(_ ctx: CGContext, _ s: CGFloat) {
        let nose = CGMutablePath()
        nose.move(to: CGPoint(x: 42, y: 102))
        nose.addQuadCurve(to: CGPoint(x: 234, y: 144), control: CGPoint(x: 140, y: 102))
        nose.addQuadCurve(to: CGPoint(x: 42, y: 154), control: CGPoint(x: 134, y: 162))
        nose.addQuadCurve(to: CGPoint(x: 42, y: 102), control: CGPoint(x: 24, y: 128))
        nose.closeSubpath()

        ctx.saveGState()
        ctx.addPath(nose)
        ctx.clip()
        drawLinearGradient(ctx, from: CGPoint(x: 60, y: 100), to: CGPoint(x: 180, y: 160), colors: [
            NSColor(red: 1.0, green: 0.58, blue: 0.12, alpha: 1).cgColor,
            NSColor(red: 0.88, green: 0.34, blue: 0.04, alpha: 1).cgColor
        ])
        ctx.setStrokeColor(NSColor(red: 0.65, green: 0.22, blue: 0.02, alpha: 0.45).cgColor)
        ctx.setLineWidth(4)
        ctx.move(to: CGPoint(x: 84, y: 112)); ctx.addLine(to: CGPoint(x: 86, y: 136))
        ctx.move(to: CGPoint(x: 134, y: 118)); ctx.addLine(to: CGPoint(x: 135, y: 142))
        ctx.move(to: CGPoint(x: 178, y: 128)); ctx.addLine(to: CGPoint(x: 179, y: 144))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func drawSunglasses(_ ctx: CGContext, _ s: CGFloat) {
        // Bridge & frame
        ctx.setFillColor(NSColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1).cgColor)
        let leftLens = CGPath(roundedRect: CGRect(x: 22, y: 94, width: 92, height: 64), cornerWidth: 16, cornerHeight: 16, transform: nil)
        let rightLens = CGPath(roundedRect: CGRect(x: 142, y: 94, width: 92, height: 64), cornerWidth: 16, cornerHeight: 16, transform: nil)
        ctx.addPath(leftLens); ctx.fillPath()
        ctx.addPath(rightLens); ctx.fillPath()
        ctx.fill(CGRect(x: 18, y: 98, width: 220, height: 14))

        // Reflections
        ctx.setStrokeColor(NSColor(red: 0.55, green: 0.88, blue: 1.0, alpha: 0.55).cgColor)
        ctx.setLineWidth(10)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: 42, y: 140)); ctx.addLine(to: CGPoint(x: 74, y: 110))
        ctx.move(to: CGPoint(x: 162, y: 140)); ctx.addLine(to: CGPoint(x: 194, y: 110))
        ctx.strokePath()
    }

    private static func drawRosyCheeks(_ ctx: CGContext, _ s: CGFloat) {
        let color = NSColor(red: 1.0, green: 0.45, blue: 0.54, alpha: 0.55).cgColor
        let clear = NSColor(red: 1.0, green: 0.45, blue: 0.54, alpha: 0.0).cgColor
        for cx in [58.0, 198.0] {
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [color, clear] as CFArray, locations: [0, 1]) {
                ctx.drawRadialGradient(grad, startCenter: CGPoint(x: cx, y: 128), startRadius: 2, endCenter: CGPoint(x: cx, y: 128), endRadius: 42, options: [])
            }
        }
    }

    private static func drawPipe(_ ctx: CGContext, _ s: CGFloat) {
        // Stem + bowl
        ctx.setStrokeColor(NSColor(red: 0.36, green: 0.20, blue: 0.08, alpha: 1).cgColor)
        ctx.setLineWidth(14)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: 42, y: 120))
        ctx.addQuadCurve(to: CGPoint(x: 164, y: 168), control: CGPoint(x: 110, y: 168))
        ctx.strokePath()

        let bowl = CGPath(roundedRect: CGRect(x: 152, y: 126, width: 42, height: 50), cornerWidth: 12, cornerHeight: 12, transform: nil)
        ctx.setFillColor(NSColor(red: 0.44, green: 0.24, blue: 0.10, alpha: 1).cgColor)
        ctx.addPath(bowl)
        ctx.fillPath()

        // Cozy smoke puffs
        for (pt, r, a) in [(CGPoint(x: 174, y: 98), 14.0, 0.45), (CGPoint(x: 186, y: 72), 18.0, 0.32), (CGPoint(x: 170, y: 46), 20.0, 0.2)] {
            ctx.setFillColor(NSColor.white.withAlphaComponent(a).cgColor)
            ctx.fillEllipse(in: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2))
        }
    }

    private static func drawCandyCane(_ ctx: CGContext, _ s: CGFloat) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 112, y: 222))
        path.addLine(to: CGPoint(x: 112, y: 92))
        path.addArc(center: CGPoint(x: 148, y: 92), radius: 36, startAngle: .pi, endAngle: 0, clockwise: false)

        ctx.setLineCap(.round)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(28)
        ctx.addPath(path)
        ctx.strokePath()

        ctx.saveGState()
        let stroked = path.copy(strokingWithWidth: 28, lineCap: .round, lineJoin: .round, miterLimit: 4)
        ctx.addPath(stroked)
        ctx.clip()
        ctx.setStrokeColor(NSColor(red: 0.90, green: 0.12, blue: 0.20, alpha: 1).cgColor)
        ctx.setLineWidth(14)
        for y in stride(from: 30.0, through: 250.0, by: 36.0) {
            ctx.move(to: CGPoint(x: 60, y: y))
            ctx.addLine(to: CGPoint(x: 210, y: y - 40))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func drawBowtie(_ ctx: CGContext, _ s: CGFloat) {
        let left = CGMutablePath()
        left.move(to: CGPoint(x: 128, y: 128))
        left.addLine(to: CGPoint(x: 48, y: 84))
        left.addQuadCurve(to: CGPoint(x: 48, y: 172), control: CGPoint(x: 34, y: 128))
        left.closeSubpath()

        let right = CGMutablePath()
        right.move(to: CGPoint(x: 128, y: 128))
        right.addLine(to: CGPoint(x: 208, y: 84))
        right.addQuadCurve(to: CGPoint(x: 208, y: 172), control: CGPoint(x: 222, y: 128))
        right.closeSubpath()

        ctx.setFillColor(NSColor(red: 0.85, green: 0.14, blue: 0.22, alpha: 1).cgColor)
        ctx.addPath(left); ctx.fillPath()
        ctx.addPath(right); ctx.fillPath()

        // Knot
        ctx.setFillColor(NSColor(red: 0.68, green: 0.08, blue: 0.14, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: 108, y: 106, width: 40, height: 44))
    }

    private static func drawCoalButton(_ ctx: CGContext, _ s: CGFloat) {
        ctx.setFillColor(NSColor(red: 0.12, green: 0.13, blue: 0.18, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: 68, y: 68, width: 120, height: 120))
        ctx.setFillColor(NSColor.white.withAlphaComponent(0.32).cgColor)
        ctx.fillEllipse(in: CGRect(x: 94, y: 90, width: 30, height: 26))
    }

    private static func drawSplat(_ ctx: CGContext, _ s: CGFloat) {
        ctx.setFillColor(NSColor(red: 0.96, green: 0.985, blue: 1.0, alpha: 0.92).cgColor)
        ctx.fillEllipse(in: CGRect(x: 68, y: 68, width: 120, height: 120))
        for k in 0..<10 {
            let a = CGFloat(k) * (.pi * 2.0 / 10.0)
            let dist = (k % 2 == 0) ? 74.0 : 54.0
            let r = (k % 2 == 0) ? 20.0 : 28.0
            let cx = 128.0 + cos(a) * dist
            let cy = 128.0 + sin(a) * dist
            ctx.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        }
    }

    private static func drawSelectionHalo(_ ctx: CGContext, _ s: CGFloat) {
        ctx.setStrokeColor(NSColor(red: 0.45, green: 0.88, blue: 1.0, alpha: 0.95).cgColor)
        ctx.setLineWidth(8)
        ctx.setLineDash(phase: 0, lengths: [18, 14])
        ctx.strokeEllipse(in: CGRect(x: 18, y: 18, width: 220, height: 220))
    }

    // MARK: - Red Snowplow Bulldozer & Corner Cave

    private static func drawBulldozerBody(_ ctx: CGContext, _ s: CGFloat) {
        let navy = NSColor(red: 0.08, green: 0.14, blue: 0.25, alpha: 1).cgColor
        let glass = NSColor(red: 0.09, green: 0.17, blue: 0.27, alpha: 1).cgColor
        let redLight = NSColor(red: 0.98, green: 0.14, blue: 0.29, alpha: 1).cgColor
        let redDark = NSColor(red: 0.80, green: 0.07, blue: 0.21, alpha: 1).cgColor

        // Subtle far-side background wheels
        ctx.setFillColor(NSColor(red: 0.06, green: 0.10, blue: 0.18, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: 42, y: 148, width: 70, height: 70))
        ctx.fillEllipse(in: CGRect(x: 106, y: 158, width: 60, height: 60))

        // Rear bumper & lower chassis rail
        ctx.setFillColor(navy)
        let bumper = CGPath(roundedRect: CGRect(x: 16, y: 176, width: 26, height: 18), cornerWidth: 8, cornerHeight: 8, transform: nil)
        ctx.addPath(bumper); ctx.fillPath()
        ctx.fill(CGRect(x: 36, y: 168, width: 120, height: 22))

        // Rear engine body
        let rearBody = CGMutablePath()
        rearBody.move(to: CGPoint(x: 24, y: 180))
        rearBody.addLine(to: CGPoint(x: 24, y: 128))
        rearBody.addQuadCurve(to: CGPoint(x: 38, y: 114), control: CGPoint(x: 24, y: 116))
        rearBody.addLine(to: CGPoint(x: 78, y: 108))
        rearBody.addLine(to: CGPoint(x: 78, y: 180))
        rearBody.closeSubpath()

        ctx.saveGState()
        ctx.addPath(rearBody); ctx.clip()
        drawLinearGradient(ctx, from: CGPoint(x: 24, y: 108), to: CGPoint(x: 78, y: 180), colors: [redLight, redDark])
        ctx.restoreGState()
        ctx.setStrokeColor(navy); ctx.setLineWidth(4.5)
        ctx.addPath(rearBody); ctx.strokePath()

        // Rear louver vents
        ctx.setFillColor(navy)
        for vx in [54.0, 62.0, 70.0] {
            let vent = CGPath(roundedRect: CGRect(x: vx, y: 124, width: 4.5, height: 22), cornerWidth: 2, cornerHeight: 2, transform: nil)
            ctx.addPath(vent); ctx.fillPath()
        }

        // Front engine nose
        let nose = CGMutablePath()
        nose.move(to: CGPoint(x: 132, y: 180))
        nose.addLine(to: CGPoint(x: 132, y: 124))
        nose.addLine(to: CGPoint(x: 166, y: 128))
        nose.addQuadCurve(to: CGPoint(x: 178, y: 140), control: CGPoint(x: 178, y: 129))
        nose.addLine(to: CGPoint(x: 178, y: 180))
        nose.closeSubpath()

        ctx.saveGState()
        ctx.addPath(nose); ctx.clip()
        drawLinearGradient(ctx, from: CGPoint(x: 132, y: 124), to: CGPoint(x: 178, y: 180), colors: [redLight, redDark])
        ctx.restoreGState()
        ctx.setStrokeColor(navy); ctx.setLineWidth(4.5)
        ctx.addPath(nose); ctx.strokePath()

        // Front louver vents
        ctx.setFillColor(navy)
        for vx in [150.0, 158.0, 166.0] {
            let vent = CGPath(roundedRect: CGRect(x: vx, y: 138, width: 4.5, height: 20), cornerWidth: 2, cornerHeight: 2, transform: nil)
            ctx.addPath(vent); ctx.fillPath()
        }

        // Two roof beacons (behind roof snow edge)
        for bx in [90.0, 124.0] {
            ctx.setFillColor(navy)
            ctx.fill(CGRect(x: bx - 9, y: 54, width: 18, height: 10))
            let dome = CGPath(roundedRect: CGRect(x: bx - 7, y: 40, width: 14, height: 18), cornerWidth: 7, cornerHeight: 7, transform: nil)
            ctx.setFillColor(NSColor(red: 1.0, green: 0.22, blue: 0.36, alpha: 1).cgColor)
            ctx.addPath(dome); ctx.fillPath()
            ctx.setStrokeColor(navy); ctx.setLineWidth(3.5)
            ctx.addPath(dome); ctx.strokePath()
        }

        // Tall cab body
        let cab = CGMutablePath()
        cab.move(to: CGPoint(x: 74, y: 180))
        cab.addLine(to: CGPoint(x: 74, y: 74))
        cab.addQuadCurve(to: CGPoint(x: 84, y: 62), control: CGPoint(x: 74, y: 62))
        cab.addLine(to: CGPoint(x: 132, y: 62))
        cab.addQuadCurve(to: CGPoint(x: 142, y: 72), control: CGPoint(x: 140, y: 62))
        cab.addLine(to: CGPoint(x: 158, y: 128))
        cab.addLine(to: CGPoint(x: 158, y: 180))
        cab.closeSubpath()

        ctx.saveGState()
        ctx.addPath(cab); ctx.clip()
        drawLinearGradient(ctx, from: CGPoint(x: 74, y: 62), to: CGPoint(x: 158, y: 180), colors: [redLight, redDark])
        ctx.restoreGState()
        ctx.setStrokeColor(navy); ctx.setLineWidth(4.5)
        ctx.addPath(cab); ctx.strokePath()

        // Side window
        let sideWin = CGPath(roundedRect: CGRect(x: 84, y: 74, width: 32, height: 60), cornerWidth: 4, cornerHeight: 4, transform: nil)
        ctx.setFillColor(glass)
        ctx.addPath(sideWin); ctx.fillPath()
        ctx.setStrokeColor(navy); ctx.setLineWidth(3.5)
        ctx.addPath(sideWin); ctx.strokePath()

        // Front angled windshield
        let frontWin = CGMutablePath()
        frontWin.move(to: CGPoint(x: 122, y: 74))
        frontWin.addLine(to: CGPoint(x: 134, y: 74))
        frontWin.addLine(to: CGPoint(x: 150, y: 128))
        frontWin.addLine(to: CGPoint(x: 122, y: 128))
        frontWin.closeSubpath()
        ctx.setFillColor(glass)
        ctx.addPath(frontWin); ctx.fillPath()
        ctx.setStrokeColor(navy); ctx.setLineWidth(3.5)
        ctx.addPath(frontWin); ctx.strokePath()

        // Window glass diagonal shine
        ctx.setStrokeColor(NSColor(red: 0.65, green: 0.82, blue: 0.96, alpha: 0.24).cgColor)
        ctx.setLineWidth(5)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: 90, y: 126)); ctx.addLine(to: CGPoint(x: 108, y: 82))
        ctx.move(to: CGPoint(x: 128, y: 122)); ctx.addLine(to: CGPoint(x: 140, y: 84))
        ctx.strokePath()

        // Door handle
        ctx.setFillColor(redLight)
        let handle = CGPath(roundedRect: CGRect(x: 84, y: 142, width: 14, height: 5), cornerWidth: 2, cornerHeight: 2, transform: nil)
        ctx.addPath(handle); ctx.fillPath()
        ctx.setStrokeColor(navy); ctx.setLineWidth(2.2)
        ctx.addPath(handle); ctx.strokePath()

        // Cute snow patches on rear hood & cab roof
        func drawHoodSnow(_ rect: CGRect) {
            let p = CGPath(roundedRect: rect, cornerWidth: rect.height * 0.48, cornerHeight: rect.height * 0.48, transform: nil)
            ctx.setFillColor(NSColor(red: 0.94, green: 0.98, blue: 1.0, alpha: 1).cgColor)
            ctx.addPath(p); ctx.fillPath()
            ctx.setStrokeColor(navy); ctx.setLineWidth(2.5)
            ctx.addPath(p); ctx.strokePath()
        }
        drawHoodSnow(CGRect(x: 24, y: 108, width: 34, height: 11))
        drawHoodSnow(CGRect(x: 92, y: 58, width: 30, height: 10))

        // Curved red plow bucket / blade at front
        let bucket = CGMutablePath()
        bucket.move(to: CGPoint(x: 162, y: 174))
        bucket.addQuadCurve(to: CGPoint(x: 226, y: 186), control: CGPoint(x: 196, y: 172))
        bucket.addQuadCurve(to: CGPoint(x: 232, y: 222), control: CGPoint(x: 242, y: 204))
        bucket.addLine(to: CGPoint(x: 174, y: 222))
        bucket.addQuadCurve(to: CGPoint(x: 162, y: 174), control: CGPoint(x: 152, y: 200))
        bucket.closeSubpath()

        ctx.saveGState()
        ctx.addPath(bucket); ctx.clip()
        drawLinearGradient(ctx, from: CGPoint(x: 162, y: 174), to: CGPoint(x: 232, y: 222), colors: [redLight, redDark])
        ctx.restoreGState()
        ctx.setStrokeColor(navy); ctx.setLineWidth(4.5)
        ctx.addPath(bucket); ctx.strokePath()

        // Angled loader arm connecting cab to bucket
        ctx.setStrokeColor(navy)
        ctx.setLineWidth(17)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: 134, y: 142))
        ctx.addLine(to: CGPoint(x: 168, y: 196))
        ctx.strokePath()
        ctx.setStrokeColor(redLight)
        ctx.setLineWidth(10)
        ctx.move(to: CGPoint(x: 134, y: 142))
        ctx.addLine(to: CGPoint(x: 168, y: 196))
        ctx.strokePath()
    }

    private static func drawBulldozerWheel(_ ctx: CGContext, _ s: CGFloat) {
        let navy = NSColor(red: 0.08, green: 0.14, blue: 0.25, alpha: 1).cgColor
        let tireDark = NSColor(red: 0.12, green: 0.21, blue: 0.34, alpha: 1).cgColor
        let redRim = NSColor(red: 0.96, green: 0.14, blue: 0.29, alpha: 1).cgColor

        // Outer rubber tire
        ctx.setFillColor(tireDark)
        ctx.fillEllipse(in: CGRect(x: 22, y: 22, width: 212, height: 212))
        ctx.setStrokeColor(navy); ctx.setLineWidth(10)
        ctx.strokeEllipse(in: CGRect(x: 24, y: 24, width: 208, height: 208))

        // Red outer rim
        ctx.setFillColor(redRim)
        ctx.fillEllipse(in: CGRect(x: 68, y: 68, width: 120, height: 120))
        ctx.setStrokeColor(navy); ctx.setLineWidth(6)
        ctx.strokeEllipse(in: CGRect(x: 68, y: 68, width: 120, height: 120))

        // Dark recessed wheel well
        ctx.setFillColor(navy)
        ctx.fillEllipse(in: CGRect(x: 84, y: 84, width: 88, height: 88))

        // 6 crimson spokes
        ctx.setStrokeColor(redRim)
        ctx.setLineWidth(10)
        ctx.setLineCap(.round)
        for k in 0..<6 {
            let a = CGFloat(k) * (.pi / 3.0)
            ctx.move(to: CGPoint(x: 128, y: 128))
            ctx.addLine(to: CGPoint(x: 128 + cos(a) * 44, y: 128 + sin(a) * 44))
        }
        ctx.strokePath()

        // Center hub
        ctx.setFillColor(redRim)
        ctx.fillEllipse(in: CGRect(x: 108, y: 108, width: 40, height: 40))
        ctx.setStrokeColor(navy); ctx.setLineWidth(4)
        ctx.strokeEllipse(in: CGRect(x: 108, y: 108, width: 40, height: 40))
    }

    private static func drawBulldozerSnowPile(_ ctx: CGContext, _ s: CGFloat) {
        let navy = NSColor(red: 0.08, green: 0.14, blue: 0.25, alpha: 1).cgColor
        let mound = CGMutablePath()
        mound.move(to: CGPoint(x: 34, y: 208))
        mound.addQuadCurve(to: CGPoint(x: 68, y: 120), control: CGPoint(x: 30, y: 150))
        mound.addQuadCurve(to: CGPoint(x: 132, y: 86), control: CGPoint(x: 102, y: 76))
        mound.addQuadCurve(to: CGPoint(x: 196, y: 136), control: CGPoint(x: 168, y: 92))
        mound.addQuadCurve(to: CGPoint(x: 232, y: 198), control: CGPoint(x: 232, y: 166))
        mound.addQuadCurve(to: CGPoint(x: 34, y: 208), control: CGPoint(x: 130, y: 218))
        mound.closeSubpath()

        ctx.saveGState()
        ctx.addPath(mound); ctx.clip()
        drawLinearGradient(ctx, from: CGPoint(x: 128, y: 84), to: CGPoint(x: 128, y: 212), colors: [
            NSColor.white.cgColor,
            NSColor(red: 0.84, green: 0.93, blue: 1.0, alpha: 1).cgColor
        ])
        ctx.restoreGState()

        ctx.setStrokeColor(navy); ctx.setLineWidth(5)
        ctx.addPath(mound); ctx.strokePath()
    }

    private static func drawBulldozerBeaconGlow(_ ctx: CGContext, _ s: CGFloat) {
        let cs = CGColorSpaceCreateDeviceRGB()
        let inner = NSColor(red: 1.0, green: 0.30, blue: 0.28, alpha: 0.85).cgColor
        let outer = NSColor(red: 1.0, green: 0.20, blue: 0.22, alpha: 0.0).cgColor
        if let grad = CGGradient(colorsSpace: cs, colors: [inner, outer] as CFArray, locations: [0, 1]) {
            ctx.drawRadialGradient(grad, startCenter: CGPoint(x: 128, y: 128), startRadius: 6, endCenter: CGPoint(x: 128, y: 128), endRadius: 118, options: [])
        }
    }

    // MARK: - Colorful Rope Mini-Truck (Paint + Trim + Wheel + Rope)

    private static func drawMiniTruckPaint(_ ctx: CGContext, _ s: CGFloat) {
        let light = NSColor(white: 1.0, alpha: 1).cgColor
        let dark = NSColor(white: 0.80, alpha: 1).cgColor

        // Rear hood
        let rearBody = CGMutablePath()
        rearBody.move(to: CGPoint(x: 24, y: 180))
        rearBody.addLine(to: CGPoint(x: 24, y: 128))
        rearBody.addQuadCurve(to: CGPoint(x: 38, y: 114), control: CGPoint(x: 24, y: 116))
        rearBody.addLine(to: CGPoint(x: 78, y: 108))
        rearBody.addLine(to: CGPoint(x: 78, y: 180))
        rearBody.closeSubpath()
        ctx.saveGState(); ctx.addPath(rearBody); ctx.clip()
        drawLinearGradient(ctx, from: CGPoint(x: 24, y: 108), to: CGPoint(x: 78, y: 180), colors: [light, dark])
        ctx.restoreGState()

        // Front nose
        let nose = CGMutablePath()
        nose.move(to: CGPoint(x: 132, y: 180))
        nose.addLine(to: CGPoint(x: 132, y: 124))
        nose.addLine(to: CGPoint(x: 166, y: 128))
        nose.addQuadCurve(to: CGPoint(x: 178, y: 140), control: CGPoint(x: 178, y: 129))
        nose.addLine(to: CGPoint(x: 178, y: 180))
        nose.closeSubpath()
        ctx.saveGState(); ctx.addPath(nose); ctx.clip()
        drawLinearGradient(ctx, from: CGPoint(x: 132, y: 124), to: CGPoint(x: 178, y: 180), colors: [light, dark])
        ctx.restoreGState()

        // Tall cab
        let cab = CGMutablePath()
        cab.move(to: CGPoint(x: 74, y: 180))
        cab.addLine(to: CGPoint(x: 74, y: 74))
        cab.addQuadCurve(to: CGPoint(x: 84, y: 62), control: CGPoint(x: 74, y: 62))
        cab.addLine(to: CGPoint(x: 132, y: 62))
        cab.addQuadCurve(to: CGPoint(x: 142, y: 72), control: CGPoint(x: 140, y: 62))
        cab.addLine(to: CGPoint(x: 158, y: 128))
        cab.addLine(to: CGPoint(x: 158, y: 180))
        cab.closeSubpath()
        ctx.saveGState(); ctx.addPath(cab); ctx.clip()
        drawLinearGradient(ctx, from: CGPoint(x: 74, y: 62), to: CGPoint(x: 158, y: 180), colors: [light, dark])
        ctx.restoreGState()

        // Plow bucket + arm
        let bucket = CGMutablePath()
        bucket.move(to: CGPoint(x: 162, y: 174))
        bucket.addQuadCurve(to: CGPoint(x: 226, y: 186), control: CGPoint(x: 196, y: 172))
        bucket.addQuadCurve(to: CGPoint(x: 232, y: 222), control: CGPoint(x: 242, y: 204))
        bucket.addLine(to: CGPoint(x: 174, y: 222))
        bucket.addQuadCurve(to: CGPoint(x: 162, y: 174), control: CGPoint(x: 152, y: 200))
        bucket.closeSubpath()
        ctx.saveGState(); ctx.addPath(bucket); ctx.clip()
        drawLinearGradient(ctx, from: CGPoint(x: 162, y: 174), to: CGPoint(x: 232, y: 222), colors: [light, dark])
        ctx.restoreGState()

        ctx.setStrokeColor(light)
        ctx.setLineWidth(11)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: 134, y: 142))
        ctx.addLine(to: CGPoint(x: 168, y: 196))
        ctx.strokePath()
    }

    private static func drawMiniTruckTrim(_ ctx: CGContext, _ s: CGFloat) {
        let navy = NSColor(red: 0.08, green: 0.14, blue: 0.25, alpha: 1).cgColor
        let glass = NSColor(red: 0.09, green: 0.17, blue: 0.27, alpha: 1).cgColor

        // Subtle far-side tires
        ctx.setFillColor(NSColor(red: 0.06, green: 0.10, blue: 0.18, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: 42, y: 148, width: 70, height: 70))
        ctx.fillEllipse(in: CGRect(x: 106, y: 158, width: 60, height: 60))

        // Bumper & chassis
        ctx.setFillColor(navy)
        let bumper = CGPath(roundedRect: CGRect(x: 16, y: 176, width: 26, height: 18), cornerWidth: 8, cornerHeight: 8, transform: nil)
        ctx.addPath(bumper); ctx.fillPath()
        ctx.fill(CGRect(x: 36, y: 168, width: 120, height: 22))

        // Outlines of rear, nose, cab, bucket, arm
        ctx.setStrokeColor(navy); ctx.setLineWidth(5)
        let rearBody = CGMutablePath()
        rearBody.move(to: CGPoint(x: 24, y: 180)); rearBody.addLine(to: CGPoint(x: 24, y: 128))
        rearBody.addQuadCurve(to: CGPoint(x: 38, y: 114), control: CGPoint(x: 24, y: 116))
        rearBody.addLine(to: CGPoint(x: 78, y: 108)); rearBody.addLine(to: CGPoint(x: 78, y: 180)); rearBody.closeSubpath()
        ctx.addPath(rearBody); ctx.strokePath()

        let nose = CGMutablePath()
        nose.move(to: CGPoint(x: 132, y: 180)); nose.addLine(to: CGPoint(x: 132, y: 124))
        nose.addLine(to: CGPoint(x: 166, y: 128))
        nose.addQuadCurve(to: CGPoint(x: 178, y: 140), control: CGPoint(x: 178, y: 129))
        nose.addLine(to: CGPoint(x: 178, y: 180)); nose.closeSubpath()
        ctx.addPath(nose); ctx.strokePath()

        let cab = CGMutablePath()
        cab.move(to: CGPoint(x: 74, y: 180)); cab.addLine(to: CGPoint(x: 74, y: 74))
        cab.addQuadCurve(to: CGPoint(x: 84, y: 62), control: CGPoint(x: 74, y: 62))
        cab.addLine(to: CGPoint(x: 132, y: 62))
        cab.addQuadCurve(to: CGPoint(x: 142, y: 72), control: CGPoint(x: 140, y: 62))
        cab.addLine(to: CGPoint(x: 158, y: 128)); cab.addLine(to: CGPoint(x: 158, y: 180)); cab.closeSubpath()
        ctx.addPath(cab); ctx.strokePath()

        let bucket = CGMutablePath()
        bucket.move(to: CGPoint(x: 162, y: 174))
        bucket.addQuadCurve(to: CGPoint(x: 226, y: 186), control: CGPoint(x: 196, y: 172))
        bucket.addQuadCurve(to: CGPoint(x: 232, y: 222), control: CGPoint(x: 242, y: 204))
        bucket.addLine(to: CGPoint(x: 174, y: 222))
        bucket.addQuadCurve(to: CGPoint(x: 162, y: 174), control: CGPoint(x: 152, y: 200))
        bucket.closeSubpath()
        ctx.addPath(bucket); ctx.strokePath()

        // Side & front glass windows
        let sideWin = CGPath(roundedRect: CGRect(x: 84, y: 74, width: 32, height: 60), cornerWidth: 4, cornerHeight: 4, transform: nil)
        ctx.setFillColor(glass); ctx.addPath(sideWin); ctx.fillPath()
        ctx.setStrokeColor(navy); ctx.setLineWidth(3.5); ctx.addPath(sideWin); ctx.strokePath()

        let frontWin = CGMutablePath()
        frontWin.move(to: CGPoint(x: 122, y: 74)); frontWin.addLine(to: CGPoint(x: 134, y: 74))
        frontWin.addLine(to: CGPoint(x: 150, y: 128)); frontWin.addLine(to: CGPoint(x: 122, y: 128)); frontWin.closeSubpath()
        ctx.setFillColor(glass); ctx.addPath(frontWin); ctx.fillPath()
        ctx.setStrokeColor(navy); ctx.setLineWidth(3.5); ctx.addPath(frontWin); ctx.strokePath()

        ctx.setStrokeColor(NSColor(red: 0.65, green: 0.82, blue: 0.96, alpha: 0.25).cgColor)
        ctx.setLineWidth(5); ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: 90, y: 126)); ctx.addLine(to: CGPoint(x: 108, y: 82))
        ctx.move(to: CGPoint(x: 128, y: 122)); ctx.addLine(to: CGPoint(x: 140, y: 84))
        ctx.strokePath()

        // Louvers
        ctx.setFillColor(navy)
        for vx in [54.0, 62.0, 70.0] {
            ctx.fill(CGRect(x: vx, y: 124, width: 4.5, height: 22))
        }
        for vx in [150.0, 158.0, 166.0] {
            ctx.fill(CGRect(x: vx, y: 138, width: 4.5, height: 20))
        }

        // Rope hook ring on roof at (110, 50)!
        ctx.setStrokeColor(navy); ctx.setLineWidth(6)
        ctx.strokeEllipse(in: CGRect(x: 100, y: 40, width: 20, height: 20))
        ctx.setStrokeColor(NSColor(red: 0.90, green: 0.80, blue: 0.60, alpha: 1).cgColor); ctx.setLineWidth(3)
        ctx.strokeEllipse(in: CGRect(x: 100, y: 40, width: 20, height: 20))

        // Tiny amber beacon on front roof corner
        let dome = CGPath(roundedRect: CGRect(x: 126, y: 46, width: 12, height: 16), cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.setFillColor(NSColor(red: 1.0, green: 0.72, blue: 0.16, alpha: 1).cgColor)
        ctx.addPath(dome); ctx.fillPath()
        ctx.setStrokeColor(navy); ctx.setLineWidth(3); ctx.addPath(dome); ctx.strokePath()

        // Cute snow patch on rear hood
        let snow = CGPath(roundedRect: CGRect(x: 24, y: 108, width: 34, height: 11), cornerWidth: 5, cornerHeight: 5, transform: nil)
        ctx.setFillColor(NSColor(red: 0.95, green: 0.98, blue: 1.0, alpha: 1).cgColor)
        ctx.addPath(snow); ctx.fillPath()
        ctx.setStrokeColor(navy); ctx.setLineWidth(2.5); ctx.addPath(snow); ctx.strokePath()
    }

    private static func drawMiniTruckWheel(_ ctx: CGContext, _ s: CGFloat) {
        let navy = NSColor(red: 0.08, green: 0.14, blue: 0.25, alpha: 1).cgColor
        let tireDark = NSColor(red: 0.12, green: 0.21, blue: 0.34, alpha: 1).cgColor
        let rimWhite = NSColor.white.cgColor

        ctx.setFillColor(tireDark); ctx.fillEllipse(in: CGRect(x: 22, y: 22, width: 212, height: 212))
        ctx.setStrokeColor(navy); ctx.setLineWidth(10); ctx.strokeEllipse(in: CGRect(x: 24, y: 24, width: 208, height: 208))

        ctx.setFillColor(rimWhite); ctx.fillEllipse(in: CGRect(x: 70, y: 70, width: 116, height: 116))
        ctx.setFillColor(navy); ctx.fillEllipse(in: CGRect(x: 86, y: 86, width: 84, height: 84))

        ctx.setStrokeColor(rimWhite); ctx.setLineWidth(10); ctx.setLineCap(.round)
        for k in 0..<6 {
            let a = CGFloat(k) * (.pi / 3.0)
            ctx.move(to: CGPoint(x: 128, y: 128))
            ctx.addLine(to: CGPoint(x: 128 + cos(a) * 42, y: 128 + sin(a) * 42))
        }
        ctx.strokePath()
        ctx.setFillColor(rimWhite); ctx.fillEllipse(in: CGRect(x: 110, y: 110, width: 36, height: 36))
    }

    private static func drawRopeSegment(_ ctx: CGContext, _ s: CGFloat) {
        let navy = NSColor(red: 0.10, green: 0.16, blue: 0.28, alpha: 1).cgColor
        let ropeLight = NSColor(red: 0.94, green: 0.85, blue: 0.66, alpha: 1).cgColor
        let ropeDark = NSColor(red: 0.72, green: 0.58, blue: 0.36, alpha: 1).cgColor

        let rect = CGRect(x: 112, y: 0, width: 32, height: 256)
        ctx.saveGState()
        ctx.clip(to: rect)
        drawLinearGradient(ctx, from: CGPoint(x: 112, y: 128), to: CGPoint(x: 144, y: 128), colors: [ropeLight, ropeDark])
        // Diagonal braided rope twists
        ctx.setStrokeColor(NSColor(red: 0.52, green: 0.38, blue: 0.20, alpha: 0.65).cgColor)
        ctx.setLineWidth(6)
        for ry in stride(from: -16.0, through: 272.0, by: 24.0) {
            ctx.move(to: CGPoint(x: 110, y: ry))
            ctx.addLine(to: CGPoint(x: 146, y: ry + 16))
        }
        ctx.strokePath()
        ctx.restoreGState()

        ctx.setStrokeColor(navy); ctx.setLineWidth(4)
        ctx.move(to: CGPoint(x: 112, y: 0)); ctx.addLine(to: CGPoint(x: 112, y: 256))
        ctx.move(to: CGPoint(x: 144, y: 0)); ctx.addLine(to: CGPoint(x: 144, y: 256))
        ctx.strokePath()
    }

    private static func drawSoftSnowCircle(_ ctx: CGContext, center: CGPoint, radius: CGFloat) {
        ctx.setFillColor(NSColor(red: 0.95, green: 0.97, blue: 1.0, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    private static func drawLinearGradient(_ ctx: CGContext, from: CGPoint, to: CGPoint, colors: [CGColor]) {
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: nil) {
            ctx.drawLinearGradient(grad, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }
}
