import Testing
import Foundation
import CoreGraphics
@testable import SnowfallCore

@Suite("SnowfallCore Physics & Geometry Tests")
struct SnowfallCoreTests {
    @Test("Window occlusion splits back window top edge spans cleanly")
    func windowOcclusionSplitting() {
        let backWindow = WindowGeometry.RawWindow(
            windowID: 1,
            cocoaFrame: CGRect(x: 100, y: 100, width: 600, height: 400)
        )
        let frontWindow = WindowGeometry.RawWindow(
            windowID: 2,
            cocoaFrame: CGRect(x: 250, y: 200, width: 200, height: 350)
        )
        let ledges = WindowGeometry.computeVisibleLedges(
            windowsFrontToBack: [frontWindow, backWindow],
            screenSize: CGSize(width: 1440, height: 900),
            maxAllowedTopY: 860
        )

        #expect(ledges.count == 2)
        #expect(ledges[0].windowID == 2)
        #expect(ledges[0].visibleTopSpans.count == 1)
        #expect(abs(ledges[0].visibleTopSpans[0].minX - 250) < 0.1)
        #expect(abs(ledges[0].visibleTopSpans[0].maxX - 450) < 0.1)

        #expect(ledges[1].windowID == 1)
        #expect(ledges[1].visibleTopSpans.count == 2)
        #expect(abs(ledges[1].visibleTopSpans[0].minX - 100) < 0.1)
        #expect(abs(ledges[1].visibleTopSpans[0].maxX - 250) < 0.1)
        #expect(abs(ledges[1].visibleTopSpans[1].minX - 450) < 0.1)
        #expect(abs(ledges[1].visibleTopSpans[1].maxX - 700) < 0.1)
    }

    @Test("Full-screen front window has no ledge and occludes windows behind it")
    func fullScreenWindowFilteringAndOcclusion() {
        let fullFront = WindowGeometry.RawWindow(
            windowID: 10,
            cocoaFrame: CGRect(x: 0, y: 0, width: 1440, height: 870)
        )
        let hiddenBack = WindowGeometry.RawWindow(
            windowID: 11,
            cocoaFrame: CGRect(x: 200, y: 150, width: 500, height: 350)
        )
        let ledges = WindowGeometry.computeVisibleLedges(
            windowsFrontToBack: [fullFront, hiddenBack],
            screenSize: CGSize(width: 1440, height: 900),
            maxAllowedTopY: 860
        )
        #expect(ledges.isEmpty)
    }

    @Test("Direct snow picking and stacking 3 snowballs creates a Snowman without any mode switch")
    func directPickAndStackThreeSnowballsCreatesSnowman() {
        let settings = SnowSettings(defaults: UserDefaults(suiteName: "test.directRollAndStack")!)
        let sim = SnowSimulation(screenSize: CGSize(width: 1200, height: 800))

        // Hovering in empty sky is click-through; hovering over bottom snowbank is interactive
        #expect(!sim.canInteract(at: CGPoint(x: 300, y: 300), settings: settings))
        #expect(sim.canInteract(at: CGPoint(x: 300, y: 8), settings: settings))

        // 1. Pick snow directly from bottom snowbank and roll 1st ball
        sim.pointerDown(at: CGPoint(x: 300, y: 8), settings: settings)
        #expect(sim.isDragging)
        for dx in stride(from: 10.0, through: 220.0, by: 20.0) {
            sim.pointerDragged(to: CGPoint(x: 300 + dx, y: 14), settings: settings)
        }
        sim.pointerUp(at: CGPoint(x: 520, y: 14), settings: settings)
        #expect(sim.snowballs.count == 1)
        #expect(sim.snowballs[0].radius > 20.0)

        let baseX = sim.snowballs[0].x
        let baseNextY = sim.snowballs[0].nextStackSocketY

        // 2. Pick snow again and drag onto 1st ball
        sim.pointerDown(at: CGPoint(x: 120, y: 8), settings: settings)
        for dx in stride(from: 10.0, through: 100.0, by: 20.0) {
            sim.pointerDragged(to: CGPoint(x: 120 + dx, y: 14), settings: settings)
        }
        sim.pointerDragged(to: CGPoint(x: baseX, y: baseNextY + 14), settings: settings)
        #expect(sim.snapPreview != nil)
        sim.pointerUp(at: CGPoint(x: baseX, y: baseNextY + 14), settings: settings)

        #expect(sim.snowballs.count == 1)
        #expect(sim.snowballs[0].totalBallCount == 2)
        #expect(sim.snowmen.isEmpty)

        // 3. Pick 3rd snowball and stack -> completes Snowman!
        let headSocketY = sim.snowballs[0].nextStackSocketY
        sim.pointerDown(at: CGPoint(x: 800, y: 8), settings: settings)
        sim.pointerDragged(to: CGPoint(x: 840, y: 14), settings: settings)
        sim.pointerDragged(to: CGPoint(x: baseX, y: headSocketY + 12), settings: settings)
        #expect(sim.snapPreview != nil)
        sim.pointerUp(at: CGPoint(x: baseX, y: headSocketY + 12), settings: settings)

        #expect(sim.snowballs.isEmpty)
        #expect(sim.snowmen.count == 1)
        let sm = sim.snowmen[0]
        #expect(sm.baseRadius >= sm.midRadius)
        #expect(sm.midRadius >= sm.headRadius)
        #expect(sim.canInteract(at: CGPoint(x: sm.x, y: sm.midCenterY), settings: settings))

        // Verify moving a snowball in empty air does NOT grow its radius
        sim.pointerDown(at: CGPoint(x: 900, y: 8), settings: settings)
        sim.pointerDragged(to: CGPoint(x: 900, y: 300), settings: settings)
        let airStartRadius = sim.snowballs[0].radius
        for dx in stride(from: 20.0, through: 200.0, by: 20.0) {
            sim.pointerDragged(to: CGPoint(x: 900 + dx, y: 300), settings: settings)
        }
        #expect(abs(sim.snowballs[0].radius - airStartRadius) < 0.001)
        sim.pointerUp(at: CGPoint(x: 1100, y: 300), settings: settings)
    }

