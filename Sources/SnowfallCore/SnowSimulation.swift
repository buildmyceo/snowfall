import Foundation
import CoreGraphics

public struct SnapPreview {
    public let targetBallID: UUID
    public let x: Double
    public let y: Double
    public let radius: Double
}

public struct ThrowAimPreview {
    public let start: CGPoint
    public let current: CGPoint
    public let velocity: CGVector
}

public final class SnowSimulation {
    public private(set) var screenSize: CGSize
    public private(set) var groundBaseY: Double
    public let groundStep: Double = 4.0
    public let maxGroundHeight: Double = 68.0
    public let maxLedgeHeight: Double = 32.0
    public let breakImpactSpeed: Double = 400.0

    public private(set) var groundHeights: [Float] = []
    public private(set) var snowflakes: [Snowflake] = []
    public private(set) var windowLedges: [UInt32: WindowSnowLedge] = [:]
    public private(set) var orderedWindowIDs: [UInt32] = []
    public private(set) var snowballs: [Snowball] = []
    public private(set) var snowmen: [Snowman] = []
    public private(set) var splats: [SnowSplat] = []
    public private(set) var burstParticles: [BurstParticle] = []

    public private(set) var snapPreview: SnapPreview?
    public private(set) var throwAim: ThrowAimPreview?

    public var isScreenFullScreen: Bool = false
    public private(set) var fallingSnowAlpha: Double = 1.0
    public let hasSnowPlow: Bool
    public var bulldozer = SnowBulldozer()
    public var miniTruck = MiniRopeTruck()

    public var currentCursorPoint: CGPoint?
    private var prevCursorPoint: CGPoint?
    private var cursorVelocity: CGVector = .zero

    private var elapsedTime: Double = 0
    private var gustOffset: Double = 0
    private var gustTarget: Double = 0
    private var gustTimer: Double = 3.0

    private var draggedSnowmanID: UUID?
    private var draggedSnowballID: UUID?
    private var isBrushing: Bool = false
    private var dragOffset: CGVector = .zero
    private var lastDragPoint: CGPoint = .zero
    private var lastDragVelocity: CGVector = .zero

    public var isDragging: Bool {
        draggedSnowmanID != nil || draggedSnowballID != nil || isBrushing
    }

    public var onSnowmenChanged: (([Snowman]) -> Void)?
    public var onSelectSnowman: ((UUID?) -> Void)?

    public init(screenSize: CGSize, groundBaseY: Double = 0, initialSnowmen: [Snowman] = [], hasSnowPlow: Bool = false) {
        self.screenSize = screenSize
        self.groundBaseY = groundBaseY
        self.snowmen = initialSnowmen
        self.hasSnowPlow = hasSnowPlow
        rebuildGroundGrid(seedStarterSnow: true)
        seedInitialSnowflakes(count: 260)
    }

    public func updateScreenGeometry(size: CGSize, groundBaseY: Double) {
        let oldCount = groundHeights.count
        self.screenSize = size
        self.groundBaseY = groundBaseY
        let targetCount = max(2, Int(ceil(size.width / groundStep)) + 1)
        if targetCount != oldCount {
            var next = [Float](repeating: 0, count: targetCount)
            for i in 0..<min(oldCount, targetCount) {
                next[i] = groundHeights[i]
            }
            groundHeights = next
        }
        // Clamp snowmen inside screen
        for i in snowmen.indices {
            snowmen[i].x = min(max(30, snowmen[i].x), max(30, size.width - 30))
            if snowmen[i].attachedWindowID == nil {
                snowmen[i].y = max(groundBaseY, snowmen[i].y)
            }
        }
    }

    public func setSnowmen(_ loaded: [Snowman]) {
        self.snowmen = loaded
    }

    private func rebuildGroundGrid(seedStarterSnow: Bool) {
        let count = max(2, Int(ceil(screenSize.width / groundStep)) + 1)
        groundHeights = [Float](repeating: 0, count: count)
        if seedStarterSnow {
            for i in 0..<count {
                let t = Double(i) / Double(max(1, count - 1))
                // Deep plush starter snowbank (14..27pt) so snow and clearing look clear & substantial
                let h = 20.0 + sin(t * Double.pi * 5.0) * 4.5 + cos(t * Double.pi * 11.0) * 2.2
                groundHeights[i] = Float(max(10.0, h))
            }
        }
    }

    private func seedInitialSnowflakes(count: Int) {
        snowflakes.removeAll(keepingCapacity: true)
        for _ in 0..<count {
            snowflakes.append(makeSnowflake(spawnAtTop: false))
        }
    }

    private func makeSnowflake(spawnAtTop: Bool) -> Snowflake {
        let depth = Double.random(in: 0.0...1.0)
        let isTinyFlurry = Double.random(in: 0...1) < 0.25
        let isCrystal = !isTinyFlurry && depth > 0.42 && Double.random(in: 0...1) < 0.28
        let isBokeh = !isTinyFlurry && depth > 0.78 && !isCrystal && Double.random(in: 0...1) < 0.45
        let baseRadius: Double
        if isTinyFlurry {
            baseRadius = 1.2 + depth * 1.4
        } else if isBokeh {
            baseRadius = 4.5 + depth * 5.5
        } else if isCrystal {
            baseRadius = 3.2 + depth * 4.4
        } else {
            baseRadius = 1.6 + depth * 3.1
        }
        let vy = -(28.0 + depth * 64.0 + Double.random(in: -6...10))
        let x = Double.random(in: -40...(screenSize.width + 40))
        let y = spawnAtTop ? (screenSize.height + Double.random(in: 4...60)) : Double.random(in: 0...screenSize.height)
        return Snowflake(
            x: x,
            y: y,
            vx: Double.random(in: -8...8),
            vy: vy,
            radius: baseRadius,
            depth: depth,
            flutterPhase: Double.random(in: 0...(Double.pi * 2)),
            flutterSpeed: Double.random(in: 1.2...3.1),
            flutterAmp: 10.0 + (1.0 - depth) * 14.0,
            rotation: Double.random(in: 0...(Double.pi * 2)),
            spinSpeed: Double.random(in: -1.6...1.6),
            opacity: isBokeh ? Double.random(in: 0.28...0.52) : (0.45 + depth * 0.52),
            kind: isCrystal ? 1 : (isBokeh ? 2 : 0)
        )
    }

    // MARK: - Window Ledges

    public func syncTrackedWindows(
        _ tracked: [TrackedWindow],
        allowAccumulation: Bool,
        pollDt: Double = 0.033,
        isFreshPoll: Bool = true
    ) {
        guard allowAccumulation else {
            // If window snow disabled (e.g., behindWindows mode), detach window snowmen & shed snow
            if !windowLedges.isEmpty {
                for (_, ledge) in windowLedges {
                    shedLedgeSnow(ledge, burstScale: 0.75)
                }
                windowLedges.removeAll()
                orderedWindowIDs.removeAll()
                detachAllWindowEntities()
            }
            return
        }

        let safePollDt = min(0.12, max(0.006, pollDt))
        let incomingMap = Dictionary(uniqueKeysWithValues: tracked.map { ($0.windowID, $0) })
        orderedWindowIDs = tracked.map(\.windowID)

        // Update existing or create new
        for win in tracked {
            if var existing = windowLedges[win.windowID] {
                if isFreshPoll {
                    let dx = Double(win.cocoaFrame.minX - existing.frame.minX)
                    let dy = Double(win.cocoaFrame.maxY - existing.frame.maxY)
                    let vx = dx / safePollDt
                    let vy = dy / safePollDt
                    let speed = hypot(vx, vy)
                    let moved = abs(dx) > 0.25 || abs(dy) > 0.25

                    // Smoothly accumulate shake energy on rapid drags OR back-and-forth direction reversals
                    let reversedX = (vx * existing.prevVx) < -9000.0
                    let reversedY = (vy * existing.prevVy) < -9000.0
                    let reversalBoost = (reversedX || reversedY) ? 0.70 : 0.0
                    let speedSignal = max(0.0, (speed - 150.0) / 420.0)
                    let impulse = min(1.5, speedSignal + reversalBoost)

                    if impulse > existing.shakeEnergy {
                        existing.shakeEnergy += (impulse - existing.shakeEnergy) * min(1.0, safePollDt * 22.0)
                    } else {
                        existing.shakeEnergy *= max(0.0, 1.0 - safePollDt * 4.5)
                    }
                    existing.prevVx = vx
                    existing.prevVy = vy

                    if existing.shakeEnergy > 0.06 {
                        applyWindowShake(&existing, newFrame: win.cocoaFrame, visibleSpans: win.visibleTopSpans, vx: vx, vy: vy, pollDt: safePollDt)
                    }

                    if moved {
                        translateWindowAttachments(windowID: win.windowID, newFrame: win.cocoaFrame)
                    }
                }

                // Resize height array if window width changed
                let targetCount = max(2, Int(ceil(Double(win.cocoaFrame.width) / existing.step)) + 1)
                if targetCount != existing.heights.count {
                    var nextH = [Float](repeating: 0, count: targetCount)
                    var nextI = [Float](repeating: 0, count: targetCount)
                    for i in 0..<min(existing.heights.count, targetCount) {
                        nextH[i] = existing.heights[i]
                        nextI[i] = existing.icicleLengths[i]
                    }
                    existing.heights = nextH
                    existing.icicleLengths = nextI
                }

                existing.frame = win.cocoaFrame
                existing.visibleSpans = win.visibleTopSpans
                existing.missingFrames = 0
                windowLedges[win.windowID] = existing
            } else {
                let step = 6.0
                let count = max(2, Int(ceil(Double(win.cocoaFrame.width) / step)) + 1)
                var icicleSeeds = [Float](repeating: 0, count: count)
                for i in 0..<count {
                    // Cluster icicles organically along window tops
                    let wave = sin(Double(i) * 0.72) + cos(Double(i) * 1.41)
                    icicleSeeds[i] = wave > 0.45 ? Float.random(in: 0.35...1.0) : 0.0
                }
                windowLedges[win.windowID] = WindowSnowLedge(
                    windowID: win.windowID,
                    frame: win.cocoaFrame,
                    visibleSpans: win.visibleTopSpans,
                    heights: [Float](repeating: 0, count: count),
                    icicleLengths: icicleSeeds,
                    step: step,
                    missingFrames: 0
                )
            }
        }

        // Remove disappeared windows
        let missingIDs = windowLedges.keys.filter { incomingMap[$0] == nil }
        for id in missingIDs {
            if var ledge = windowLedges[id] {
                ledge.missingFrames += 1
                if ledge.missingFrames >= 2 {
                    shedLedgeSnow(ledge, burstScale: 1.0)
                    windowLedges.removeValue(forKey: id)
                    detachWindowEntities(windowID: id)
                } else {
                    windowLedges[id] = ledge
                }
            }
        }
    }

