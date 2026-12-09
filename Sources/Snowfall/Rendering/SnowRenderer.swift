import Foundation
import Metal
import MetalKit
import simd
import SnowfallCore

struct Uniforms {
    var viewportSize: SIMD2<Float>
    var time: Float
    var scaleFactor: Float
}

struct TerrainVertex {
    var position: SIMD2<Float>
    var uv: SIMD2<Float>
    var edgeFactor: Float
    var kind: Float
}

struct FlakeInstance {
    var center: SIMD2<Float>
    var radius: Float
    var rotation: Float
    var opacity: Float
    var kind: Float
    var depth: Float
    var pad: Float = 0
}

struct SnowballInstance {
    var center: SIMD2<Float>
    var radii: SIMD2<Float>
    var rotation: Float
    var opacity: Float
    var isPreview: Float
    var blush: Float
}

struct SpriteInstance {
    var center: SIMD2<Float>
    var size: SIMD2<Float>
    var rotation: Float
    var opacity: Float
    var pad: SIMD2<Float> = .zero
    var uvRect: SIMD4<Float>
    var tint: SIMD4<Float>
}

@MainActor
final class SnowRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let atlas: SpriteAtlas
    private let sampler: MTLSamplerState

    private let terrainPipeline: MTLRenderPipelineState
    private let flakePipeline: MTLRenderPipelineState
    private let snowballPipeline: MTLRenderPipelineState
    private let spritePipeline: MTLRenderPipelineState

    private let simulation: SnowSimulation
    private let settings: SnowSettings
    private var lastFrameTime: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()
    private var totalTime: Float = 0

    var onFrameTick: ((SnowSimulation) -> Void)?

    // Triple-buffered per-pass GPU buffers so draw calls never overwrite each other in flight
    private let maxFramesInFlight = 3
    private var ringIndex = 0
    private var terrainBuffers: [MTLBuffer?] = [nil, nil, nil]
    private var farFlakeBuffers: [MTLBuffer?] = [nil, nil, nil]
    private var nearFlakeBuffers: [MTLBuffer?] = [nil, nil, nil]
    private var ballBuffers: [MTLBuffer?] = [nil, nil, nil]
    private var preSpriteBuffers: [MTLBuffer?] = [nil, nil, nil]
    private var postSpriteBuffers: [MTLBuffer?] = [nil, nil, nil]

    init(mtkView: MTKView, simulation: SnowSimulation, settings: SnowSettings) throws {
        guard let device = mtkView.device ?? MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            throw NSError(domain: "Snowfall.Renderer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Metal is unavailable"])
        }
        self.device = device
        self.commandQueue = queue
        self.simulation = simulation
        self.settings = settings
        self.atlas = try SpriteAtlas(device: device)

        let library = try device.makeLibrary(source: MetalShaderSource.source, options: nil)

        let samplerDesc = MTLSamplerDescriptor()
        samplerDesc.minFilter = .linear
        samplerDesc.magFilter = .linear
        samplerDesc.mipFilter = .linear
        samplerDesc.sAddressMode = .clampToEdge
        samplerDesc.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDesc) else {
            throw NSError(domain: "Snowfall.Renderer", code: 2, userInfo: nil)
        }
        self.sampler = sampler

        func makePipeline(vertex: String, fragment: String) throws -> MTLRenderPipelineState {
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = library.makeFunction(name: vertex)
            desc.fragmentFunction = library.makeFunction(name: fragment)
            desc.colorAttachments[0].pixelFormat = mtkView.colorPixelFormat
            desc.colorAttachments[0].isBlendingEnabled = true
            desc.colorAttachments[0].rgbBlendOperation = .add
            desc.colorAttachments[0].alphaBlendOperation = .add
            desc.colorAttachments[0].sourceRGBBlendFactor = .one
            desc.colorAttachments[0].sourceAlphaBlendFactor = .one
            desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor: desc)
        }

        self.terrainPipeline = try makePipeline(vertex: "terrainVertex", fragment: "terrainFragment")
        self.flakePipeline = try makePipeline(vertex: "flakeVertex", fragment: "flakeFragment")
        self.snowballPipeline = try makePipeline(vertex: "snowballVertex", fragment: "snowballFragment")
        self.spritePipeline = try makePipeline(vertex: "spriteVertex", fragment: "spriteFragment")

        super.init()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        // Viewport sizing updates smoothly in draw()
    }

    func draw(in view: MTKView) {
        let now = CFAbsoluteTimeGetCurrent()
        let dt = now - lastFrameTime
        lastFrameTime = now
        totalTime += Float(min(dt, 0.05))

        onFrameTick?(simulation)
        simulation.step(dt: dt, settings: settings)

        guard let rpd = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let cmd = commandQueue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: rpd) else {
            return
        }

        let slot = ringIndex
        ringIndex = (ringIndex + 1) % maxFramesInFlight

        let boundsSize = view.bounds.size
        var uniforms = Uniforms(
            viewportSize: SIMD2<Float>(Float(max(1, boundsSize.width)), Float(max(1, boundsSize.height))),
            time: totalTime,
            scaleFactor: Float(view.window?.backingScaleFactor ?? 2.0)
        )

        // 1. Separate far vs near snowflakes
        var farFlakes: [FlakeInstance] = []
        var nearFlakes: [FlakeInstance] = []
        farFlakes.reserveCapacity(simulation.snowflakes.count)
        nearFlakes.reserveCapacity(simulation.snowflakes.count / 2)

        let flakeAlphaScale = Float(simulation.fallingSnowAlpha)
        let quietFullScreen = simulation.isQuietFullScreen(settings: settings)

        if flakeAlphaScale > 0.005 {
            for f in simulation.snowflakes {
                let inst = FlakeInstance(
                    center: SIMD2<Float>(Float(f.x), Float(f.y)),
                    radius: Float(f.radius),
                    rotation: Float(f.rotation),
                    opacity: Float(f.opacity) * flakeAlphaScale,
                    kind: Float(f.kind),
                    depth: Float(f.depth)
                )
                if f.depth <= 0.55 {
                    farFlakes.append(inst)
                } else {
                    nearFlakes.append(inst)
                }
            }
        }

        // Burst & sparkle particles go in near layer
        for p in simulation.burstParticles {
            let lifeFrac = Float(p.age / max(0.01, p.maxAge))
            let alpha: Float = p.landsOnGround
                ? Float(max(0.0, 1.0 - max(0.0, lifeFrac - 0.85) / 0.15)) * 0.96
                : max(0, 1.0 - lifeFrac * lifeFrac)
            nearFlakes.append(FlakeInstance(
                center: SIMD2<Float>(Float(p.x), Float(p.y)),
                radius: Float(p.radius) * (p.isSparkle ? (1.2 + sin(lifeFrac * 9.0) * 0.3) : 1.0),
                rotation: Float(p.age * 3.0),
                opacity: alpha,
                kind: p.isSparkle ? 3.0 : 0.0,
                depth: 0.9
            ))
        }

        // Slingshot trajectory preview dots
        if let aim = simulation.throwAim {
            let pullDist = hypot(aim.start.x - aim.current.x, aim.start.y - aim.current.y)
            if pullDist >= 12.0 {
                for step in 1...10 {
                    let t = Double(step) * 0.06
                    let px = Double(aim.start.x) + Double(aim.velocity.dx) * t
                    let py = Double(aim.start.y) + Double(aim.velocity.dy) * t - 0.5 * 760.0 * t * t
                    nearFlakes.append(FlakeInstance(
                        center: SIMD2<Float>(Float(px), Float(py)),
                        radius: Float(max(2.2, 5.2 - Double(step) * 0.3)),
                        rotation: 0,
                        opacity: Float(0.85 - Double(step) * 0.06),
                        kind: 0,
                        depth: 1.0
                    ))
                }
            }
        }

        // Draw far snowflakes
        drawFlakes(farFlakes, buffer: &farFlakeBuffers[slot], encoder: enc, uniforms: &uniforms)

        // 2. Build & draw terrain (ground snowbank + window snow caps + icicles)
        let terrainVerts = buildTerrainVertices()
        if terrainVerts.count >= 3 {
            var cap = terrainBuffers[slot]?.length ?? 0
            if let buf = uploadBuffer(terrainVerts, existing: &terrainBuffers[slot], capacity: &cap) {
                enc.setRenderPipelineState(terrainPipeline)
                enc.setVertexBuffer(buf, offset: 0, index: 0)
                enc.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                enc.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: terrainVerts.count)
            }
        }

        // 3. Build Snowballs & Snowman spheres + Sprites (cave/bulldozer + arms behind spheres, face/scarf/hat/splats in front)
        var preBodySprites: [SpriteInstance] = []
        var postBodySprites: [SpriteInstance] = []
        preBodySprites.reserveCapacity(simulation.snowmen.count * 3 + 10)
        postBodySprites.reserveCapacity(simulation.snowmen.count * 10 + simulation.splats.count)

        if simulation.hasSnowPlow && settings.enableBulldozer {
            appendBulldozer(into: &preBodySprites)
        }
        if settings.enableBulldozer && simulation.miniTruck.isActive {
            appendMiniRopeTruck(into: &postBodySprites, viewportHeight: Float(boundsSize.height))
        }

        for sp in simulation.splats where !(quietFullScreen && sp.attachedWindowID != nil) {
            let fade = Float(max(0, 1.0 - max(0, sp.age - (sp.maxAge - 1.5)) / 1.5))
            postBodySprites.append(SpriteInstance(
                center: SIMD2<Float>(Float(sp.x), Float(sp.y)),
                size: SIMD2<Float>(Float(sp.radius * 2.1), Float(sp.radius * 2.1)),
                rotation: Float(sp.rotation),
                opacity: fade * 0.92,
                uvRect: atlas.uvRect(for: .splat),
                tint: SIMD4<Float>(1, 1, 1, 1)
            ))
        }

        var allBalls: [SnowballInstance] = []
        for b in simulation.snowballs where !(quietFullScreen && b.attachedWindowID != nil) {
            allBalls.append(SnowballInstance(
                center: SIMD2<Float>(Float(b.x), Float(b.y)),
                radii: SIMD2<Float>(Float(b.radius * b.squashX), Float(b.radius * b.squashY)),
                rotation: Float(b.rotation),
                opacity: 1.0,
                isPreview: 0.0,
                blush: 0.0
            ))
            var curY = b.y + b.radius * 0.78
            for childR in b.stackedChildren {
                let cy = curY + childR * 0.72
                allBalls.append(SnowballInstance(
                    center: SIMD2<Float>(Float(b.x), Float(cy)),
                    radii: SIMD2<Float>(Float(childR * b.squashX), Float(childR * b.squashY)),
                    rotation: Float(b.rotation * 0.6),
                    opacity: 1.0,
                    isPreview: 0.0,
                    blush: 0.0
                ))
                curY = cy + childR * 0.76
            }
        }
        if let preview = simulation.snapPreview {
            allBalls.append(SnowballInstance(
                center: SIMD2<Float>(Float(preview.x), Float(preview.y)),
                radii: SIMD2<Float>(Float(preview.radius), Float(preview.radius)),
                rotation: 0,
                opacity: 0.95,
                isPreview: 1.0,
                blush: 0.0
            ))
        }

        for sm in simulation.snowmen where !(quietFullScreen && sm.attachedWindowID != nil) {
            appendSnowmanLayered(sm, balls: &allBalls, preSprites: &preBodySprites, postSprites: &postBodySprites)
        }

        drawSprites(preBodySprites, buffer: &preSpriteBuffers[slot], encoder: enc, uniforms: &uniforms)
        drawSnowballs(allBalls, buffer: &ballBuffers[slot], encoder: enc, uniforms: &uniforms)
        drawSprites(postBodySprites, buffer: &postSpriteBuffers[slot], encoder: enc, uniforms: &uniforms)

        // 4. Foreground snowflakes & burst particles
        drawFlakes(nearFlakes, buffer: &nearFlakeBuffers[slot], encoder: enc, uniforms: &uniforms)

        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }

    private func appendBulldozer(into sprites: inout [SpriteInstance]) {
        let b = simulation.bulldozer
        guard b.isOnScreen else { return }

        let baseY = Float(simulation.groundBaseY)
        let w = Float(b.spriteWidth)
        let h = Float(b.spriteHeight)
        let dir = Float(b.direction)
        let pitch = Float(b.pitchAngle)
        let center = SIMD2<Float>(Float(b.x), baseY + h * 0.367 + Float(b.bobOffset))

        // Main red cab + hood + plow arm + bucket
        sprites.append(SpriteInstance(
            center: center,
            size: SIMD2<Float>(dir * w, h),
            rotation: pitch,
            opacity: 1.0,
            uvRect: atlas.uvRect(for: .bulldozerBody),
            tint: SIMD4<Float>(1, 1, 1, 1)
        ))

        // Snow heap inside front plow bucket (grows dynamically as snow is collected!)
        if b.scoopSnowAmount > 0.03 {
            let sFrac = Float(0.32 + 0.68 * b.scoopSnowAmount)
            let pileCenter = SIMD2<Float>(
                center.x + dir * w * 0.295,
                center.y - h * 0.275 + (sFrac - 1.0) * h * 0.06 + pitch * w * 0.28
            )
            sprites.append(SpriteInstance(
                center: pileCenter,
                size: SIMD2<Float>(dir * w * 0.30 * sFrac, h * 0.22 * sFrac),
                rotation: pitch,
                opacity: 1.0,
                uvRect: atlas.uvRect(for: .bulldozerSnowPile),
                tint: SIMD4<Float>(1, 1, 1, 1)
            ))
        }

        // Spinning 6-spoke tires (rear & front stay firmly planted on ground)
        let rearWheelPos = SIMD2<Float>(center.x + dir * w * (-0.258), baseY + h * 0.367 + h * (-0.219))
        let frontWheelPos = SIMD2<Float>(center.x + dir * w * (-0.023), baseY + h * 0.367 + h * (-0.242))
        let rearSize = w * 0.285
        let frontSize = w * 0.244
        let rot = Float(b.wheelRotation)

        sprites.append(SpriteInstance(
            center: rearWheelPos,
            size: SIMD2<Float>(rearSize, rearSize),
            rotation: rot,
            opacity: 1.0,
            uvRect: atlas.uvRect(for: .bulldozerWheel),
            tint: SIMD4<Float>(1, 1, 1, 1)
        ))
        sprites.append(SpriteInstance(
            center: frontWheelPos,
            size: SIMD2<Float>(frontSize, frontSize),
            rotation: rot * 1.15,
            opacity: 1.0,
            uvRect: atlas.uvRect(for: .bulldozerWheel),
            tint: SIMD4<Float>(1, 1, 1, 1)
        ))

        // Flashing roof beacon glow
        let pulseA = Float(max(0.0, sin(b.beaconPhase)) * 0.85)
        let pulseB = Float(max(0.0, sin(b.beaconPhase + Double.pi)) * 0.85)
        if pulseA > 0.05 {
            sprites.append(SpriteInstance(
                center: SIMD2<Float>(center.x + dir * w * (-0.148), center.y + h * 0.320),
                size: SIMD2<Float>(w * 0.22, h * 0.22),
                rotation: 0,
                opacity: pulseA,
                uvRect: atlas.uvRect(for: .bulldozerBeaconGlow),
                tint: SIMD4<Float>(1, 1, 1, 1)
            ))
        }
        if pulseB > 0.05 {
            sprites.append(SpriteInstance(
                center: SIMD2<Float>(center.x + dir * w * (-0.016), center.y + h * 0.320),
                size: SIMD2<Float>(w * 0.22, h * 0.22),
                rotation: 0,
                opacity: pulseB,
                uvRect: atlas.uvRect(for: .bulldozerBeaconGlow),
                tint: SIMD4<Float>(1, 1, 1, 1)
            ))
        }
    }

    private func appendMiniRopeTruck(into sprites: inout [SpriteInstance], viewportHeight: Float) {
        let m = simulation.miniTruck
        guard m.isActive else { return }

        let w = Float(m.spriteWidth)
        let h = Float(m.spriteHeight)
        let dir = Float(m.direction)
        let baseY = Float(m.y)
        let center = SIMD2<Float>(Float(m.x), baseY + h * 0.367 + Float(m.bobOffset))
        let paintTint = miniTruckTint(for: m.color)

        // 1. Braided rope stretching from top of screen to mini-truck roof hook!
        let hookX = center.x - dir * w * 0.070
        let hookY = center.y + h * 0.305
        let anchorX = Float(m.ropeAnchorX)
        let anchorY = viewportHeight + 6.0
        let dx = anchorX - hookX
        let dy = max(4.0, anchorY - hookY)
        let ropeLen = hypot(dx, dy)
        let ropeAngle = atan2(-dx, dy)
        sprites.append(SpriteInstance(
            center: SIMD2<Float>((hookX + anchorX) * 0.5, (hookY + anchorY) * 0.5),
            size: SIMD2<Float>(18.0, ropeLen),
            rotation: ropeAngle,
            opacity: 1.0,
            uvRect: atlas.uvRect(for: .ropeSegment),
            tint: SIMD4<Float>(1, 1, 1, 1)
        ))

        // Slight swing tilt matching rope angle
        let tilt = ropeAngle * 0.35

        // 2. Paintable body (tinted Yellow / Teal / Mint / Violet!) + dark trim
        sprites.append(SpriteInstance(
            center: center,
            size: SIMD2<Float>(dir * w, h),
            rotation: tilt,
            opacity: 1.0,
            uvRect: atlas.uvRect(for: .miniTruckPaint),
            tint: paintTint
        ))
        sprites.append(SpriteInstance(
            center: center,
            size: SIMD2<Float>(dir * w, h),
            rotation: tilt,
            opacity: 1.0,
            uvRect: atlas.uvRect(for: .miniTruckTrim),
            tint: SIMD4<Float>(1, 1, 1, 1)
        ))

        // 3. Snow scoop pile in mini blade
        if m.scoopSnowAmount > 0.04 {
            let sFrac = Float(0.36 + 0.74 * m.scoopSnowAmount)
            sprites.append(SpriteInstance(
                center: SIMD2<Float>(center.x + dir * w * 0.315, center.y - h * 0.255 + (sFrac - 1.0) * h * 0.06),
                size: SIMD2<Float>(dir * w * 0.36 * sFrac, h * 0.28 * sFrac),
                rotation: tilt,
                opacity: 1.0,
                uvRect: atlas.uvRect(for: .bulldozerSnowPile),
                tint: SIMD4<Float>(1, 1, 1, 1)
            ))
        }

        // 4. Spinning mini wheels tinted in dark trim + matching color rim
        let rearWheelPos = SIMD2<Float>(center.x + dir * w * (-0.258), baseY + h * 0.367 + h * (-0.219))
        let frontWheelPos = SIMD2<Float>(center.x + dir * w * (-0.023), baseY + h * 0.367 + h * (-0.242))
        let rot = Float(m.wheelRotation)
        sprites.append(SpriteInstance(
            center: rearWheelPos,
            size: SIMD2<Float>(w * 0.285, w * 0.285),
            rotation: rot,
            opacity: 1.0,
            uvRect: atlas.uvRect(for: .miniTruckWheel),
            tint: paintTint
        ))
        sprites.append(SpriteInstance(
            center: frontWheelPos,
            size: SIMD2<Float>(w * 0.244, w * 0.244),
            rotation: rot * 1.15,
            opacity: 1.0,
            uvRect: atlas.uvRect(for: .miniTruckWheel),
            tint: paintTint
        ))

        // 5. Beacon glow
        let pulse = Float(max(0.0, sin(m.beaconPhase)) * 0.78)
        if pulse > 0.05 {
            sprites.append(SpriteInstance(
                center: SIMD2<Float>(center.x + dir * w * 0.015, center.y + h * 0.310),
                size: SIMD2<Float>(w * 0.22, h * 0.22),
                rotation: 0,
                opacity: pulse,
                uvRect: atlas.uvRect(for: .bulldozerBeaconGlow),
                tint: SIMD4<Float>(1.0, 0.85, 0.25, 1.0)
            ))
        }
    }

    private func miniTruckTint(for color: MiniTruckColor) -> SIMD4<Float> {
        switch color {
        case .crimsonRed:  return SIMD4<Float>(0.96, 0.14, 0.28, 1.0)
        case .sunnyYellow: return SIMD4<Float>(1.00, 0.78, 0.14, 1.0)
        }
    }

    // MARK: - Snowman Layered Geometry

    private func appendSnowmanLayered(
        _ sm: Snowman,
        balls: inout [SnowballInstance],
        preSprites: inout [SpriteInstance],
        postSprites: inout [SpriteInstance]
    ) {
        let bounce = sin(sm.bouncePhase) * sm.bounceAmplitude
        let squashX = Float(1.0 - bounce * 0.35)
        let squashY = Float(1.0 + bounce * 0.35)
        let x = Float(sm.x)
        let baseY = Float(sm.y + sm.baseRadius * 0.82 * Double(squashY))
        let midY = baseY + Float((sm.baseRadius * 0.78 + sm.midRadius * 0.72) * Double(squashY))
        let headY = midY + Float((sm.midRadius * 0.76 + sm.headRadius * 0.72) * Double(squashY))

        if sm.isBeingDragged {
            let haloSize = Float(sm.totalHeight * 1.32)
            preSprites.append(SpriteInstance(
                center: SIMD2<Float>(x, Float(sm.y) + Float(sm.totalHeight * 0.5)),
                size: SIMD2<Float>(haloSize, haloSize),
                rotation: totalTime * 0.45,
                opacity: 0.72,
                uvRect: atlas.uvRect(for: .selectionHalo),
                tint: SIMD4<Float>(1, 1, 1, 1)
            ))
        }

        // Waving twig arms (tucked neatly behind mid torso edges)
        let waveAngle = Float(sin(sm.wavePhase) * (0.10 + sm.waveBoost * 0.38))
        let armLen = Float(sm.midRadius * 2.2)
        preSprites.append(SpriteInstance(
            center: SIMD2<Float>(x - Float(sm.midRadius * 1.15), midY + Float(sm.midRadius * 0.25)),
            size: SIMD2<Float>(armLen, armLen),
            rotation: -waveAngle * 0.7,
            opacity: 1.0,
            uvRect: atlas.uvRect(for: .armLeft),
            tint: SIMD4<Float>(1, 1, 1, 1)
        ))
        preSprites.append(SpriteInstance(
            center: SIMD2<Float>(x + Float(sm.midRadius * 1.15), midY + Float(sm.midRadius * 0.25)),
            size: SIMD2<Float>(armLen, armLen),
            rotation: waveAngle,
            opacity: 1.0,
            uvRect: atlas.uvRect(for: .armRight),
            tint: SIMD4<Float>(1, 1, 1, 1)
        ))

        // Candy cane prop held by right arm
        if sm.style.accessory == .candyCane {
            let caneSize = Float(sm.midRadius * 2.3)
            preSprites.append(SpriteInstance(
                center: SIMD2<Float>(x + Float(sm.midRadius * 1.65), midY + Float(sm.midRadius * 0.3)),
                size: SIMD2<Float>(caneSize, caneSize),
                rotation: -0.18 + waveAngle * 0.85,
                opacity: 1.0,
                uvRect: atlas.uvRect(for: .candyCane),
                tint: SIMD4<Float>(1, 1, 1, 1)
            ))
        }

        // 3 Snow spheres
        let blush = Float(sm.blushAmount)
        balls.append(SnowballInstance(
            center: SIMD2<Float>(x, baseY),
            radii: SIMD2<Float>(Float(sm.baseRadius) * squashX, Float(sm.baseRadius) * squashY),
            rotation: 0.2, opacity: 1.0, isPreview: 0, blush: blush
        ))
        balls.append(SnowballInstance(
            center: SIMD2<Float>(x, midY),
            radii: SIMD2<Float>(Float(sm.midRadius) * squashX, Float(sm.midRadius) * squashY),
            rotation: -0.3, opacity: 1.0, isPreview: 0, blush: blush
        ))
        balls.append(SnowballInstance(
            center: SIMD2<Float>(x, headY),
            radii: SIMD2<Float>(Float(sm.headRadius) * squashX, Float(sm.headRadius) * squashY),
            rotation: 0.1, opacity: 1.0, isPreview: 0, blush: blush
        ))

        // Torso buttons
        let btnSize = Float(sm.midRadius * 0.34)
        for offset in [-0.28, 0.12, 0.48] as [Float] {
            postSprites.append(SpriteInstance(
                center: SIMD2<Float>(x, midY + Float(sm.midRadius) * offset),
                size: SIMD2<Float>(btnSize, btnSize),
                rotation: 0,
                opacity: 1.0,
                uvRect: atlas.uvRect(for: .coalButton),
                tint: SIMD4<Float>(1, 1, 1, 1)
            ))
        }

        // Scarf (neck collar + wind-swaying tail!)
        if sm.style.scarf != .none {
            let tint = scarfTint(for: sm.style.scarf)
            let neckY = midY + Float(sm.midRadius * 0.76)
            let tailSize = Float(sm.midRadius * 1.45)
            let tailSway = Float(sin(sm.scarfPhase) * 0.14)
            postSprites.append(SpriteInstance(
                center: SIMD2<Float>(x + Float(sm.headRadius * 0.42), neckY - tailSize * 0.42),
                size: SIMD2<Float>(tailSize * 0.85, tailSize),
                rotation: -0.1 + tailSway,
                opacity: 1.0,
                uvRect: atlas.uvRect(for: .scarfTail),
                tint: tint
            ))
            let collarW = Float(sm.headRadius * 2.1)
            let collarH = Float(sm.headRadius * 1.25)
            postSprites.append(SpriteInstance(
                center: SIMD2<Float>(x, neckY),
                size: SIMD2<Float>(collarW, collarH),
                rotation: 0,
                opacity: 1.0,
                uvRect: atlas.uvRect(for: .scarfCollar),
                tint: tint
            ))
        }

        // Bowtie accessory
        if sm.style.accessory == .bowtie {
            let neckY = midY + Float(sm.midRadius * 0.72)
            let bowSize = Float(sm.headRadius * 1.3)
            postSprites.append(SpriteInstance(
                center: SIMD2<Float>(x, neckY - 2),
                size: SIMD2<Float>(bowSize, bowSize),
                rotation: 0,
                opacity: 1.0,
                uvRect: atlas.uvRect(for: .bowtie),
                tint: SIMD4<Float>(1, 1, 1, 1)
            ))
        }

        // Rosy cheeks
        let hr = Float(sm.headRadius)
        postSprites.append(SpriteInstance(
            center: SIMD2<Float>(x, headY - hr * 0.08),
            size: SIMD2<Float>(hr * 1.75, hr * 1.1),
            rotation: 0,
            opacity: Float(0.65 + sm.blushAmount * 0.35),
            uvRect: atlas.uvRect(for: .rosyCheeks),
            tint: SIMD4<Float>(1, 1, 1, 1)
        ))

        // Eyes (tracking cursor + blinking, or Sunglasses!)
        if sm.style.accessory == .sunglasses {
            postSprites.append(SpriteInstance(
                center: SIMD2<Float>(x + Float(sm.lookOffsetX * 0.5), headY + hr * 0.22 + Float(sm.lookOffsetY * 0.4)),
                size: SIMD2<Float>(hr * 1.75, hr * 1.2),
                rotation: 0,
                opacity: 1.0,
                uvRect: atlas.uvRect(for: .sunglasses),
                tint: SIMD4<Float>(1, 1, 1, 1)
            ))
        } else {
            let eyeSprite: SpriteID = sm.isBlinking ? .blinkEye : .coalEye
            let eyeSize = hr * (sm.isBlinking ? 0.46 : 0.34)
            let eyeXOffset = hr * 0.36
            let eyeY = headY + hr * 0.24 + Float(sm.lookOffsetY)
            let lx = Float(sm.lookOffsetX)
            postSprites.append(SpriteInstance(
                center: SIMD2<Float>(x - eyeXOffset + lx, eyeY),
                size: SIMD2<Float>(eyeSize, eyeSize),
                rotation: 0,
                opacity: 1.0,
                uvRect: atlas.uvRect(for: eyeSprite),
                tint: SIMD4<Float>(1, 1, 1, 1)
            ))
            postSprites.append(SpriteInstance(
                center: SIMD2<Float>(x + eyeXOffset + lx, eyeY),
                size: SIMD2<Float>(eyeSize, eyeSize),
                rotation: 0,
                opacity: 1.0,
                uvRect: atlas.uvRect(for: eyeSprite),
                tint: SIMD4<Float>(1, 1, 1, 1)
            ))
        }

        // Coal smile
        postSprites.append(SpriteInstance(
            center: SIMD2<Float>(x, headY - hr * 0.25),
            size: SIMD2<Float>(hr * 1.05, hr * 0.9),
            rotation: 0,
            opacity: 1.0,
            uvRect: atlas.uvRect(for: .coalSmile),
            tint: SIMD4<Float>(1, 1, 1, 1)
        ))

        // Carrot nose
        postSprites.append(SpriteInstance(
            center: SIMD2<Float>(x + hr * 0.32 + Float(sm.lookOffsetX * 0.4), headY - hr * 0.02 + Float(sm.lookOffsetY * 0.3)),
            size: SIMD2<Float>(hr * 1.25, hr * 0.82),
            rotation: -0.06,
            opacity: 1.0,
            uvRect: atlas.uvRect(for: .carrotNose),
            tint: SIMD4<Float>(1, 1, 1, 1)
        ))

        // Pipe
        if sm.style.accessory == .rosyPipe {
            postSprites.append(SpriteInstance(
                center: SIMD2<Float>(x + hr * 0.72, headY - hr * 0.36),
                size: SIMD2<Float>(hr * 1.35, hr * 1.35),
                rotation: 0,
                opacity: 1.0,
                uvRect: atlas.uvRect(for: .pipe),
                tint: SIMD4<Float>(1, 1, 1, 1)
            ))
        }

        // Hat
        if sm.style.hat != .none {
            let hatSprite: SpriteID
            let hatScale: Float
            let hatOffsetY: Float
            switch sm.style.hat {
            case .none:
                return
            case .topHat:
                hatSprite = .topHat; hatScale = 2.4; hatOffsetY = hr * 1.15
            case .santaHat:
                hatSprite = .santaHat; hatScale = 2.45; hatOffsetY = hr * 1.02
            case .beanie:
                hatSprite = .beanie; hatScale = 2.25; hatOffsetY = hr * 0.95
            case .crown:
                hatSprite = .crown; hatScale = 1.9; hatOffsetY = hr * 1.02
            case .earmuffs:
                hatSprite = .earmuffs; hatScale = 2.35; hatOffsetY = hr * 0.14
            }
            let sz = hr * hatScale
            postSprites.append(SpriteInstance(
                center: SIMD2<Float>(x, headY + hatOffsetY),
                size: SIMD2<Float>(sz, sz),
                rotation: Float(sin(sm.bouncePhase) * sm.bounceAmplitude * 0.25),
                opacity: 1.0,
                uvRect: atlas.uvRect(for: hatSprite),
                tint: SIMD4<Float>(1, 1, 1, 1)
            ))
        }
    }

    private func scarfTint(for style: ScarfStyle) -> SIMD4<Float> {
        switch style {
        case .none: return SIMD4<Float>(1, 1, 1, 0)
        case .crimson: return SIMD4<Float>(0.90, 0.18, 0.24, 1)
        case .glacier: return SIMD4<Float>(0.22, 0.68, 0.96, 1)
        case .evergreen: return SIMD4<Float>(0.18, 0.64, 0.36, 1)
        case .golden: return SIMD4<Float>(0.96, 0.74, 0.22, 1)
        }
    }

    // MARK: - Terrain Vertex Generation

    private func buildTerrainVertices() -> [TerrainVertex] {
        var verts: [TerrainVertex] = []
        let gCount = simulation.groundHeights.count
        verts.reserveCapacity(gCount * 6 + 1500)

        // 1. Ground snowbank
        let baseY = Float(simulation.groundBaseY)
        let gStep = Float(simulation.groundStep)
        var anyGround = false
        for h in simulation.groundHeights where h > 0.2 {
            anyGround = true; break
        }
        if anyGround && gCount >= 2 {
            for i in 0..<(gCount - 1) {
                let x0 = Float(i) * gStep
                let x1 = Float(i + 1) * gStep
                let h0 = simulation.groundHeights[i]
                let h1 = simulation.groundHeights[i + 1]
                if h0 < 0.05 && h1 < 0.05 { continue }

                let b0 = TerrainVertex(position: SIMD2(x0, baseY), uv: SIMD2(0, 0), edgeFactor: 0.0, kind: 0)
                let t0 = TerrainVertex(position: SIMD2(x0, baseY + h0), uv: SIMD2(0, 1), edgeFactor: 1.0, kind: 0)
                let b1 = TerrainVertex(position: SIMD2(x1, baseY), uv: SIMD2(1, 0), edgeFactor: 0.0, kind: 0)
                let t1 = TerrainVertex(position: SIMD2(x1, baseY + h1), uv: SIMD2(1, 1), edgeFactor: 1.0, kind: 0)

                verts.append(b0); verts.append(b1); verts.append(t0)
                verts.append(t0); verts.append(b1); verts.append(t1)
            }
        }

        // 2. Window-top snow caps + hanging icicles
        if settings.layerMode == .overWindows && settings.accumulateOnWindows && !simulation.isQuietFullScreen(settings: settings) {
            for wid in simulation.orderedWindowIDs {
                guard let ledge = simulation.windowLedges[wid], ledge.heights.count >= 2 else { continue }
                let topY = Float(ledge.frame.maxY)
                let minX = Float(ledge.frame.minX)
                let step = Float(ledge.step)

                for i in 0..<(ledge.heights.count - 1) {
                    let h0 = ledge.heights[i]
                    let h1 = ledge.heights[i + 1]
                    if h0 < 0.25 && h1 < 0.25 { continue }

                    let x0 = minX + Float(i) * step
                    let x1 = minX + Float(i + 1) * step
                    let midX = Double((x0 + x1) * 0.5)
                    guard ledge.visibleSpans.contains(where: { midX >= $0.minX && midX <= $0.maxX }) else { continue }

                    let b0 = TerrainVertex(position: SIMD2(x0, topY - 1.5), uv: SIMD2(0, 0), edgeFactor: 0.05, kind: 0)
                    let t0 = TerrainVertex(position: SIMD2(x0, topY + h0), uv: SIMD2(0, 1), edgeFactor: 1.0, kind: 0)
                    let b1 = TerrainVertex(position: SIMD2(x1, topY - 1.5), uv: SIMD2(1, 0), edgeFactor: 0.05, kind: 0)
                    let t1 = TerrainVertex(position: SIMD2(x1, topY + h1), uv: SIMD2(1, 1), edgeFactor: 1.0, kind: 0)

                    verts.append(b0); verts.append(b1); verts.append(t0)
                    verts.append(t0); verts.append(b1); verts.append(t1)

                    // Hanging icicle if enabled and snow is thick enough
                    if settings.showIcicles && h0 > 3.5 && i < ledge.icicleLengths.count {
                        let seed = ledge.icicleLengths[i]
                        if seed > 0.1 {
                            let icicleH = min(20.0, h0 * 1.45 * seed)
                            if icicleH > 3.0 {
                                let w = step * (0.45 + seed * 0.35)
                                let ix0 = x0
                                let ix1 = x0 + w
                                let ixMid = x0 + w * 0.5
                                let root0 = TerrainVertex(position: SIMD2(ix0, topY - 0.5), uv: SIMD2(0, 1), edgeFactor: 1.0, kind: 1)
                                let root1 = TerrainVertex(position: SIMD2(ix1, topY - 0.5), uv: SIMD2(1, 1), edgeFactor: 1.0, kind: 1)
                                let tip = TerrainVertex(position: SIMD2(ixMid, topY - 0.5 - icicleH), uv: SIMD2(0.5, 0), edgeFactor: 0.0, kind: 1)
                                verts.append(root0); verts.append(root1); verts.append(tip)
                            }
                        }
                    }
                }
            }
        }

        return verts
    }

    // MARK: - GPU Draw Helpers

    private func drawFlakes(_ items: [FlakeInstance], buffer: inout MTLBuffer?, encoder: MTLRenderCommandEncoder, uniforms: inout Uniforms) {
        guard !items.isEmpty else { return }
        var cap = buffer?.length ?? 0
        guard let buf = uploadBuffer(items, existing: &buffer, capacity: &cap) else { return }
        encoder.setRenderPipelineState(flakePipeline)
        encoder.setVertexBuffer(buf, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: items.count)
    }

    private func drawSnowballs(_ items: [SnowballInstance], buffer: inout MTLBuffer?, encoder: MTLRenderCommandEncoder, uniforms: inout Uniforms) {
        guard !items.isEmpty else { return }
        var cap = buffer?.length ?? 0
        guard let buf = uploadBuffer(items, existing: &buffer, capacity: &cap) else { return }
        encoder.setRenderPipelineState(snowballPipeline)
        encoder.setVertexBuffer(buf, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: items.count)
    }

    private func drawSprites(_ items: [SpriteInstance], buffer: inout MTLBuffer?, encoder: MTLRenderCommandEncoder, uniforms: inout Uniforms) {
        guard !items.isEmpty else { return }
        var cap = buffer?.length ?? 0
        guard let buf = uploadBuffer(items, existing: &buffer, capacity: &cap) else { return }
        encoder.setRenderPipelineState(spritePipeline)
        encoder.setVertexBuffer(buf, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentTexture(atlas.texture, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: items.count)
    }

    private func uploadBuffer<T>(_ array: [T], existing: inout MTLBuffer?, capacity: inout Int) -> MTLBuffer? {
        let needed = array.count * MemoryLayout<T>.stride
        guard needed > 0 else { return nil }
        if existing == nil || capacity < needed {
            let alloc = max(needed, 4096)
            existing = device.makeBuffer(length: alloc, options: [.storageModeShared])
            capacity = alloc
        }
        guard let buf = existing else { return nil }
        array.withUnsafeBytes { ptr in
            if let base = ptr.baseAddress {
                memcpy(buf.contents(), base, needed)
            }
        }
        return buf
    }
}