    @Test("Window-perched snowman rides with window and detaches when window closes")
    func snowmanWindowAttachmentAndDetachment() {
        let settings = SnowSettings(defaults: UserDefaults(suiteName: "test.windowAttach")!)
        let sim = SnowSimulation(screenSize: CGSize(width: 1200, height: 800))

        let w1 = TrackedWindow(
            windowID: 42,
            cocoaFrame: CGRect(x: 300, y: 120, width: 400, height: 300),
            visibleTopSpans: [(300, 700)]
        )
        sim.syncTrackedWindows([w1], allowAccumulation: true)

        sim.spawnQuickSnowman(at: CGPoint(x: 500, y: 425), settings: settings)

        #expect(sim.snowmen.count == 1)
        #expect(sim.snowmen[0].attachedWindowID == 42)
        #expect(abs(sim.snowmen[0].y - 420) < 0.1)

        let w1Moved = TrackedWindow(
            windowID: 42,
            cocoaFrame: CGRect(x: 380, y: 160, width: 400, height: 300),
            visibleTopSpans: [(380, 780)]
        )
        sim.syncTrackedWindows([w1Moved], allowAccumulation: true)
        #expect(abs(sim.snowmen[0].x - 580) < 0.1)
        #expect(abs(sim.snowmen[0].y - 460) < 0.1)

        sim.syncTrackedWindows([], allowAccumulation: true)
        sim.syncTrackedWindows([], allowAccumulation: true)
        #expect(sim.snowmen[0].attachedWindowID == nil)
        #expect(!sim.burstParticles.isEmpty)
    }