    private func applyWindowShake(
        _ ledge: inout WindowSnowLedge,
        newFrame: CGRect,
        visibleSpans: [(minX: Double, maxX: Double)],
        vx: Double,
        vy: Double,
        pollDt: Double
    ) {
        // Gently slosh snow laterally along the ledge so shedding looks fluid
        if ledge.heights.count >= 3 {
            var sloshed = ledge.heights
            let sloshK: Float = 0.12
            for i in 1..<(ledge.heights.count - 1) {
                let avg = (ledge.heights[i - 1] + ledge.heights[i + 1]) * 0.5
                sloshed[i] = ledge.heights[i] + (avg - ledge.heights[i]) * sloshK
            }
            ledge.heights = sloshed
        }

        let shedRate = min(0.28, Float(ledge.shakeEnergy * pollDt * 2.35))
        var droppedSamples: [(x: Double, y: Double)] = []
        var totalDrop: Float = 0

        for i in ledge.heights.indices where ledge.heights[i] > 0.35 {
            let wx = Double(newFrame.minX) + Double(i) * ledge.step
            guard visibleSpans.contains(where: { wx >= $0.minX && wx <= $0.maxX }) else { continue }
            let cur = ledge.heights[i]
            let drop = cur * shedRate
            ledge.heights[i] = max(0, cur - drop)
            if drop > 0.01 {
                totalDrop += drop
                droppedSamples.append((wx, Double(newFrame.maxY) + Double(ledge.heights[i]) + 1.0))
            }
        }

        // Subtle wobble & wave on attached snowmen
        for sIdx in snowmen.indices where snowmen[sIdx].attachedWindowID == ledge.windowID && !snowmen[sIdx].isBeingDragged {
            snowmen[sIdx].bounceAmplitude = max(snowmen[sIdx].bounceAmplitude, min(0.18, ledge.shakeEnergy * 0.14))
            snowmen[sIdx].waveBoost = max(snowmen[sIdx].waveBoost, min(0.75, ledge.shakeEnergy * 0.55))
        }

        guard totalDrop > 0.01, !droppedSamples.isEmpty else { return }
        ledge.shedCarry += Double(totalDrop)
        let threshold = 0.85
        let spawnCount = min(22, Int(floor(ledge.shedCarry / threshold)))
        guard spawnCount > 0 else { return }
        ledge.shedCarry -= Double(spawnCount) * threshold

        let throwVx = max(-240.0, min(240.0, vx * 0.30))
        let throwVy = max(-45.0, min(80.0, vy * 0.18))
        let amountPerFlake = min(1.8, (totalDrop * 0.38) / Float(spawnCount))

        for k in 0..<spawnCount {
            let idx = min(droppedSamples.count - 1, (k * droppedSamples.count) / spawnCount + Int.random(in: 0...max(0, droppedSamples.count / max(1, spawnCount))))
            let sample = droppedSamples[idx]
            burstParticles.append(BurstParticle(
                x: sample.x + Double.random(in: -10...10),
                y: sample.y + Double.random(in: -2...6),
                vx: throwVx + Double.random(in: -165...165),
                vy: throwVy + Double.random(in: -25...90),
                radius: Double.random(in: 1.9...4.6),
                age: 0,
                maxAge: 8.0,
                isSparkle: false,
                gravityScale: Double.random(in: 0.45...1.05),
                landsOnGround: true,
                depositAmount: amountPerFlake,
                flutterPhase: Double.random(in: 0...(Double.pi * 2)),
                flutterAmp: Double.random(in: 20.0...48.0),
                windSensitivity: Double.random(in: 0.25...0.75),
                spreadOnLand: true
            ))
        }
    }

    private func translateWindowAttachments(windowID: UInt32, newFrame: CGRect) {
        for i in snowmen.indices where snowmen[i].attachedWindowID == windowID && !snowmen[i].isBeingDragged {
            let clampedOffset = min(max(18.0, snowmen[i].attachedWindowOffsetX), max(18.0, Double(newFrame.width) - 18.0))
            snowmen[i].attachedWindowOffsetX = clampedOffset
            snowmen[i].x = Double(newFrame.minX) + clampedOffset
            snowmen[i].y = Double(newFrame.maxY)
        }
        for i in snowballs.indices where snowballs[i].attachedWindowID == windowID && !snowballs[i].isBeingDragged && !snowballs[i].isThrown {
            snowballs[i].x = Double(newFrame.minX) + snowballs[i].attachedWindowOffsetX
            snowballs[i].y = Double(newFrame.maxY) + snowballs[i].radius * 0.85
        }
        for i in splats.indices where splats[i].attachedWindowID == windowID {
            splats[i].x = Double(newFrame.minX) + splats[i].windowOffsetX
            splats[i].y = Double(newFrame.maxY) + splats[i].windowOffsetY
        }
    }

    private func detachAllWindowEntities() {
        for i in snowmen.indices { snowmen[i].attachedWindowID = nil }
        for i in snowballs.indices { snowballs[i].attachedWindowID = nil }
        for i in splats.indices { splats[i].attachedWindowID = nil }
    }

    private func detachWindowEntities(windowID: UInt32) {
        for i in snowmen.indices where snowmen[i].attachedWindowID == windowID {
            snowmen[i].attachedWindowID = nil
        }
        for i in snowballs.indices where snowballs[i].attachedWindowID == windowID {
            snowballs[i].attachedWindowID = nil
        }
        for i in splats.indices where splats[i].attachedWindowID == windowID {
            splats[i].attachedWindowID = nil
        }
    }

    private func shedLedgeSnow(_ ledge: WindowSnowLedge, burstScale: Double) {
        for i in stride(from: 0, to: ledge.heights.count, by: 2) {
            let h = Double(ledge.heights[i])
            if h > 1.0 {
                let wx = Double(ledge.frame.minX) + Double(i) * ledge.step
                let wy = Double(ledge.frame.maxY) + h * 0.5
                let count = max(1, Int((h / 4.5) * burstScale))
                spawnSnowCascade(at: CGPoint(x: wx, y: wy), count: count, depositVolume: Float(h * 0.35 * burstScale))
            }
        }
    }

    private func spawnSnowCascade(at point: CGPoint, count: Int, depositVolume: Float = 0.0) {
        let perFlake = count > 0 ? depositVolume / Float(count) : 0.0
        for _ in 0..<count {
            burstParticles.append(BurstParticle(
                x: point.x + Double.random(in: -8...8),
                y: point.y + Double.random(in: -2...5),
                vx: Double.random(in: -115...115),
                vy: Double.random(in: -35...55),
                radius: Double.random(in: 2.0...4.4),
                age: 0,
                maxAge: 8.0,
                isSparkle: false,
                gravityScale: Double.random(in: 0.48...0.95),
                landsOnGround: true,
                depositAmount: perFlake,
                flutterPhase: Double.random(in: 0...(Double.pi * 2)),
                flutterAmp: Double.random(in: 18.0...42.0),
                windSensitivity: Double.random(in: 0.25...0.70),
                spreadOnLand: true
            ))
        }
    }

    // MARK: - Step Simulation

    public func step(dt rawDt: Double, settings: SnowSettings) {
        let dt = min(max(rawDt, 0.001), 0.05)
        elapsedTime += dt

        // Update cursor velocity
        if let cur = currentCursorPoint, let prev = prevCursorPoint {
            cursorVelocity = CGVector(dx: (cur.x - prev.x) / dt, dy: (cur.y - prev.y) / dt)
        } else {
            cursorVelocity = .zero
        }
        prevCursorPoint = currentCursorPoint

        // Wind + organic auto-gusts
        if settings.autoGusts {
            gustTimer -= dt
            if gustTimer <= 0 {
                gustTimer = Double.random(in: 3.5...9.0)
                gustTarget = Double.random(in: -0.45...0.55)
            }
            gustOffset += (gustTarget - gustOffset) * min(1.0, dt * 0.65)
        } else {
            gustOffset += (0 - gustOffset) * min(1.0, dt * 1.5)
        }
        let effectiveWind = (settings.windStrength + gustOffset) * 140.0
        let quietFullScreen = isQuietFullScreen(settings: settings)

        if quietFullScreen {
            fallingSnowAlpha = max(0.0, fallingSnowAlpha - dt * 3.5)
        } else {
            fallingSnowAlpha = min(1.0, fallingSnowAlpha + dt * 2.8)
        }

        // Adjust target snowflake count
        let shouldSpawnSnow = settings.isSnowing && !quietFullScreen
        let targetCount = shouldSpawnSnow ? Int(430.0 * settings.intensity) : 0
        if snowflakes.count < targetCount {
            let spawnPerFrame = min(10, targetCount - snowflakes.count)
            for _ in 0..<spawnPerFrame {
                snowflakes.append(makeSnowflake(spawnAtTop: true))
            }
        } else if quietFullScreen && fallingSnowAlpha <= 0.01 && !snowflakes.isEmpty {
            snowflakes.removeAll(keepingCapacity: true)
        } else if !shouldSpawnSnow && snowflakes.count > 0 {
            // Let existing flakes finish falling / fading smoothly instead of popping out
        } else if snowflakes.count > targetCount + 25 {
            snowflakes.removeLast(min(8, snowflakes.count - targetCount))
        }

        updateSnowflakes(dt: dt, effectiveWind: effectiveWind, settings: settings, spawnReplacements: shouldSpawnSnow)
        updateTerrain(dt: dt, settings: settings)
        updateBulldozer(dt: dt, settings: settings)
        updateMiniTruck(dt: dt, settings: settings)
        updateSnowballs(dt: dt, effectiveWind: effectiveWind, settings: settings)
        updateSnowmen(dt: dt, effectiveWind: effectiveWind, settings: settings)
        updateParticlesAndSplats(dt: dt, effectiveWind: effectiveWind, settings: settings)
    }

    // MARK: - Red Snowplow Truck (Off-Screen Drive-Through)

    public func triggerBulldozerPlow() {
        guard hasSnowPlow else { return }
        if bulldozer.phase == .idleOffscreen {
            bulldozer.x = -bulldozer.spriteWidth * 0.65
            bulldozer.direction = 1.0
            bulldozer.phase = .drivingAcross
            bulldozer.scoopSnowAmount = 0.0
        }
    }

    private func updateBulldozer(dt: Double, settings: SnowSettings) {
        guard hasSnowPlow else { return }
        if !settings.enableBulldozer {
            bulldozer.phase = .idleOffscreen
            bulldozer.scoopSnowAmount = 0.0
            return
        }

        bulldozer.beaconPhase += dt * 7.5
        let startX = -bulldozer.spriteWidth * 0.65
        let exitX = screenSize.width + bulldozer.spriteWidth * 0.75

        switch bulldozer.phase {
        case .idleOffscreen:
            bulldozer.x = startX
            bulldozer.direction = 1.0
            bulldozer.scoopSnowAmount = 0.0
            bulldozer.bobOffset = 0.0
            bulldozer.pitchAngle = 0.0
            bulldozer.autoCooldown = max(0.0, bulldozer.autoCooldown - dt)

            if settings.autoPlowSnow && settings.accumulateOnGround && bulldozer.autoCooldown <= 0 && !groundHeights.isEmpty {
                var sum: Double = 0
                var peak: Float = 0
                for h in groundHeights {
                    sum += Double(h)
                    if h > peak { peak = h }
                }
                let avg = sum / Double(max(1, groundHeights.count))
                let limit = settings.plowHeightLimit
                if avg >= limit || Double(peak) >= limit + 8.0 {
                    triggerBulldozerPlow()
                }
            }

        case .drivingAcross:
            // Smooth entry acceleration & heavy plow suspension feel
            let progress = min(1.0, max(0.0, (bulldozer.x - startX) / 110.0))
            let baseSpeed = 95.0 + 75.0 * (progress * (2.0 - progress))
            let dx = baseSpeed * dt
            bulldozer.x += dx
            bulldozer.direction = 1.0
            bulldozer.wheelRotation -= dx / 18.0
            bulldozer.bobOffset = sin(bulldozer.wheelRotation * 2.6) * 1.25

            let bladeX = bulldozer.bladeWorldX
            var targetPitch = 0.0
            if bladeX >= -10.0 && bladeX <= screenSize.width + 24.0 {
                let scooped = plowGroundSnow(aroundX: bladeX, targetFloor: 3.5)
                if scooped > 0.04 {
                    bulldozer.scoopSnowAmount = min(1.0, bulldozer.scoopSnowAmount + Double(scooped) * 0.0075)
                    targetPitch = -min(0.045, Double(scooped) * 0.0025)

                    // Rich forward-arcing snow spray off the blade!
                    let sprayCount = min(5, max(1, Int(scooped * 0.55)))
                    for sIdx in 0..<sprayCount {
                        let bx = max(2.0, min(screenSize.width - 2.0, bladeX + Double.random(in: 2...14)))
                        burstParticles.append(BurstParticle(
                            x: bx,
                            y: groundBaseY + Double.random(in: 10...26),
                            vx: Double.random(in: 75...195),
                            vy: Double.random(in: 85...210),
                            radius: Double.random(in: 2.2...5.2),
                            age: 0,
                            maxAge: Double.random(in: 0.45...0.95),
                            isSparkle: sIdx == 0 && Int.random(in: 0...2) == 0,
                            gravityScale: 0.95
                        ))
                    }
                }
                // Subtle rear tire snow mist
                if Int.random(in: 0...3) == 0 && bulldozer.x > 40 && bulldozer.x < screenSize.width - 20 {
                    burstParticles.append(BurstParticle(
                        x: bulldozer.x - 32.0,
                        y: groundBaseY + 5.0,
                        vx: Double.random(in: -45 ... -12),
                        vy: Double.random(in: 18...48),
                        radius: Double.random(in: 1.6...2.8),
                        age: 0,
                        maxAge: 0.45,
                        isSparkle: false,
                        gravityScale: 0.5
                    ))
                }
            }
            bulldozer.pitchAngle += (targetPitch - bulldozer.pitchAngle) * min(1.0, dt * 8.0)

            if bulldozer.x >= exitX {
                bulldozer.x = startX
                bulldozer.phase = .idleOffscreen
                bulldozer.scoopSnowAmount = 0.0
                bulldozer.bobOffset = 0.0
                bulldozer.pitchAngle = 0.0
                bulldozer.autoCooldown = 12.0
            }
        }
    }

    @discardableResult
    private func plowGroundSnow(aroundX bladeX: Double, targetFloor: Float) -> Float {
        guard !groundHeights.isEmpty else { return 0 }
        let clearMinIdx = max(0, Int(floor((bladeX - 18.0) / groundStep)))
        let clearMaxIdx = min(groundHeights.count - 1, Int(ceil((bladeX + 6.0) / groundStep)))
        guard clearMinIdx <= clearMaxIdx else { return 0 }

        var totalScooped: Float = 0
        for idx in clearMinIdx...clearMaxIdx {
            let wx = Double(idx) * groundStep
            let protectedBySnowman = snowmen.contains(where: {
                $0.attachedWindowID == nil && abs(wx - $0.x) < $0.baseRadius * 0.85
            })
            if protectedBySnowman { continue }

            let cur = groundHeights[idx]
            if cur > targetFloor {
                // Smoothly taper down toward targetFloor across blade face
                let diff = cur - targetFloor
                let take = diff * 0.90
                groundHeights[idx] = max(targetFloor, cur - take)
                totalScooped += take
            }
        }

        // Push a visible rolling snow bow-wave just ahead of the blade!
        if totalScooped > 0.1 {
            let waveCenter = Int(round((bladeX + 18.0) / groundStep))
            let wavePush = totalScooped * 0.22
            for offset in -2...2 {
                let wIdx = waveCenter + offset
                guard wIdx >= 0 && wIdx < groundHeights.count else { continue }
                let wx = Double(wIdx) * groundStep
                let protectedBySnowman = snowmen.contains(where: {
                    $0.attachedWindowID == nil && abs(wx - $0.x) < $0.baseRadius * 0.85
                })
                if protectedBySnowman { continue }
                let weight = Float(1.0 - Double(abs(offset)) / 3.0)
                groundHeights[wIdx] = min(Float(maxGroundHeight), groundHeights[wIdx] + wavePush * weight * 0.42)
            }
        }

        return totalScooped
    }

    // MARK: - Colorful Rope Mini-Truck (Window-Top Snow Cleaner)

    @discardableResult
    public func triggerMiniTruckPlow(minPeakSnow: Double = 1.5, minAvgSnow: Double = 1.0) -> Bool {
        guard miniTruck.phase == .idle else { return false }
        guard let target = findSnowiestWindowSpan(minPeak: minPeakSnow, minAvg: minAvgSnow) else { return false }

        let startX = min(target.spanMaxX - 18.0, target.spanMinX + 10.0)
        miniTruck.color = miniTruck.color.next
        miniTruck.targetWindowID = target.windowID
        miniTruck.spanMinX = target.spanMinX
        miniTruck.spanMaxX = target.spanMaxX
        miniTruck.x = startX
        miniTruck.ropeAnchorX = startX
        miniTruck.y = screenSize.height + 42.0
        miniTruck.direction = 1.0
        miniTruck.scoopSnowAmount = 0.0
        miniTruck.carriedSnowVolume = 0.0
        miniTruck.bobOffset = 0.0
        miniTruck.phase = .lowering
        return true
    }

    private func findSnowiestWindowSpan(minPeak: Double, minAvg: Double) -> (windowID: UInt32, spanMinX: Double, spanMaxX: Double, score: Double)? {
        var best: (windowID: UInt32, spanMinX: Double, spanMaxX: Double, score: Double)?
        for wid in orderedWindowIDs {
            guard let ledge = windowLedges[wid], !ledge.heights.isEmpty else { continue }
            for span in ledge.visibleSpans where span.maxX - span.minX >= 72.0 {
                let startIdx = max(0, Int(floor((span.minX - Double(ledge.frame.minX)) / ledge.step)))
                let endIdx = min(ledge.heights.count - 1, Int(ceil((span.maxX - Double(ledge.frame.minX)) / ledge.step)))
                guard startIdx <= endIdx else { continue }
                var sum: Double = 0
                var peak: Double = 0
                let count = endIdx - startIdx + 1
                for idx in startIdx...endIdx {
                    let h = Double(ledge.heights[idx])
                    sum += h
                    if h > peak { peak = h }
                }
                let avg = sum / Double(max(1, count))
                if peak >= minPeak || avg >= minAvg {
                    let score = peak + avg
                    if best == nil || score > best!.score {
                        best = (wid, span.minX, span.maxX, score)
                    }
                }
            }
        }
        return best
    }

    private func updateMiniTruck(dt: Double, settings: SnowSettings) {
        let canRunOnWindows = settings.enableBulldozer &&
            settings.layerMode == .overWindows &&
            settings.accumulateOnWindows &&
            !isQuietFullScreen(settings: settings)

        if !canRunOnWindows && miniTruck.phase == .idle {
            return
        }
        if !settings.enableBulldozer {
            miniTruck.phase = .idle
            miniTruck.targetWindowID = nil
            return
        }

        miniTruck.beaconPhase += dt * 9.0

        switch miniTruck.phase {
        case .idle:
            miniTruck.autoCooldown = max(0.0, miniTruck.autoCooldown - dt)
            if settings.autoPlowSnow && canRunOnWindows && miniTruck.autoCooldown <= 0 {
                let peakLimit = max(12.0, settings.plowHeightLimit * 0.50)
                let avgLimit = peakLimit * 0.72
                _ = triggerMiniTruckPlow(minPeakSnow: peakLimit, minAvgSnow: avgLimit)
            }

        case .lowering:
            guard canRunOnWindows, let wid = miniTruck.targetWindowID, let ledge = windowLedges[wid] else {
                miniTruck.phase = .hoistingUp
                return
            }
            let targetY = Double(ledge.frame.maxY)
            let span = ledge.visibleSpans.first(where: { $0.maxX - $0.minX >= 60 }) ?? (Double(ledge.frame.minX), Double(ledge.frame.maxX))
            miniTruck.spanMinX = span.minX
            miniTruck.spanMaxX = span.maxX

            let baseTargetX = min(span.maxX - 18.0, span.minX + 10.0)
            let distToTop = max(0.0, miniTruck.y - targetY)
            let speed = max(145.0, distToTop * 3.5)
            miniTruck.y = max(targetY, miniTruck.y - speed * dt)
            miniTruck.x = baseTargetX + sin(elapsedTime * 5.0) * min(4.0, distToTop * 0.03)
            miniTruck.ropeAnchorX += (miniTruck.x - miniTruck.ropeAnchorX) * min(1.0, dt * 6.0)

            if miniTruck.y <= targetY + 0.5 {
                miniTruck.y = targetY
                miniTruck.x = baseTargetX
                miniTruck.scoopSnowAmount = 0.0
                miniTruck.carriedSnowVolume = 0.0
                miniTruck.phase = .clearingWindow
                spawnBurst(at: CGPoint(x: miniTruck.x, y: targetY + 6.0), count: 8, speed: 60, includeSparkles: false)
            }

        case .clearingWindow:
            guard canRunOnWindows, let wid = miniTruck.targetWindowID, var ledge = windowLedges[wid] else {
                if miniTruck.carriedSnowVolume > 0.05 {
                    spawnWindowCollectedSnowFall(
                        fromX: miniTruck.bladeWorldX,
                        topY: miniTruck.y,
                        volume: Float(miniTruck.carriedSnowVolume),
                        forwardVxRange: -40...55,
                        isEdgeDump: true
                    )
                }
                miniTruck.carriedSnowVolume = 0.0
                miniTruck.scoopSnowAmount = 0.0
                miniTruck.phase = .hoistingUp
                return
            }
            let topY = Double(ledge.frame.maxY)
            miniTruck.y = topY

            let span = ledge.visibleSpans.first(where: { miniTruck.x >= $0.minX - 24 && miniTruck.x <= $0.maxX + 24 })
                ?? ledge.visibleSpans.first
            guard let activeSpan = span else {
                if miniTruck.carriedSnowVolume > 0.05 {
                    spawnWindowCollectedSnowFall(
                        fromX: miniTruck.bladeWorldX,
                        topY: topY,
                        volume: Float(miniTruck.carriedSnowVolume),
                        forwardVxRange: -40...55,
                        isEdgeDump: true
                    )
                }
                miniTruck.carriedSnowVolume = 0.0
                miniTruck.scoopSnowAmount = 0.0
                miniTruck.phase = .hoistingUp
                return
            }
            miniTruck.spanMinX = activeSpan.minX
            miniTruck.spanMaxX = activeSpan.maxX

            let speed = 115.0
            let dx = speed * dt
            miniTruck.x += dx
            miniTruck.direction = 1.0
            miniTruck.wheelRotation -= dx / 10.0
            miniTruck.bobOffset = sin(miniTruck.wheelRotation * 2.4) * 0.85
            miniTruck.ropeAnchorX += (miniTruck.x - miniTruck.ropeAnchorX) * min(1.0, dt * 6.5)

            let bladeX = miniTruck.bladeWorldX
            let plowResult = plowWindowLedgeSnow(&ledge, aroundX: bladeX, activeSpan: activeSpan, targetFloor: 0.35)
            windowLedges[wid] = ledge

            // Collect cleared snow into the truck's front blade pile rather than deleting it.
            // Excess snow over blade capacity spills over the front of the window and falls down to the ground!
            let bladeCapacity = 16.0
            let directCollect = Double(plowResult.scooped) * 0.42 + Double(plowResult.edgeOverflow)
            if directCollect > 0.005 {
                miniTruck.carriedSnowVolume += directCollect
                if miniTruck.carriedSnowVolume > bladeCapacity + 0.8 {
                    let spill = miniTruck.carriedSnowVolume - bladeCapacity
                    miniTruck.carriedSnowVolume = bladeCapacity
                    spawnWindowCollectedSnowFall(
                        fromX: bladeX + 6.0,
                        topY: topY + 5.0,
                        volume: Float(spill),
                        forwardVxRange: 25...105,
                        isEdgeDump: false
                    )
                }
            }
            miniTruck.scoopSnowAmount = min(1.0, miniTruck.carriedSnowVolume / bladeCapacity)

            let endX = min(activeSpan.maxX - 16.0, Double(ledge.frame.maxX) - 16.0)
            if miniTruck.x >= endX {
                // Sweep any rolling bow-wave still collected ahead of the blade off the window edge so it all falls down
                let remainingWave = clearWindowLedgeSpanRange(
                    &ledge,
                    fromX: max(activeSpan.minX, bladeX - 24.0),
                    toX: activeSpan.maxX,
                    targetFloor: 0.35
                )
                windowLedges[wid] = ledge

                let dumpVolume = miniTruck.carriedSnowVolume + Double(remainingWave)
                miniTruck.carriedSnowVolume = 0.0
                miniTruck.scoopSnowAmount = 0.0
                miniTruck.bobOffset = dumpVolume > 0.2 ? 1.5 : 0.0

                if dumpVolume > 0.04 {
                    spawnWindowCollectedSnowFall(
                        fromX: bladeX + 6.0,
                        topY: topY + 6.0,
                        volume: Float(dumpVolume),
                        forwardVxRange: 30...130,
                        isEdgeDump: true
                    )
                }
                miniTruck.phase = .hoistingUp
            }

        case .hoistingUp:
            let speed = 235.0
            miniTruck.y += speed * dt
            miniTruck.bobOffset = 0.0
            miniTruck.ropeAnchorX += (miniTruck.x - miniTruck.ropeAnchorX) * min(1.0, dt * 7.0)
            miniTruck.scoopSnowAmount = 0.0
            miniTruck.carriedSnowVolume = 0.0

            if miniTruck.y >= screenSize.height + 54.0 {
                miniTruck.phase = .idle
                miniTruck.targetWindowID = nil
                miniTruck.scoopSnowAmount = 0.0
                miniTruck.carriedSnowVolume = 0.0
                miniTruck.autoCooldown = 14.0
            }
        }
    }