    @Test("Snowman persistence saves and reloads styles accurately")
    func persistenceRoundTrip() {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("snowfall-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let store = SnowPersistence(fileURL: tempURL)
        let sm = Snowman(
            x: 420,
            y: 12,
            style: SnowmanStyle(hat: .santaHat, scarf: .glacier, accessory: .sunglasses)
        )
        let payload = SnowPersistencePayload(snowmenByDisplayKey: ["display-1": [sm]])
        store.save(payload)

        let loaded = store.load()
        #expect(loaded.snowmenByDisplayKey["display-1"]?.count == 1)
        #expect(loaded.snowmenByDisplayKey["display-1"]?.first?.style == sm.style)
    }

    @Test("Throwing a snowball hits a snowman and triggers blush/splat")
    func throwSnowballHitsSnowman() {
        let settings = SnowSettings(defaults: UserDefaults(suiteName: "test.throwBrush")!)
        let sim = SnowSimulation(screenSize: CGSize(width: 1200, height: 800))

        sim.spawnQuickSnowman(at: CGPoint(x: 500, y: 12), settings: settings)
        #expect(sim.snowmen.count == 1)

        // Pick a snowball from ground left of snowman and throw toward torso
        sim.pointerDown(at: CGPoint(x: 340, y: 8), settings: settings)
        sim.pointerUp(at: CGPoint(x: 340, y: 8), settings: settings)
        #expect(sim.snowballs.count == 1)

        sim.throwSnowball(id: sim.snowballs[0].id, velocity: CGVector(dx: 380, dy: 240))
        #expect(sim.snowballs[0].isThrown)

        for _ in 0..<50 {
            sim.step(dt: 0.016, settings: settings)
        }
        #expect(sim.snowmen[0].blushAmount > 0.05)
        #expect(!sim.splats.isEmpty)
    }

    @Test("Full-screen detection triggers on true full screen, not normal or auto-hide-menu-bar desktop windows")
    func fullScreenDetection() {
        let screenSize = CGSize(width: 1440, height: 900)
        let desktopVisible = CGRect(x: 0, y: 0, width: 1440, height: 870)

        let normalWindow = WindowGeometry.RawWindow(
            windowID: 1,
            cocoaFrame: CGRect(x: 120, y: 70, width: 1200, height: 780)
        )
        #expect(!WindowGeometry.isFullScreenCovering(
            windowsFrontToBack: [normalWindow],
            screenSize: screenSize,
            visibleLocalFrame: desktopVisible
        ))