    private func isProtectedByWindowSnowman(_ ledge: WindowSnowLedge, atX wx: Double) -> Bool {
        snowmen.contains(where: {
            $0.attachedWindowID == ledge.windowID && abs(wx - $0.x) < $0.baseRadius * 0.85
        })
    }

    private func plowWindowLedgeSnow(
        _ ledge: inout WindowSnowLedge,
        aroundX bladeX: Double,
        activeSpan: (minX: Double, maxX: Double),
        targetFloor: Float
    ) -> (scooped: Float, edgeOverflow: Float) {
        guard !ledge.heights.isEmpty else { return (0, 0) }
        let frameMinX = Double(ledge.frame.minX)
        let spanStartIdx = max(0, Int(floor((activeSpan.minX - frameMinX) / ledge.step)))
        let spanEndIdx = min(ledge.heights.count - 1, Int(ceil((activeSpan.maxX - frameMinX) / ledge.step)))

        // At start of sweep, reach back to spanStartIdx so left-edge snow isn't left behind the blade
        let leftReachX = (bladeX - activeSpan.minX <= 38.0) ? activeSpan.minX : (bladeX - 16.0)
        let minIdx = max(spanStartIdx, Int(floor((leftReachX - frameMinX) / ledge.step)))
        let maxIdx = min(spanEndIdx, Int(ceil((bladeX + 3.0 - frameMinX) / ledge.step)))
        guard minIdx <= maxIdx else { return (0, 0) }

        var totalScooped: Float = 0
        for idx in minIdx...maxIdx {
            let wx = frameMinX + Double(idx) * ledge.step
            if isProtectedByWindowSnowman(ledge, atX: wx) { continue }

            let cur = ledge.heights[idx]
            if cur > targetFloor {
                let take = (cur - targetFloor) * 0.92
                ledge.heights[idx] = max(targetFloor, cur - take)
                totalScooped += take
            }
        }

        // Push 58% of scooped snow forward as a visible collecting wave ahead of the blade.
        // Any portion that doesn't fit on the span or exceeds the wave cap overflows immediately.
        var edgeOverflow: Float = 0
        if totalScooped > 0.005 {
            let waveVolume = totalScooped * 0.58
            let waveCenter = Int(round((bladeX + 14.0 - frameMinX) / ledge.step))
            let offsets = [-1, 0, 1, 2]
            let rawWeights: [Float] = [0.55, 1.0, 0.85, 0.45]
            let weightSum = rawWeights.reduce(0, +)
            let waveCap = Float(min(maxLedgeHeight, 26.0))

            for (k, offset) in offsets.enumerated() {
                let addAmount = waveVolume * (rawWeights[k] / weightSum)
                let wIdx = waveCenter + offset
                guard wIdx >= spanStartIdx && wIdx <= spanEndIdx else {
                    edgeOverflow += addAmount
                    continue
                }
                let wx = frameMinX + Double(wIdx) * ledge.step
                if isProtectedByWindowSnowman(ledge, atX: wx) {
                    edgeOverflow += addAmount
                    continue
                }
                let nextH = ledge.heights[wIdx] + addAmount
                if nextH > waveCap {
                    edgeOverflow += (nextH - waveCap)
                    ledge.heights[wIdx] = waveCap
                } else {
                    ledge.heights[wIdx] = nextH
                }
            }
        }

        return (totalScooped, edgeOverflow)
    }

    private func clearWindowLedgeSpanRange(
        _ ledge: inout WindowSnowLedge,
        fromX: Double,
        toX: Double,
        targetFloor: Float
    ) -> Float {
        guard !ledge.heights.isEmpty else { return 0 }
        let frameMinX = Double(ledge.frame.minX)
        let minIdx = max(0, Int(floor((fromX - frameMinX) / ledge.step)))
        let maxIdx = min(ledge.heights.count - 1, Int(ceil((toX - frameMinX) / ledge.step)))
        guard minIdx <= maxIdx else { return 0 }

        var cleared: Float = 0
        for idx in minIdx...maxIdx {
            let wx = frameMinX + Double(idx) * ledge.step
            if isProtectedByWindowSnowman(ledge, atX: wx) { continue }
            let cur = ledge.heights[idx]
            if cur > targetFloor {
                cleared += (cur - targetFloor)
                ledge.heights[idx] = targetFloor
            }
        }
        return cleared
    }

    private func spawnWindowCollectedSnowFall(
        fromX rawX: Double,
        topY: Double,
        volume: Float,
        forwardVxRange: ClosedRange<Double>,
        isEdgeDump: Bool
    ) {
        guard volume > 0.02 else { return }
        let screenMaxX = max(20.0, screenSize.width - 10.0)
        let spawnBaseX = min(screenMaxX, max(10.0, rawX))
        // Keep waterfall inside screen bounds when a window reaches the right monitor edge
        let vxRange: ClosedRange<Double> = (rawX >= screenSize.width - 28.0) ? (-55.0...12.0) : forwardVxRange

        let desiredCount = isEdgeDump
            ? min(48, max(8, Int(ceil(Double(volume) * 1.1))))
            : min(8, max(2, Int(ceil(Double(volume) * 1.6))))
        let sparkleReserve = isEdgeDump ? max(2, desiredCount / 8) : 0
        let clumpCount = max(1, desiredCount - sparkleReserve)
        let totalGroundAmount = volume * 0.48
        let amountPerClump = totalGroundAmount / Float(clumpCount)

        for k in 0..<desiredCount {
            let isSparkle = k >= clumpCount
            let radius = isSparkle
                ? Double.random(in: 1.6...2.8)
                : (isEdgeDump ? Double.random(in: 3.0...6.8) : Double.random(in: 2.5...5.2))
            let vx = Double.random(in: vxRange) + Double.random(in: -18...18)
            let vy = isEdgeDump ? Double.random(in: -35...55) : Double.random(in: -35...20)
            burstParticles.append(BurstParticle(
                x: min(screenMaxX, max(6.0, spawnBaseX + Double.random(in: -8...10))),
                y: topY + Double.random(in: 2...14),
                vx: vx,
                vy: vy,
                radius: radius,
                age: 0,
                maxAge: isSparkle ? Double.random(in: 0.6...1.2) : 8.0,
                isSparkle: isSparkle,
                gravityScale: isSparkle ? 0.65 : Double.random(in: 1.05...1.38),
                landsOnGround: !isSparkle,
                depositAmount: isSparkle ? 0.0 : amountPerClump
            ))
        }
    }

    public func isQuietFullScreen(settings: SnowSettings) -> Bool {
        isScreenFullScreen && settings.bottomOnlyInFullScreen
    }

    private func updateSnowflakes(dt: Double, effectiveWind: Double, settings: SnowSettings, spawnReplacements: Bool) {
        let cursor = settings.cursorInteraction ? currentCursorPoint : nil
        let cursorSpeed = hypot(cursorVelocity.dx, cursorVelocity.dy)

        var i = snowflakes.count - 1
        while i >= 0 {
            var f = snowflakes[i]
            f.flutterPhase += f.flutterSpeed * dt
            f.rotation += f.spinSpeed * dt

            let windEffect = effectiveWind * (0.45 + f.depth * 0.75)
            let flutter = sin(f.flutterPhase) * f.flutterAmp

            // Cursor swirl interaction
            if let cursor {
                let dx = f.x - Double(cursor.x)
                let dy = f.y - Double(cursor.y)
                let distSq = dx * dx + dy * dy
                let influenceRadius = 95.0
                if distSq < influenceRadius * influenceRadius && distSq > 1.0 {
                    let dist = sqrt(distSq)
                    let strength = (1.0 - dist / influenceRadius)
                    let pushScale = min(220.0, 75.0 + cursorSpeed * 0.12) * strength
                    f.vx += (dx / dist) * pushScale * dt * 4.0
                    f.vy += (dy / dist) * pushScale * dt * 2.5
                }
            }

            // Relax extra vx/vy velocity back toward natural fall speed
            let targetVy = -(28.0 + f.depth * 64.0)
            f.vx *= max(0, 1.0 - dt * 2.5)
            f.vy += (targetVy - f.vy) * min(1.0, dt * 2.2)

            f.x += (windEffect + flutter + f.vx) * dt
            f.y += f.vy * dt

            // Wrap horizontally
            if f.x < -50 { f.x += screenSize.width + 90 }
            if f.x > screenSize.width + 50 { f.x -= screenSize.width + 90 }

            // Check landing on visible window ledges
            var landed = false
            if settings.layerMode == .overWindows && settings.accumulateOnWindows && f.depth > 0.22 && f.vy < 0 {
                for wid in orderedWindowIDs {
                    guard var ledge = windowLedges[wid] else { continue }
                    let topY = Double(ledge.frame.maxY)
                    if f.y <= topY + 3.0 && f.y >= topY - 12.0 {
                        // Is x inside a visible span of this window?
                        if ledge.visibleSpans.contains(where: { f.x >= $0.minX && f.x <= $0.maxX }) {
                            depositOnLedge(&ledge, x: f.x, amount: Float(0.65 + f.radius * 0.22))
                            windowLedges[wid] = ledge
                            landed = true
                            break
                        }
                    }
                }
            }

            // Check landing on ground snowbank
            if !landed {
                let gHeight = settings.accumulateOnGround ? groundHeight(at: f.x) : 0.0
                let hitY = groundBaseY + gHeight
                if f.y <= hitY {
                    if settings.accumulateOnGround && f.depth > 0.15 {
                        depositOnGround(at: f.x, amount: Float(0.58 + f.radius * 0.18))
                    }
                    landed = true
                }
            }

            if landed {
                if spawnReplacements {
                    snowflakes[i] = makeSnowflake(spawnAtTop: true)
                } else {
                    snowflakes.remove(at: i)
                }
            } else {
                snowflakes[i] = f
            }
            i -= 1
        }
    }

    private func updateTerrain(dt: Double, settings: SnowSettings) {
        // Ground smoothing & gentle melting if accumulation off
        if !settings.accumulateOnGround {
            let melt = Float(dt * 8.0)
            for i in groundHeights.indices {
                groundHeights[i] = max(0, groundHeights[i] - melt)
            }
        } else if groundHeights.count >= 3 {
            // Smooth frame-rate-independent diffusion pass so piles settle organically
            var copy = groundHeights
            let k = Float(min(0.28, dt * 7.5))
            for i in 1..<(groundHeights.count - 1) {
                let avg = (groundHeights[i - 1] + groundHeights[i + 1]) * 0.5
                copy[i] = groundHeights[i] + (avg - groundHeights[i]) * k
            }
            groundHeights = copy
        }

        // Smooth window ledges & grow icicles gently
        let ledgeK = Float(min(0.30, dt * 8.5))
        let ledgeKeys = Array(windowLedges.keys)
        for wid in ledgeKeys {
            guard var ledge = windowLedges[wid] else { continue }
            if ledge.heights.count >= 3 {
                var copy = ledge.heights
                for i in 1..<(ledge.heights.count - 1) {
                    let avg = (ledge.heights[i - 1] + ledge.heights[i + 1]) * 0.5
                    copy[i] = ledge.heights[i] + (avg - ledge.heights[i]) * ledgeK
                    // Zero out occluded areas slowly so snow doesn't poke weirdly behind overlapping windows
                    let wx = Double(ledge.frame.minX) + Double(i) * ledge.step
                    let isVisible = ledge.visibleSpans.contains(where: { wx >= $0.minX - 2 && wx <= $0.maxX + 2 })
                    if !isVisible {
                        copy[i] *= 0.85
                    }
                }
                ledge.heights = copy
            }
            windowLedges[wid] = ledge
        }
    }

    private func updateSnowballs(dt: Double, effectiveWind: Double, settings: SnowSettings) {
        var i = snowballs.count - 1
        while i >= 0 {
            var b = snowballs[i]

            // Relax squash/stretch back to 1.0
            b.squashX += (1.0 - b.squashX) * min(1.0, dt * 11.0)
            b.squashY += (1.0 - b.squashY) * min(1.0, dt * 11.0)

            if b.isBeingDragged {
                snowballs[i] = b
                i -= 1
                continue
            }

            if b.isThrown {
                b.vy -= 760.0 * dt
                b.vx += effectiveWind * 0.35 * dt
                b.x += b.vx * dt
                b.y += b.vy * dt
                b.rotation += (b.vx / max(8.0, b.radius)) * dt

                // Trail dust
                if Int.random(in: 0...1) == 0 {
                    burstParticles.append(BurstParticle(
                        x: b.x + Double.random(in: -4...4),
                        y: b.y + Double.random(in: -4...4),
                        vx: -b.vx * 0.08 + Double.random(in: -15...15),
                        vy: Double.random(in: -10...20),
                        radius: Double.random(in: 1.8...3.4),
                        age: 0,
                        maxAge: 0.45,
                        isSparkle: false,
                        gravityScale: 0.2
                    ))
                }

                // Offscreen bounds check
                if b.x < -80 || b.x > screenSize.width + 80 || b.y < -80 {
                    snowballs.remove(at: i)
                    i -= 1
                    continue
                }

                // Collision with snowmen!
                var hit = false
                for sIdx in snowmen.indices {
                    let sm = snowmen[sIdx]
                    let targetPoints = [
                        CGPoint(x: sm.x, y: sm.baseCenterY),
                        CGPoint(x: sm.x, y: sm.midCenterY),
                        CGPoint(x: sm.x, y: sm.headCenterY)
                    ]
                    let radii = [sm.baseRadius, sm.midRadius, sm.headRadius]
                    for (tp, tr) in zip(targetPoints, radii) {
                        if hypot(b.x - Double(tp.x), b.y - Double(tp.y)) < (b.radius + tr) {
                            snowmen[sIdx].bounceAmplitude = 0.28
                            snowmen[sIdx].blushAmount = 1.0
                            snowmen[sIdx].waveBoost = 1.0
                            spawnBurst(at: CGPoint(x: b.x, y: b.y), count: 22, speed: 170, includeSparkles: true)
                            splats.append(SnowSplat(
                                x: b.x,
                                y: b.y,
                                radius: b.radius * 1.45,
                                rotation: Double.random(in: 0...(Double.pi * 2)),
                                attachedWindowID: sm.attachedWindowID,
                                windowOffsetX: sm.attachedWindowID != nil ? (b.x - sm.x + sm.attachedWindowOffsetX) : 0,
                                windowOffsetY: sm.attachedWindowID != nil ? (b.y - sm.y) : 0
                            ))
                            hit = true
                            break
                        }
                    }
                    if hit { break }
                }

                if hit {
                    snowballs.remove(at: i)
                    i -= 1
                    continue
                }

                // Collision with window ledge tops
                if !hit && settings.layerMode == .overWindows && b.vy < 0 {
                    for wid in orderedWindowIDs {
                        guard let ledge = windowLedges[wid] else { continue }
                        let topY = Double(ledge.frame.maxY)
                        if b.y - b.radius <= topY + 6.0 && b.y - b.radius >= topY - 18.0 {
                            if ledge.visibleSpans.contains(where: { b.x >= $0.minX && b.x <= $0.maxX }) {
                                depositSmoothSnowHill(atX: b.x, windowID: wid, peakIncrease: Float(b.radius * 0.85), spreadRadius: max(26.0, b.radius * 2.2))
                                spawnBurst(at: CGPoint(x: b.x, y: topY + 4), count: 22, speed: 150, includeSparkles: true)
                                hit = true
                                break
                            }
                        }
                    }
                }

                if hit {
                    snowballs.remove(at: i)
                    i -= 1
                    continue
                }

                // Collision with ground (only while descending)
                let gY = groundBaseY + groundHeight(at: b.x)
                if b.vy < 0 && b.y - b.radius <= gY {
                    depositSmoothSnowHill(atX: b.x, windowID: nil, peakIncrease: Float(b.radius * 0.90), spreadRadius: max(30.0, b.radius * 2.4))
                    spawnBurst(at: CGPoint(x: b.x, y: gY + 4), count: 24, speed: 170, includeSparkles: false)
                    snowballs.remove(at: i)
                    i -= 1
                    continue
                }
            } else {
                // Resting or falling non-thrown snowball
                let surface = findSurfaceY(atX: b.x, currentBottomY: b.y - b.radius * 0.85, attachedWindowID: b.attachedWindowID, allowWindows: settings.layerMode == .overWindows)
                let targetY = surface.y + b.radius * 0.82
                if b.y > targetY + 1.0 || b.vy > 0 {
                    b.vy -= 720.0 * dt
                    b.x += b.vx * dt
                    b.y += b.vy * dt
                    b.vx *= max(0, 1.0 - dt * 2.0)
                    if b.y <= targetY {
                        let impact = abs(b.vy)
                        let wasFalling = b.vy < 0
                        if wasFalling && impact >= breakImpactSpeed {
                            depositSmoothSnowHill(
                                atX: b.x,
                                windowID: surface.windowID,
                                peakIncrease: Float(b.radius * 0.95),
                                spreadRadius: max(32.0, b.radius * 2.5)
                            )
                            spawnBurst(at: CGPoint(x: b.x, y: surface.y + 6.0), count: 32, speed: 185, includeSparkles: true)
                            snowballs.remove(at: i)
                            i -= 1
                            continue
                        }
                        b.y = targetY
                        b.attachedWindowID = surface.windowID
                        if let wid = surface.windowID, let ledge = windowLedges[wid] {
                            b.attachedWindowOffsetX = b.x - Double(ledge.frame.minX)
                        }
                        if impact > 90 {
                            b.vy = impact * 0.22
                            b.squashX = 1.22
                            b.squashY = 0.80
                            spawnBurst(at: CGPoint(x: b.x, y: surface.y + 3), count: 6, speed: 60, includeSparkles: false)
                        } else {
                            b.vy = 0
                            b.vx = 0
                        }
                    }
                } else {
                    b.y = targetY
                    b.vx *= max(0, 1.0 - dt * 6.0)
                    b.x += b.vx * dt
                    b.x = min(max(b.radius + 6, b.x), screenSize.width - b.radius - 6)
                }
            }

            snowballs[i] = b
            i -= 1
        }
    }