        // Regular zoomed/maximized app window below the menu bar should still let snow fall
        let zoomedNormalWindow = WindowGeometry.RawWindow(
            windowID: 2,
            cocoaFrame: CGRect(x: 0, y: 0, width: 1440, height: 870)
        )
        #expect(!WindowGeometry.isFullScreenCovering(
            windowsFrontToBack: [zoomedNormalWindow],
            screenSize: screenSize,
            visibleLocalFrame: desktopVisible
        ))

        // Empty desktop with auto-hidden menu bar should NOT be mistaken for full screen
        #expect(!WindowGeometry.isFullScreenCovering(
            windowsFrontToBack: [],
            screenSize: screenSize,
            visibleLocalFrame: CGRect(x: 0, y: 0, width: 1440, height: 900)
        ))

        // True full-screen app covering full display
        let trueFullScreen = WindowGeometry.RawWindow(
            windowID: 3,
            cocoaFrame: CGRect(x: 0, y: 0, width: 1440, height: 900)
        )
        #expect(WindowGeometry.isFullScreenCovering(
            windowsFrontToBack: [trueFullScreen],
            screenSize: screenSize,
            visibleLocalFrame: CGRect(x: 0, y: 0, width: 1440, height: 900)
        ))
    }

    @Test("Bottom-only full-screen mode pauses falling snow until Snow in Full Screen is turned on")
    func bottomOnlyFullScreenKeepsBottomSnowAndSnowmen() {
        let settings = SnowSettings(defaults: UserDefaults(suiteName: "test.bottomOnlyFS")!)
        settings.bottomOnlyInFullScreen = true
        let sim = SnowSimulation(screenSize: CGSize(width: 1200, height: 800))

        sim.spawnQuickSnowman(at: CGPoint(x: 400, y: 10), settings: settings)
        #expect(sim.snowmen.count == 1)
        #expect(!sim.snowflakes.isEmpty)

        sim.isScreenFullScreen = true
        for _ in 0..<25 {
            sim.step(dt: 0.03, settings: settings)
        }
        #expect(sim.fallingSnowAlpha == 0.0)
        #expect(sim.snowflakes.isEmpty)
        #expect(sim.snowmen.count == 1)
        #expect(sim.groundHeight(at: 400) > 0.0)

        // Turning ON Snow in Full Screen resumes falling snow even while full screen
        settings.snowInFullScreen = true
        #expect(!settings.bottomOnlyInFullScreen)
        for _ in 0..<25 {
            sim.step(dt: 0.03, settings: settings)
        }
        #expect(sim.fallingSnowAlpha > 0.8)
        #expect(!sim.snowflakes.isEmpty)
    }

    @Test("Snowplow automatically triggers at snow height limit, drives off-screen, and keeps snowmen safe")
    func snowplowAutoTriggersAndClearsOffscreen() {
        let settings = SnowSettings(defaults: UserDefaults(suiteName: "test.snowplowOffscreen")!)
        settings.enableBulldozer = true
        settings.autoPlowSnow = true
        settings.plowHeightLimit = 38.0
        settings.isSnowing = false

        // Secondary screen without snowplow does not start
        let screen2 = SnowSimulation(screenSize: CGSize(width: 1000, height: 700), hasSnowPlow: false)
        screen2.triggerBulldozerPlow()
        #expect(screen2.bulldozer.phase == .idleOffscreen)

        // Primary screen with snowplow
        let sim = SnowSimulation(screenSize: CGSize(width: 800, height: 600), hasSnowPlow: true)
        sim.spawnQuickSnowman(at: CGPoint(x: 400, y: 10), settings: settings)
        let beforePlowHeight = sim.groundHeight(at: 200)

        // Below limit -> stays idle offscreen
        sim.bulldozer.autoCooldown = 0
        sim.step(dt: 0.02, settings: settings)
        #expect(sim.bulldozer.phase == .idleOffscreen)

        // Drop a high snowball to build deep snow above height limit (> 30pt peak)
        sim.pointerDown(at: CGPoint(x: 240, y: 8), settings: settings)
        sim.pointerDragged(to: CGPoint(x: 340, y: 12), settings: settings)
        sim.pointerDragged(to: CGPoint(x: 240, y: 400), settings: settings)
        sim.pointerUp(at: CGPoint(x: 240, y: 400), settings: settings)
        for _ in 0..<80 {
            sim.step(dt: 0.02, settings: settings)
        }

        // Lower height limit to 14pt so starter snow triggers automatically!
        settings.plowHeightLimit = 14.0
        sim.bulldozer.autoCooldown = 0
        sim.step(dt: 0.02, settings: settings)
        #expect(sim.bulldozer.phase == .drivingAcross)

        var sawFullScoop = false
        for _ in 0..<450 {
            sim.step(dt: 0.025, settings: settings)
            if sim.bulldozer.scoopSnowAmount > 0.1 { sawFullScoop = true }
            if sim.bulldozer.phase == .idleOffscreen {
                break
            }
        }

        #expect(sawFullScoop)
        #expect(sim.bulldozer.phase == .idleOffscreen)
        #expect(sim.bulldozer.scoopSnowAmount == 0.0)
        #expect(sim.groundHeight(at: 200) < beforePlowHeight * 0.55)
        #expect(sim.snowmen.count == 1)
    }

    @Test("Dropping a snowman or snowball from a height breaks it, while low drops survive")
    func fallFromHeightBreaksSnowmanAndSnowball() {
        let settings = SnowSettings(defaults: UserDefaults(suiteName: "test.fallBreak")!)
        settings.isSnowing = false
        let sim = SnowSimulation(screenSize: CGSize(width: 1000, height: 700))

        // 1. Spawn snowman and drop from LOW height (~40pt) -> should survive
        sim.spawnQuickSnowman(at: CGPoint(x: 300, y: 10), settings: settings)
        #expect(sim.snowmen.count == 1)
        sim.pointerDown(at: CGPoint(x: 300, y: 30), settings: settings)
        sim.pointerDragged(to: CGPoint(x: 300, y: 55), settings: settings)
        sim.pointerUp(at: CGPoint(x: 300, y: 55), settings: settings)
        for _ in 0..<40 {
            sim.step(dt: 0.02, settings: settings)
        }
        #expect(sim.snowmen.count == 1)

        // 2. Pick up same snowman, lift HIGH (~350pt), and drop -> breaks and blends smoothly into taller snow hill!
        let beforeSmCenter = sim.groundHeight(at: 300)
        let beforeSmNeighbor = sim.groundHeight(at: 340)
        sim.pointerDown(at: CGPoint(x: 300, y: 30), settings: settings)
        sim.pointerDragged(to: CGPoint(x: 300, y: 360), settings: settings)
        sim.pointerUp(at: CGPoint(x: 300, y: 360), settings: settings)
        for _ in 0..<80 {
            sim.step(dt: 0.02, settings: settings)
        }
        #expect(sim.snowmen.isEmpty)
        #expect(sim.groundHeight(at: 300) > beforeSmCenter + 8.0)
        #expect(sim.groundHeight(at: 340) > beforeSmNeighbor + 3.0)

        // 3. Pick snowball from ground, test low drop survives, high drop breaks & blends snow height!
        sim.pointerDown(at: CGPoint(x: 600, y: 8), settings: settings)
        sim.pointerDragged(to: CGPoint(x: 600, y: 40), settings: settings)
        sim.pointerUp(at: CGPoint(x: 600, y: 40), settings: settings)
        for _ in 0..<30 {
            sim.step(dt: 0.02, settings: settings)
        }
        #expect(sim.snowballs.count == 1)

        let beforeBallCenter = sim.groundHeight(at: 600)
        sim.pointerDown(at: CGPoint(x: 600, y: 20), settings: settings)
        sim.pointerDragged(to: CGPoint(x: 600, y: 360), settings: settings)
        sim.pointerUp(at: CGPoint(x: 600, y: 360), settings: settings)
        for _ in 0..<80 {
            sim.step(dt: 0.02, settings: settings)
        }
        #expect(sim.snowballs.isEmpty)
        #expect(sim.groundHeight(at: 600) > beforeBallCenter + 5.0)
    }

    @Test("Colorful rope mini-truck lowers onto snowy window, clears window snow, and hoists back up")
    func ropeMiniTruckClearsWindowSnow() {
        let settings = SnowSettings(defaults: UserDefaults(suiteName: "test.miniRopeTruck")!)
        settings.enableBulldozer = true
        settings.autoPlowSnow = true
        settings.plowHeightLimit = 20.0
        settings.isSnowing = false
        settings.layerMode = .overWindows
        settings.accumulateOnWindows = true

        let sim = SnowSimulation(screenSize: CGSize(width: 1000, height: 700), hasSnowPlow: true)
        let win = TrackedWindow(
            windowID: 77,
            cocoaFrame: CGRect(x: 200, y: 120, width: 420, height: 300), // topY = 420
            visibleTopSpans: [(200, 620)]
        )
        sim.syncTrackedWindows([win], allowAccumulation: true)

        // Drop a high snowball onto the window ledge to pile snow on top of the window
        sim.pointerDown(at: CGPoint(x: 350, y: 8), settings: settings)
        sim.pointerDragged(to: CGPoint(x: 350, y: 660), settings: settings)
        sim.pointerUp(at: CGPoint(x: 350, y: 660), settings: settings)
        for _ in 0..<70 {
            sim.step(dt: 0.02, settings: settings)
        }

        // Trigger auto-check when cooldown reaches 0
        sim.miniTruck.autoCooldown = 0
        sim.step(dt: 0.02, settings: settings)
        if sim.miniTruck.phase == .idle {
            _ = sim.triggerMiniTruckPlow(minPeakSnow: 1.0, minAvgSnow: 0.2)
        }
        #expect(sim.miniTruck.phase == .lowering)
        let firstColor = sim.miniTruck.color

        var sawClearing = false
        var sawHoisting = false
        for _ in 0..<450 {
            sim.step(dt: 0.025, settings: settings)
            if sim.miniTruck.phase == .clearingWindow { sawClearing = true }
            if sim.miniTruck.phase == .hoistingUp { sawHoisting = true }
            if sim.miniTruck.phase == .idle && sawHoisting { break }
        }

        #expect(sawClearing)
        #expect(sawHoisting)
        #expect(sim.miniTruck.phase == .idle)
        if let ledge = sim.windowLedges[77] {
            let maxRemaining = ledge.heights.max() ?? 0
            #expect(maxRemaining <= 4.5)
        }

        // Next dispatch cycles to a different color!
        _ = sim.triggerMiniTruckPlow(minPeakSnow: 0.1, minAvgSnow: 0.1)
        #expect(sim.miniTruck.color != firstColor)
    }

    @Test("Mini-truck collects window snow into a pile and dumps it to fall onto the ground snowbank")
    func miniTruckCollectsAndDropsWindowSnowToGround() {
        let settings = SnowSettings(defaults: UserDefaults(suiteName: "test.miniTruckCollectFall")!)
        settings.enableBulldozer = true
        settings.autoPlowSnow = false
        settings.isSnowing = false
        settings.layerMode = .overWindows
        settings.accumulateOnWindows = true
        settings.accumulateOnGround = true

        let sim = SnowSimulation(screenSize: CGSize(width: 900, height: 600), hasSnowPlow: true)
        let win = TrackedWindow(
            windowID: 88,
            cocoaFrame: CGRect(x: 150, y: 120, width: 420, height: 320), // topY = 440
            visibleTopSpans: [(150, 570)]
        )
        sim.syncTrackedWindows([win], allowAccumulation: true)

        // Pile substantial snow across the window top by dropping snowballs from height
        for dropX in [220.0, 320.0, 420.0] {
            sim.pointerDown(at: CGPoint(x: dropX, y: 10), settings: settings)
            sim.pointerDragged(to: CGPoint(x: dropX, y: 480), settings: settings)
            sim.pointerUp(at: CGPoint(x: dropX, y: 480), settings: settings)
            for _ in 0..<45 {
                sim.step(dt: 0.02, settings: settings)
            }
        }

        // Measure total ground snow before the mini-truck sweeps the window top
        let groundSumBefore = sim.groundHeights.reduce(0, +)

        let triggered = sim.triggerMiniTruckPlow(minPeakSnow: 1.0, minAvgSnow: 0.2)
        #expect(triggered)

        var maxScoopSeen = 0.0
        var maxCarriedSeen = 0.0
        var sawFallingGroundClumps = false

        for _ in 0..<600 {
            sim.step(dt: 0.025, settings: settings)
            if sim.miniTruck.phase == .clearingWindow {
                maxScoopSeen = max(maxScoopSeen, sim.miniTruck.scoopSnowAmount)
                maxCarriedSeen = max(maxCarriedSeen, sim.miniTruck.carriedSnowVolume)
            }
            if sim.burstParticles.contains(where: { $0.landsOnGround && $0.depositAmount > 0 }) {
                sawFallingGroundClumps = true
            }
        }

        let groundSumAfter = sim.groundHeights.reduce(0, +)

        #expect(maxScoopSeen > 0.25)
        #expect(maxCarriedSeen > 4.0)
        #expect(sawFallingGroundClumps)
        #expect(groundSumAfter > groundSumBefore + 5.0)
    }

    @Test("Shaking a window smoothly sheds top snow that fans out, falls, and spreads on ground")
    func windowShakeFallsAndSpreadsSnow() {
        let settings = SnowSettings(defaults: UserDefaults(suiteName: "test.windowShakeSpread")!)
        settings.isSnowing = false
        settings.layerMode = .overWindows
        settings.accumulateOnWindows = true
        settings.accumulateOnGround = true

        let sim = SnowSimulation(screenSize: CGSize(width: 1000, height: 700))
        let baseFrame = CGRect(x: 220, y: 140, width: 380, height: 320) // topY = 460
        sim.syncTrackedWindows([TrackedWindow(windowID: 91, cocoaFrame: baseFrame, visibleTopSpans: [(220, 600)])], allowAccumulation: true)

        // Pile snow along the window top
        for dropX in [290.0, 390.0, 490.0] {
            sim.pointerDown(at: CGPoint(x: dropX, y: 10), settings: settings)
            sim.pointerDragged(to: CGPoint(x: dropX, y: 500), settings: settings)
            sim.pointerUp(at: CGPoint(x: dropX, y: 500), settings: settings)
            for _ in 0..<45 { sim.step(dt: 0.02, settings: settings) }
        }

        let initialLedgeSum = sim.windowLedges[91]?.heights.reduce(0, +) ?? 0
        #expect(initialLedgeSum > 20.0)
        let groundSumBefore = sim.groundHeights.reduce(0, +)

        // Simulate back-and-forth window shake across 10 fresh 16ms frames
        var maxSpreadWidth: Double = 0
        var sawSpreadFlake = false
        let offsets: [CGFloat] = [22, -26, 28, -24, 24, -22, 18, -16, 12, 0]
        for dx in offsets {
            let f = CGRect(x: baseFrame.minX + dx, y: baseFrame.minY, width: baseFrame.width, height: baseFrame.height)
            sim.syncTrackedWindows([TrackedWindow(windowID: 91, cocoaFrame: f, visibleTopSpans: [(Double(f.minX), Double(f.maxX))])], allowAccumulation: true, pollDt: 0.016, isFreshPoll: true)
            sim.step(dt: 0.016, settings: settings)
            let falling = sim.burstParticles.filter { $0.landsOnGround && $0.spreadOnLand }
            if falling.count >= 4 {
                sawSpreadFlake = true
                let minX = falling.map(\.x).min() ?? 0
                let maxX = falling.map(\.x).max() ?? 0
                maxSpreadWidth = max(maxSpreadWidth, maxX - minX)
            }
        }

        let afterShakeLedgeSum = sim.windowLedges[91]?.heights.reduce(0, +) ?? 0
        #expect(afterShakeLedgeSum < initialLedgeSum * 0.85)
        #expect(sawSpreadFlake)
        #expect(maxSpreadWidth > 140.0)

        // Let all shaken flakes finish falling down and spreading onto the ground snowbank
        for _ in 0..<240 {
            sim.step(dt: 0.02, settings: settings)
        }
        let groundSumAfter = sim.groundHeights.reduce(0, +)
        #expect(groundSumAfter > groundSumBefore + 3.0)
    }
}