    private func updateSnowmen(dt: Double, effectiveWind: Double, settings: SnowSettings) {
        let cursor = settings.cursorInteraction ? currentCursorPoint : nil
        var didBreakSnowman = false

        var i = snowmen.count - 1
        while i >= 0 {
            var sm = snowmen[i]

            sm.bouncePhase += dt * 4.2
            sm.bounceAmplitude *= max(0, 1.0 - dt * 2.2)
            sm.wavePhase += dt * (2.2 + sm.waveBoost * 4.5)
            sm.waveBoost *= max(0, 1.0 - dt * 1.4)
            sm.blushAmount *= max(0, 1.0 - dt * 0.6)
            sm.scarfPhase += dt * (2.6 + abs(effectiveWind) * 0.03)

            // Blinking
            sm.blinkTimer -= dt
            if sm.blinkTimer <= 0 {
                if sm.isBlinking {
                    sm.isBlinking = false
                    sm.blinkTimer = Double.random(in: 2.2...5.4)
                } else {
                    sm.isBlinking = true
                    sm.blinkTimer = 0.14
                }
            }

            // Cursor eye tracking & gentle hover wave!
            if let cursor {
                let dx = Double(cursor.x) - sm.x
                let dy = Double(cursor.y) - sm.headCenterY
                let dist = hypot(dx, dy)
                if dist > 1.0 {
                    let norm = min(1.0, dist / 160.0)
                    let tx = (dx / dist) * norm * 2.2
                    let ty = (dy / dist) * norm * 1.6
                    sm.lookOffsetX += (tx - sm.lookOffsetX) * min(1.0, dt * 8.0)
                    sm.lookOffsetY += (ty - sm.lookOffsetY) * min(1.0, dt * 8.0)
                }
                if sm.hitTest(cursor) && hypot(cursorVelocity.dx, cursorVelocity.dy) > 120 {
                    sm.waveBoost = min(1.0, sm.waveBoost + 0.35)
                }
            } else {
                sm.lookOffsetX *= max(0, 1.0 - dt * 4.0)
                sm.lookOffsetY *= max(0, 1.0 - dt * 4.0)
            }

            // Gravity when not dragged
            if !sm.isBeingDragged {
                let allowWin = settings.layerMode == .overWindows && !isQuietFullScreen(settings: settings)
                let surface = findSurfaceY(atX: sm.x, currentBottomY: sm.y, attachedWindowID: sm.attachedWindowID, allowWindows: allowWin)
                if sm.y > surface.y + 1.0 || sm.vy > 0 {
                    sm.vy -= 780.0 * dt
                    sm.y += sm.vy * dt
                    if sm.y <= surface.y {
                        let impact = abs(sm.vy)
                        let wasFalling = sm.vy < 0
                        if wasFalling && impact >= breakImpactSpeed {
                            depositSmoothSnowHill(
                                atX: sm.x,
                                windowID: surface.windowID,
                                peakIncrease: Float((sm.baseRadius + sm.midRadius * 0.65) * 0.80),
                                spreadRadius: max(50.0, sm.baseRadius * 2.8)
                            )
                            spawnBurst(at: CGPoint(x: sm.x, y: surface.y + 10.0), count: 48, speed: 225, includeSparkles: true)
                            snowmen.remove(at: i)
                            didBreakSnowman = true
                            i -= 1
                            continue
                        }

                        sm.y = surface.y
                        sm.vy = 0
                        sm.attachedWindowID = surface.windowID
                        if let wid = surface.windowID, let ledge = windowLedges[wid] {
                            sm.attachedWindowOffsetX = sm.x - Double(ledge.frame.minX)
                        }
                        if impact > 80 {
                            sm.bounceAmplitude = min(0.32, impact / 900.0)
                            spawnBurst(at: CGPoint(x: sm.x, y: sm.y + 4), count: 10, speed: 95, includeSparkles: false)
                        }
                    }
                } else {
                    sm.y = surface.y
                    sm.vy = 0
                }
            }

            snowmen[i] = sm
            i -= 1
        }

        if didBreakSnowman {
            onSnowmenChanged?(snowmen)
        }
    }

    private func depositSmoothSnowHill(atX x: Double, windowID: UInt32?, peakIncrease: Float, spreadRadius: Double) {
        if let wid = windowID, var ledge = windowLedges[wid], !ledge.heights.isEmpty {
            let relX = x - Double(ledge.frame.minX)
            let centerIdx = Int(round(relX / ledge.step))
            let idxRadius = max(3, Int(ceil(spreadRadius / ledge.step)))
            for offset in -idxRadius...idxRadius {
                let idx = centerIdx + offset
                guard idx >= 0 && idx < ledge.heights.count else { continue }
                let dist = abs(Double(offset)) * ledge.step
                let t = min(1.0, dist / max(1.0, spreadRadius))
                let weight = Float(0.5 * (1.0 + cos(Double.pi * t)))
                ledge.heights[idx] = min(Float(maxLedgeHeight), ledge.heights[idx] + peakIncrease * weight)
            }
            windowLedges[wid] = ledge
        } else if !groundHeights.isEmpty {
            let centerIdx = Int(round(x / groundStep))
            let idxRadius = max(4, Int(ceil(spreadRadius / groundStep)))
            for offset in -idxRadius...idxRadius {
                let idx = centerIdx + offset
                guard idx >= 0 && idx < groundHeights.count else { continue }
                let dist = abs(Double(offset)) * groundStep
                let t = min(1.0, dist / max(1.0, spreadRadius))
                let weight = Float(0.5 * (1.0 + cos(Double.pi * t)))
                groundHeights[idx] = min(Float(maxGroundHeight), groundHeights[idx] + peakIncrease * weight)
            }
        }
    }

    private func updateParticlesAndSplats(dt: Double, effectiveWind: Double, settings: SnowSettings) {
        let maxX = max(20.0, screenSize.width - 4.0)
        var i = burstParticles.count - 1
        while i >= 0 {
            var p = burstParticles[i]
            p.age += dt
            if p.age >= p.maxAge {
                burstParticles.remove(at: i)
            } else {
                p.vy -= 360.0 * p.gravityScale * dt
                if p.flutterAmp > 0 {
                    p.vy = max(-420.0, p.vy)
                    p.flutterPhase += dt * (2.8 + p.gravityScale * 1.4)
                }
                let flutterVx = p.flutterAmp > 0 ? sin(p.flutterPhase) * p.flutterAmp : 0.0
                let windVx = effectiveWind * p.windSensitivity
                p.x += (p.vx + flutterVx + windVx) * dt
                p.y += p.vy * dt
                p.vx *= max(0, 1.0 - dt * (p.flutterAmp > 0 ? 1.15 : (p.landsOnGround ? 1.35 : 1.8)))

                if p.landsOnGround {
                    if p.x < 4.0 {
                        p.x = 4.0
                        p.vx = abs(p.vx) * 0.35
                    } else if p.x > maxX {
                        p.x = maxX
                        p.vx = -abs(p.vx) * 0.35
                    }
                    let groundTop = groundBaseY + (settings.accumulateOnGround ? groundHeight(at: p.x) : 0.0)
                    if p.y <= groundTop {
                        if settings.accumulateOnGround && p.depositAmount > 0 {
                            depositOnGround(at: p.x, amount: p.depositAmount, spread: p.spreadOnLand ? 6 : 3)
                        }
                        let shouldSplash = p.radius >= 3.8 && burstParticles.count < 260
                        let splashX = p.x
                        burstParticles.remove(at: i)
                        if shouldSplash {
                            burstParticles.append(BurstParticle(
                                x: splashX,
                                y: groundTop + 1.5,
                                vx: Double.random(in: -32...32),
                                vy: Double.random(in: 18...46),
                                radius: Double.random(in: 1.4...2.4),
                                age: 0,
                                maxAge: 0.28,
                                isSparkle: false,
                                gravityScale: 0.85
                            ))
                        }
                        i -= 1
                        continue
                    }
                }

                burstParticles[i] = p
            }
            i -= 1
        }

        var s = splats.count - 1
        while s >= 0 {
            splats[s].age += dt
            if splats[s].age >= splats[s].maxAge {
                splats.remove(at: s)
            }
            s -= 1
        }
    }

    // MARK: - Surface & Terrain Helpers

    public func groundHeight(at x: Double) -> Double {
        guard !groundHeights.isEmpty else { return 0 }
        let idxFloat = min(max(0, x / groundStep), Double(groundHeights.count - 1))
        let i0 = Int(floor(idxFloat))
        let i1 = min(groundHeights.count - 1, i0 + 1)
        let frac = Float(idxFloat - Double(i0))
        return Double(groundHeights[i0] * (1 - frac) + groundHeights[i1] * frac)
    }

    private func depositOnGround(at x: Double, amount: Float, spread: Int = 3) {
        guard !groundHeights.isEmpty else { return }
        let center = Int(round(x / groundStep))
        // Preserve total deposited mass across wider spread radii
        let scaledAmount = amount * (4.0 / Float(spread + 1))
        for offset in -spread...spread {
            let idx = center + offset
            guard idx >= 0 && idx < groundHeights.count else { continue }
            let weight = Float(1.0 - Double(abs(offset)) / Double(spread + 1))
            groundHeights[idx] = min(Float(maxGroundHeight), groundHeights[idx] + scaledAmount * weight)
        }
    }

    @discardableResult
    private func scoopFromGround(at x: Double, radius: Double, amount: Float) -> Float {
        guard !groundHeights.isEmpty else { return 0 }
        let center = Int(round(x / groundStep))
        let spread = max(2, Int(ceil(radius / groundStep)))
        var scooped: Float = 0
        for offset in -spread...spread {
            let idx = center + offset
            guard idx >= 0 && idx < groundHeights.count else { continue }
            let distFrac = Double(abs(offset)) / Double(spread + 1)
            let take = min(groundHeights[idx], amount * Float(1.0 - distFrac * 0.7))
            groundHeights[idx] -= take
            scooped += take
        }
        return scooped
    }

    private func depositOnLedge(_ ledge: inout WindowSnowLedge, x: Double, amount: Float) {
        guard !ledge.heights.isEmpty else { return }
        let relX = x - Double(ledge.frame.minX)
        let center = Int(round(relX / ledge.step))
        for offset in -2...2 {
            let idx = center + offset
            guard idx >= 0 && idx < ledge.heights.count else { continue }
            let weight = Float(1.0 - Double(abs(offset)) / 3.0)
            ledge.heights[idx] = min(Float(maxLedgeHeight), ledge.heights[idx] + amount * weight)
        }
    }

    @discardableResult
    private func scoopFromLedge(_ ledge: inout WindowSnowLedge, x: Double, radius: Double, amount: Float) -> Float {
        guard !ledge.heights.isEmpty else { return 0 }
        let relX = x - Double(ledge.frame.minX)
        let center = Int(round(relX / ledge.step))
        let spread = max(2, Int(ceil(radius / ledge.step)))
        var scooped: Float = 0
        for offset in -spread...spread {
            let idx = center + offset
            guard idx >= 0 && idx < ledge.heights.count else { continue }
            let distFrac = Double(abs(offset)) / Double(spread + 1)
            let take = min(ledge.heights[idx], amount * Float(1.0 - distFrac * 0.7))
            ledge.heights[idx] -= take
            scooped += take
        }
        return scooped
    }

    public func findSurfaceY(atX x: Double, currentBottomY: Double, attachedWindowID: UInt32?, allowWindows: Bool) -> (y: Double, windowID: UInt32?) {
        let gY = groundBaseY + groundHeight(at: x) * 0.45
        guard allowWindows else { return (gY, nil) }

        // If already attached to a valid window ledge, stay on it
        if let wid = attachedWindowID, let ledge = windowLedges[wid] {
            let topY = Double(ledge.frame.maxY)
            if x >= Double(ledge.frame.minX) - 10 && x <= Double(ledge.frame.maxX) + 10 {
                return (topY, wid)
            }
        }

        var bestY = gY
        var bestWID: UInt32? = nil

        for wid in orderedWindowIDs {
            guard let ledge = windowLedges[wid] else { continue }
            let topY = Double(ledge.frame.maxY)
            if topY <= currentBottomY + 20.0 && topY > bestY {
                if ledge.visibleSpans.contains(where: { x >= $0.minX + 6 && x <= $0.maxX - 6 }) {
                    bestY = topY
                    bestWID = wid
                }
            }
        }

        return (bestY, bestWID)
    }

    // MARK: - Direct Desktop Snow Picking & Snowman Building

    public func hitTestSnowman(at point: CGPoint, settings: SnowSettings) -> Snowman? {
        let quiet = isQuietFullScreen(settings: settings)
        return snowmen.last(where: { !(quiet && $0.attachedWindowID != nil) && $0.hitTest(point) })
    }

    public func hitTestSnowball(at point: CGPoint, settings: SnowSettings) -> Snowball? {
        let quiet = isQuietFullScreen(settings: settings)
        return snowballs.last(where: {
            !$0.isThrown &&
            !(quiet && $0.attachedWindowID != nil) &&
            hypot(Double(point.x) - $0.x, Double(point.y) - $0.y) <= $0.radius + 14.0
        })
    }

    public func isPointOnSnowSurface(_ point: CGPoint, settings: SnowSettings) -> Bool {
        let px = Double(point.x)
        let py = Double(point.y)

        if settings.accumulateOnGround {
            let h = groundHeight(at: px)
            if h > 1.0 && py >= groundBaseY - 2.0 && py <= groundBaseY + h + 8.0 {
                return true
            }
        }

        if settings.layerMode == .overWindows && settings.accumulateOnWindows && !isQuietFullScreen(settings: settings) {
            for wid in orderedWindowIDs {
                guard let ledge = windowLedges[wid] else { continue }
                let topY = Double(ledge.frame.maxY)
                if py >= topY - 4.0 && py <= topY + 24.0 {
                    if ledge.visibleSpans.contains(where: { px >= $0.minX && px <= $0.maxX }) {
                        let relIdx = max(0, min(ledge.heights.count - 1, Int(round((px - Double(ledge.frame.minX)) / ledge.step))))
                        let h = Double(ledge.heights[relIdx])
                        if h > 1.2 && py <= topY + h + 8.0 {
                            return true
                        }
                    }
                }
            }
        }

        return false
    }

    public func hitTestBulldozer(at point: CGPoint, settings: SnowSettings) -> Bool {
        guard hasSnowPlow && settings.enableBulldozer && bulldozer.isOnScreen else { return false }
        let px = Double(point.x)
        let py = Double(point.y)
        return abs(px - bulldozer.x) <= bulldozer.spriteWidth * 0.5 &&
               py >= groundBaseY - 4.0 &&
               py <= groundBaseY + bulldozer.spriteHeight * 0.82
    }

    public func hitTestMiniTruck(at point: CGPoint, settings: SnowSettings) -> Bool {
        guard settings.enableBulldozer && miniTruck.isActive else { return false }
        let px = Double(point.x)
        let py = Double(point.y)
        return abs(px - miniTruck.x) <= miniTruck.spriteWidth * 0.55 &&
               py >= miniTruck.y - 4.0 &&
               py <= miniTruck.y + miniTruck.spriteHeight * 0.90
    }

    public func canInteract(at point: CGPoint, settings: SnowSettings) -> Bool {
        if isDragging { return true }
        if hitTestSnowman(at: point, settings: settings) != nil { return true }
        if hitTestSnowball(at: point, settings: settings) != nil { return true }
        if hitTestBulldozer(at: point, settings: settings) { return true }
        if hitTestMiniTruck(at: point, settings: settings) { return true }
        return isPointOnSnowSurface(point, settings: settings)
    }

    public func pointerDown(at point: CGPoint, settings: SnowSettings, optionHeld: Bool = false) {
        currentCursorPoint = point
        lastDragPoint = point
        lastDragVelocity = .zero

        if optionHeld {
            isBrushing = true
            applyBrush(from: point, to: point, optionHeld: true, settings: settings)
            return
        }

        let quiet = isQuietFullScreen(settings: settings)

        // 1. Pick up an existing Snowman directly
        if let smIdx = snowmen.lastIndex(where: { !(quiet && $0.attachedWindowID != nil) && $0.hitTest(point) }) {
            snowmen[smIdx].isBeingDragged = true
            snowmen[smIdx].attachedWindowID = nil
            snowmen[smIdx].vy = 0
            draggedSnowmanID = snowmen[smIdx].id
            dragOffset = CGVector(dx: snowmen[smIdx].x - Double(point.x), dy: snowmen[smIdx].y - Double(point.y))
            onSelectSnowman?(snowmen[smIdx].id)
            return
        }

        // 2. Pick up an existing resting Snowball directly
        if let sbIdx = snowballs.lastIndex(where: {
            !$0.isThrown &&
            !(quiet && $0.attachedWindowID != nil) &&
            hypot(Double(point.x) - $0.x, Double(point.y) - $0.y) <= $0.radius + 14.0
        }) {
            snowballs[sbIdx].isBeingDragged = true
            snowballs[sbIdx].attachedWindowID = nil
            snowballs[sbIdx].vx = 0
            snowballs[sbIdx].vy = 0
            draggedSnowballID = snowballs[sbIdx].id
            dragOffset = CGVector(dx: snowballs[sbIdx].x - Double(point.x), dy: snowballs[sbIdx].y - Double(point.y))
            updateSnapPreview(forBallAt: sbIdx)
            return
        }

        // 2.5 Click Bulldozer to boost/honk with sparkles!
        if hitTestBulldozer(at: point, settings: settings) {
            spawnBurst(at: CGPoint(x: bulldozer.x, y: groundBaseY + bulldozer.spriteHeight * 0.65), count: 10, speed: 90, includeSparkles: true)
            return
        }

        if hitTestMiniTruck(at: point, settings: settings) {
            spawnBurst(at: CGPoint(x: miniTruck.x, y: miniTruck.y + miniTruck.spriteHeight * 0.65), count: 10, speed: 85, includeSparkles: true)
            return
        }

        // 3. Pick snow directly from ground or window ledge to start rolling a Snowball!
        guard isPointOnSnowSurface(point, settings: settings) else { return }

        _ = scoopFromGround(at: Double(point.x), radius: 14.0, amount: 1.5)
        let newBall = Snowball(
            x: Double(point.x),
            y: max(groundBaseY + 12.5, Double(point.y)),
            radius: 12.5,
            isBeingDragged: true,
            style: SnowmanStyle(hat: settings.defaultHat, scarf: settings.defaultScarf, accessory: settings.defaultAccessory)
        )
        snowballs.append(newBall)
        draggedSnowballID = newBall.id
        dragOffset = .zero
        spawnBurst(at: point, count: 6, speed: 55, includeSparkles: false)
    }

    public func pointerDragged(to point: CGPoint, settings: SnowSettings, optionHeld: Bool = false) {
        let dx = Double(point.x - lastDragPoint.x)
        let dy = Double(point.y - lastDragPoint.y)
        let dist = hypot(dx, dy)
        lastDragVelocity = CGVector(dx: dx * 40.0, dy: dy * 40.0)
        currentCursorPoint = point

        if isBrushing || optionHeld {
            applyBrush(from: lastDragPoint, to: point, optionHeld: true, settings: settings)
            lastDragPoint = point
            return
        }

        if let smID = draggedSnowmanID, let idx = snowmen.firstIndex(where: { $0.id == smID }) {
            snowmen[idx].x = min(max(24, Double(point.x) + Double(dragOffset.dx)), screenSize.width - 24)
            snowmen[idx].y = max(groundBaseY, Double(point.y) + Double(dragOffset.dy))
        } else if let sbID = draggedSnowballID, let idx = snowballs.firstIndex(where: { $0.id == sbID }) {
            snowballs[idx].x = min(max(12, Double(point.x) + Double(dragOffset.dx)), screenSize.width - 12)
            snowballs[idx].y = max(groundBaseY + snowballs[idx].radius * 0.5, Double(point.y) + Double(dragOffset.dy))

            if snowballs[idx].totalBallCount == 1 {
                let bx = snowballs[idx].x
                let by = snowballs[idx].y
                let r = snowballs[idx].radius
                let bottomY = by - r
                var scooped: Float = 0

                // 1. Check touching ground snowbank
                let gH = groundHeight(at: bx)
                let gTop = groundBaseY + gH
                if settings.accumulateOnGround && gH > 0.8 && bottomY <= gTop + 10.0 && by >= groundBaseY - 4.0 {
                    scooped += scoopFromGround(at: bx, radius: r, amount: Float(dist * 0.14))
                }

                // 2. Check touching window-top snow cap
                if settings.layerMode == .overWindows && settings.accumulateOnWindows && !isQuietFullScreen(settings: settings) {
                    for wid in orderedWindowIDs {
                        guard var ledge = windowLedges[wid] else { continue }
                        let topY = Double(ledge.frame.maxY)
                        if bottomY >= topY - 8.0 && bottomY <= topY + 24.0 {
                            if ledge.visibleSpans.contains(where: { bx >= $0.minX && bx <= $0.maxX }) {
                                let relIdx = max(0, min(ledge.heights.count - 1, Int(round((bx - Double(ledge.frame.minX)) / ledge.step))))
                                let lh = Double(ledge.heights[relIdx])
                                if lh > 0.8 && bottomY <= topY + lh + 10.0 {
                                    scooped += scoopFromLedge(&ledge, x: bx, radius: r, amount: Float(dist * 0.14))
                                    windowLedges[wid] = ledge
                                    break
                                }
                            }
                        }
                    }
                }

                // Only grow when actually touching & scooping snow (not in mid-air!)
                if scooped > 0.05 {
                    snowballs[idx].radius = min(46.0, snowballs[idx].radius + dist * 0.082)
                    snowballs[idx].rotation += dx / max(10.0, snowballs[idx].radius)
                    if dist > 4.0 && Int.random(in: 0...2) == 0 {
                        spawnBurst(at: CGPoint(x: bx, y: by - snowballs[idx].radius * 0.7), count: 2, speed: 45, includeSparkles: false)
                    }
                }
            }
            updateSnapPreview(forBallAt: idx)
        }

        lastDragPoint = point
    }

    public func pointerUp(at point: CGPoint, settings: SnowSettings) {
        currentCursorPoint = point
        isBrushing = false

        if let smID = draggedSnowmanID, let idx = snowmen.firstIndex(where: { $0.id == smID }) {
            snowmen[idx].isBeingDragged = false
            let allowWindows = settings.layerMode == .overWindows && !isQuietFullScreen(settings: settings)
            let surface = findSurfaceY(atX: snowmen[idx].x, currentBottomY: snowmen[idx].y + 18.0, attachedWindowID: nil, allowWindows: allowWindows)
            if abs(snowmen[idx].y - surface.y) < 28.0 {
                snowmen[idx].y = surface.y
                snowmen[idx].attachedWindowID = surface.windowID
                if let wid = surface.windowID, let ledge = windowLedges[wid] {
                    snowmen[idx].attachedWindowOffsetX = snowmen[idx].x - Double(ledge.frame.minX)
                }
                snowmen[idx].bounceAmplitude = 0.2
            }
            draggedSnowmanID = nil
            onSnowmenChanged?(snowmen)
        }

        if let sbID = draggedSnowballID, let idx = snowballs.firstIndex(where: { $0.id == sbID }) {
            snowballs[idx].isBeingDragged = false
            if let preview = snapPreview,
               let targetIdx = snowballs.firstIndex(where: { $0.id == preview.targetBallID }),
               targetIdx != idx {
                let draggedRadius = snowballs[idx].radius
                snowballs[targetIdx].stackedChildren.append(draggedRadius)
                snowballs[targetIdx].squashX = 1.18
                snowballs[targetIdx].squashY = 0.84
                snowballs.remove(at: idx)

                let adjustedTargetIdx = idx < targetIdx ? targetIdx - 1 : targetIdx
                let completedTarget = snowballs[adjustedTargetIdx]

                if completedTarget.totalBallCount >= 3 {
                    let sortedRadii = ([completedTarget.radius] + completedTarget.stackedChildren).sorted(by: >)
                    let baseR = max(20.0, sortedRadii[0])
                    let midR = max(14.0, min(baseR * 0.86, sortedRadii[1]))
                    let headR = max(11.0, min(midR * 0.86, sortedRadii[2]))
                    var sm = Snowman(
                        x: completedTarget.x,
                        y: completedTarget.y - completedTarget.radius * 0.82,
                        baseRadius: baseR,
                        midRadius: midR,
                        headRadius: headR,
                        style: SnowmanStyle(hat: settings.defaultHat, scarf: settings.defaultScarf, accessory: settings.defaultAccessory),
                        attachedWindowID: completedTarget.attachedWindowID,
                        attachedWindowOffsetX: completedTarget.attachedWindowOffsetX
                    )
                    sm.bounceAmplitude = 0.34
                    sm.waveBoost = 1.0
                    snowballs.remove(at: adjustedTargetIdx)
                    snowmen.append(sm)
                    onSelectSnowman?(sm.id)
                    onSnowmenChanged?(snowmen)
                    spawnBurst(at: CGPoint(x: sm.x, y: sm.midCenterY), count: 36, speed: 190, includeSparkles: true)
                } else {
                    spawnBurst(at: CGPoint(x: preview.x, y: preview.y), count: 14, speed: 110, includeSparkles: true)
                }
            } else {
                snowballs[idx].vx = min(max(-240, Double(lastDragVelocity.dx)), 240)
                snowballs[idx].vy = min(max(-40, Double(lastDragVelocity.dy)), 220)
            }
            draggedSnowballID = nil
            snapPreview = nil
        }
    }

    public func spawnQuickSnowman(at point: CGPoint, settings: SnowSettings) {
        let allowWindows = settings.layerMode == .overWindows && !isQuietFullScreen(settings: settings)
        let surface = findSurfaceY(atX: Double(point.x), currentBottomY: Double(point.y) + 12.0, attachedWindowID: nil, allowWindows: allowWindows)
        let onWindow = surface.windowID != nil
        let scale = onWindow ? 0.78 : Double.random(in: 0.92...1.12)
        var sm = Snowman(
            x: Double(point.x),
            y: surface.y,
            baseRadius: 31.0 * scale,
            midRadius: 23.0 * scale,
            headRadius: 16.5 * scale,
            style: SnowmanStyle(hat: settings.defaultHat, scarf: settings.defaultScarf, accessory: settings.defaultAccessory),
            attachedWindowID: surface.windowID,
            attachedWindowOffsetX: surface.windowID.flatMap { windowLedges[$0] }.map { Double(point.x) - Double($0.frame.minX) } ?? 0
        )
        sm.bounceAmplitude = 0.28
        sm.waveBoost = 1.0
        snowmen.append(sm)
        onSelectSnowman?(sm.id)
        onSnowmenChanged?(snowmen)
        spawnBurst(at: CGPoint(x: sm.x, y: sm.y + sm.totalHeight * 0.45), count: 24, speed: 150, includeSparkles: true)
    }

    public func throwSnowball(id: UUID, velocity: CGVector = CGVector(dx: 420, dy: 340)) {
        guard let idx = snowballs.firstIndex(where: { $0.id == id }) else { return }
        snowballs[idx].isThrown = true
        snowballs[idx].attachedWindowID = nil
        snowballs[idx].vx = Double(velocity.dx)
        snowballs[idx].vy = Double(velocity.dy)
    }

    public func deleteSnowball(id: UUID) {
        guard let idx = snowballs.firstIndex(where: { $0.id == id }) else { return }
        let b = snowballs[idx]
        spawnBurst(at: CGPoint(x: b.x, y: b.y), count: 16, speed: 120, includeSparkles: false)
        snowballs.remove(at: idx)
    }

    private func updateSnapPreview(forBallAt idx: Int) {
        let ball = snowballs[idx]
        guard ball.totalBallCount == 1 else {
            snapPreview = nil
            return
        }
        var best: SnapPreview?
        var bestDist = Double.greatestFiniteMagnitude

        for (j, other) in snowballs.enumerated() where j != idx && !other.isThrown && other.totalBallCount < 3 {
            let socketY = other.nextStackSocketY + ball.radius * 0.72
            let dx = abs(ball.x - other.x)
            let dy = abs(ball.y - socketY)
            let snapRangeX = max(other.radius, 28.0) * 1.4
            if dx <= snapRangeX && dy <= 52.0 {
                let d = hypot(dx, dy)
                if d < bestDist {
                    bestDist = d
                    best = SnapPreview(targetBallID: other.id, x: other.x, y: socketY, radius: ball.radius)
                }
            }
        }
        snapPreview = best
    }

    private func applyBrush(from p0: CGPoint, to p1: CGPoint, optionHeld: Bool, settings: SnowSettings) {
        let dx = Double(p1.x - p0.x)
        let bx = Double(p1.x)
        let by = Double(p1.y)

        // Check window ledges first if over windows
        if settings.layerMode == .overWindows {
            for wid in orderedWindowIDs {
                guard var ledge = windowLedges[wid] else { continue }
                let topY = Double(ledge.frame.maxY)
                if abs(by - topY) < 28 && bx >= Double(ledge.frame.minX) && bx <= Double(ledge.frame.maxX) {
                    let relX = bx - Double(ledge.frame.minX)
                    let center = Int(round(relX / ledge.step))
                    for offset in -4...4 {
                        let idx = center + offset
                        guard idx >= 0 && idx < ledge.heights.count else { continue }
                        let removed = min(ledge.heights[idx], 3.5)
                        ledge.heights[idx] -= removed
                        if removed > 0.5 && Int.random(in: 0...1) == 0 {
                            spawnSnowCascade(at: CGPoint(x: bx + Double(offset) * 4, y: topY + 2), count: 1)
                        }
                    }
                    windowLedges[wid] = ledge
                }
            }
        }

        // Ground brush
        let gTop = groundBaseY + groundHeight(at: bx)
        if by <= gTop + 48 {
            if optionHeld {
                _ = scoopFromGround(at: bx, radius: 28, amount: 4.5)
                spawnBurst(at: p1, count: 2, speed: 45, includeSparkles: false)
            } else {
                // Push snow in drag direction!
                let dir = dx >= 0 ? 1.0 : -1.0
                let scooped = scoopFromGround(at: bx - dir * 8.0, radius: 22.0, amount: 2.2)
                depositOnGround(at: bx + dir * 20.0, amount: max(0.8, scooped * 0.45))
                if abs(dx) > 2.0 {
                    spawnBurst(at: CGPoint(x: bx, y: gTop + 3), count: 2, speed: 60, includeSparkles: false)
                }
            }
        }
    }

    // MARK: - Actions & Customization

    public func triggerWindGust(direction: Double = 1.0) {
        gustTarget = direction * 0.9
        gustTimer = 2.5
        for fIdx in snowflakes.indices {
            snowflakes[fIdx].vx += direction * Double.random(in: 90...220)
            snowflakes[fIdx].vy += Double.random(in: -20...45)
        }
        // Shed a portion of window ledge snow dramatically!
        let keys = Array(windowLedges.keys)
        for wid in keys {
            guard var ledge = windowLedges[wid] else { continue }
            for i in ledge.heights.indices where ledge.heights[i] > 2.0 {
                let drop = ledge.heights[i] * 0.45
                ledge.heights[i] -= drop
                if Int.random(in: 0...3) == 0 {
                    let wx = Double(ledge.frame.minX) + Double(i) * ledge.step
                    let wy = Double(ledge.frame.maxY) + Double(ledge.heights[i])
                    burstParticles.append(BurstParticle(
                        x: wx, y: wy,
                        vx: direction * Double.random(in: 90...190),
                        vy: Double.random(in: -20...40),
                        radius: Double.random(in: 2.0...4.2),
                        age: 0, maxAge: 1.8, isSparkle: false, gravityScale: 0.55
                    ))
                }
            }
            windowLedges[wid] = ledge
        }
        for i in snowmen.indices {
            snowmen[i].waveBoost = 1.0
            snowmen[i].scarfPhase += 0.8
        }
    }

    public func updateSnowmanStyle(id: UUID, transform: (inout SnowmanStyle) -> Void) {
        guard let idx = snowmen.firstIndex(where: { $0.id == id }) else { return }
        transform(&snowmen[idx].style)
        snowmen[idx].bounceAmplitude = 0.20
        snowmen[idx].waveBoost = 0.7
        spawnBurst(at: CGPoint(x: snowmen[idx].x, y: snowmen[idx].headCenterY), count: 14, speed: 100, includeSparkles: true)
        onSnowmenChanged?(snowmen)
    }

    public func deleteSnowman(id: UUID) {
        guard let idx = snowmen.firstIndex(where: { $0.id == id }) else { return }
        let sm = snowmen[idx]
        spawnBurst(at: CGPoint(x: sm.x, y: sm.midCenterY), count: 32, speed: 170, includeSparkles: true)
        snowmen.remove(at: idx)
        onSelectSnowman?(nil)
        onSnowmenChanged?(snowmen)
    }

    public func clearSnowmen() {
        for sm in snowmen {
            spawnBurst(at: CGPoint(x: sm.x, y: sm.midCenterY), count: 22, speed: 150, includeSparkles: true)
        }
        snowmen.removeAll()
        snowballs.removeAll()
        onSelectSnowman?(nil)
        onSnowmenChanged?(snowmen)
    }

    public func meltAllSnow() {
        for i in groundHeights.indices { groundHeights[i] = 0 }
        for wid in Array(windowLedges.keys) {
            if var ledge = windowLedges[wid] {
                for i in ledge.heights.indices { ledge.heights[i] = 0 }
                windowLedges[wid] = ledge
            }
        }
        splats.removeAll()
        snowballs.removeAll()
    }

    public func spawnBurst(at point: CGPoint, count: Int, speed: Double, includeSparkles: Bool) {
        for k in 0..<count {
            let angle = Double.random(in: 0...(Double.pi * 2))
            let spd = Double.random(in: speed * 0.3...speed)
            burstParticles.append(BurstParticle(
                x: Double(point.x),
                y: Double(point.y),
                vx: cos(angle) * spd,
                vy: sin(angle) * spd + speed * 0.22,
                radius: Double.random(in: 2.0...4.8),
                age: 0,
                maxAge: Double.random(in: 0.45...0.95),
                isSparkle: includeSparkles && (k % 3 == 0),
                gravityScale: 0.9
            ))
        }
    }
}
