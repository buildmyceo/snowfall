import Foundation
import CoreGraphics

public enum HatStyle: String, Codable, CaseIterable, Identifiable {
    case none
    case topHat
    case santaHat
    case beanie
    case crown
    case earmuffs

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "Bare"
        case .topHat: return "Top Hat"
        case .santaHat: return "Santa"
        case .beanie: return "Beanie"
        case .crown: return "Crown"
        case .earmuffs: return "Earmuffs"
        }
    }

    public var emoji: String {
        switch self {
        case .none: return "⚪️"
        case .topHat: return "🎩"
        case .santaHat: return "🎅"
        case .beanie: return "🧶"
        case .crown: return "👑"
        case .earmuffs: return "🎧"
        }
    }
}

public enum ScarfStyle: String, Codable, CaseIterable, Identifiable {
    case none
    case crimson
    case glacier
    case evergreen
    case golden

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "None"
        case .crimson: return "Crimson"
        case .glacier: return "Glacier"
        case .evergreen: return "Pine"
        case .golden: return "Gold"
        }
    }
}

public enum AccessoryStyle: String, Codable, CaseIterable, Identifiable {
    case classic
    case sunglasses
    case rosyPipe
    case candyCane
    case bowtie

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .classic: return "Classic"
        case .sunglasses: return "Cool"
        case .rosyPipe: return "Pipe"
        case .candyCane: return "Candy"
        case .bowtie: return "Bowtie"
        }
    }
}

public struct SnowmanStyle: Codable, Equatable {
    public var hat: HatStyle
    public var scarf: ScarfStyle
    public var accessory: AccessoryStyle

    public init(hat: HatStyle = .topHat, scarf: ScarfStyle = .crimson, accessory: AccessoryStyle = .classic) {
        self.hat = hat
        self.scarf = scarf
        self.accessory = accessory
    }
}

public struct Snowball: Identifiable, Codable, Equatable {
    public let id: UUID
    public var x: Double
    public var y: Double
    public var vx: Double
    public var vy: Double
    public var radius: Double
    public var rotation: Double
    public var squashX: Double
    public var squashY: Double
    public var isBeingDragged: Bool
    public var isThrown: Bool
    public var attachedWindowID: UInt32?
    public var attachedWindowOffsetX: Double
    public var stackedChildren: [Double] // radii stacked so far if building a snowman (base is self.radius, children are stacked balls)
    public var style: SnowmanStyle

    public init(
        id: UUID = UUID(),
        x: Double,
        y: Double,
        vx: Double = 0,
        vy: Double = 0,
        radius: Double = 14,
        rotation: Double = 0,
        squashX: Double = 1,
        squashY: Double = 1,
        isBeingDragged: Bool = false,
        isThrown: Bool = false,
        attachedWindowID: UInt32? = nil,
        attachedWindowOffsetX: Double = 0,
        stackedChildren: [Double] = [],
        style: SnowmanStyle = SnowmanStyle()
    ) {
        self.id = id
        self.x = x
        self.y = y
        self.vx = vx
        self.vy = vy
        self.radius = radius
        self.rotation = rotation
        self.squashX = squashX
        self.squashY = squashY
        self.isBeingDragged = isBeingDragged
        self.isThrown = isThrown
        self.attachedWindowID = attachedWindowID
        self.attachedWindowOffsetX = attachedWindowOffsetX
        self.stackedChildren = stackedChildren
        self.style = style
    }

    /// Top contact edge Y where the next stacked snowball sits
    public var nextStackSocketY: Double {
        var topY = y + radius * 0.78
        for childR in stackedChildren {
            topY += childR * 1.48
        }
        return topY
    }

    public var totalBallCount: Int {
        1 + stackedChildren.count
    }
}

public struct Snowman: Identifiable, Codable, Equatable {
    public let id: UUID
    public var x: Double
    public var y: Double // bottom resting Y (center of base sits at y + baseRadius * 0.85)
    public var vy: Double
    public var baseRadius: Double
    public var midRadius: Double
    public var headRadius: Double
    public var style: SnowmanStyle
    public var attachedWindowID: UInt32?
    public var attachedWindowOffsetX: Double
    public var bouncePhase: Double
    public var bounceAmplitude: Double
    public var blinkTimer: Double
    public var isBlinking: Bool
    public var wavePhase: Double
    public var waveBoost: Double
    public var blushAmount: Double
    public var lookOffsetX: Double
    public var lookOffsetY: Double
    public var scarfPhase: Double
    public var isBeingDragged: Bool

    public init(
        id: UUID = UUID(),
        x: Double,
        y: Double,
        baseRadius: Double = 32,
        midRadius: Double = 24,
        headRadius: Double = 17,
        style: SnowmanStyle = SnowmanStyle(),
        attachedWindowID: UInt32? = nil,
        attachedWindowOffsetX: Double = 0
    ) {
        self.id = id
        self.x = x
        self.y = y
        self.vy = 0
        self.baseRadius = baseRadius
        self.midRadius = midRadius
        self.headRadius = headRadius
        self.style = style
        self.attachedWindowID = attachedWindowID
        self.attachedWindowOffsetX = attachedWindowOffsetX
        self.bouncePhase = Double.random(in: 0...(Double.pi * 2))
        self.bounceAmplitude = 0.08
        self.blinkTimer = Double.random(in: 1.5...4.5)
        self.isBlinking = false
        self.wavePhase = Double.random(in: 0...(Double.pi * 2))
        self.waveBoost = 0
        self.blushAmount = 0
        self.lookOffsetX = 0
        self.lookOffsetY = 0
        self.scarfPhase = Double.random(in: 0...(Double.pi * 2))
        self.isBeingDragged = false
    }

    public var baseCenterY: Double { y + baseRadius * 0.82 }
    public var midCenterY: Double { baseCenterY + baseRadius * 0.78 + midRadius * 0.72 }
    public var headCenterY: Double { midCenterY + midRadius * 0.76 + headRadius * 0.72 }
    public var totalHeight: Double { (headCenterY + headRadius) - y }

    public func hitTest(_ point: CGPoint) -> Bool {
        let margin = 14.0
        let dx = abs(point.x - x)
        let maxR = max(baseRadius, midRadius, headRadius) + margin
        return dx <= maxR && point.y >= (y - margin) && point.y <= (headCenterY + headRadius + margin * 1.6)
    }
}

public struct SnowSplat: Identifiable {
    public let id = UUID()
    public var x: Double
    public var y: Double
    public var radius: Double
    public var rotation: Double
    public var age: Double = 0
    public var maxAge: Double = 6.5
    public var attachedWindowID: UInt32?
    public var windowOffsetX: Double = 0
    public var windowOffsetY: Double = 0
}

public struct Snowflake {
    public var x: Double
    public var y: Double
    public var vx: Double
    public var vy: Double
    public var radius: Double
    public var depth: Double       // 0.0 (far background) .. 1.0 (near foreground)
    public var flutterPhase: Double
    public var flutterSpeed: Double
    public var flutterAmp: Double
    public var rotation: Double
    public var spinSpeed: Double
    public var opacity: Double
    public var kind: UInt8         // 0 = soft puff, 1 = 6-point crystal star, 2 = tiny bokeh glint
}

public struct BurstParticle {
    public var x: Double
    public var y: Double
    public var vx: Double
    public var vy: Double
    public var radius: Double
    public var age: Double
    public var maxAge: Double
    public var isSparkle: Bool
    public var gravityScale: Double
    public var landsOnGround: Bool
    public var depositAmount: Float
    public var flutterPhase: Double
    public var flutterAmp: Double
    public var windSensitivity: Double
    public var spreadOnLand: Bool

    public init(
        x: Double,
        y: Double,
        vx: Double,
        vy: Double,
        radius: Double,
        age: Double,
        maxAge: Double,
        isSparkle: Bool,
        gravityScale: Double,
        landsOnGround: Bool = false,
        depositAmount: Float = 0.0,
        flutterPhase: Double = 0.0,
        flutterAmp: Double = 0.0,
        windSensitivity: Double = 0.0,
        spreadOnLand: Bool = false
    ) {
        self.x = x
        self.y = y
        self.vx = vx
        self.vy = vy
        self.radius = radius
        self.age = age
        self.maxAge = maxAge
        self.isSparkle = isSparkle
        self.gravityScale = gravityScale
        self.landsOnGround = landsOnGround
        self.depositAmount = depositAmount
        self.flutterPhase = flutterPhase
        self.flutterAmp = flutterAmp
        self.windSensitivity = windSensitivity
        self.spreadOnLand = spreadOnLand
    }
}

public struct TrackedWindow: Equatable {
    public let windowID: UInt32
    public let cocoaFrame: CGRect       // in screen-local Cocoa coordinates
    public let visibleTopSpans: [(minX: Double, maxX: Double)]

    public static func == (lhs: TrackedWindow, rhs: TrackedWindow) -> Bool {
        lhs.windowID == rhs.windowID &&
        lhs.cocoaFrame == rhs.cocoaFrame &&
        lhs.visibleTopSpans.count == rhs.visibleTopSpans.count &&
        zip(lhs.visibleTopSpans, rhs.visibleTopSpans).allSatisfy {
            abs($0.minX - $1.minX) < 0.5 && abs($0.maxX - $1.maxX) < 0.5
        }
    }
}

public struct WindowSnowLedge {
    public let windowID: UInt32
    public var frame: CGRect
    public var visibleSpans: [(minX: Double, maxX: Double)]
    public var heights: [Float]          // sampled every ledgeStep px across frame.width
    public var icicleLengths: [Float]    // hanging icicle depth along edge
    public var step: Double
    public var missingFrames: Int = 0
    public var prevVx: Double = 0.0
    public var prevVy: Double = 0.0
    public var shakeEnergy: Double = 0.0
    public var shedCarry: Double = 0.0
}

public struct SnowPersistencePayload: Codable {
    public var snowmenByDisplayKey: [String: [Snowman]]

    public init(snowmenByDisplayKey: [String: [Snowman]] = [:]) {
        self.snowmenByDisplayKey = snowmenByDisplayKey
    }
}

public enum PlowPhase: String, Equatable {
    case idleOffscreen
    case drivingAcross
}

public struct SnowBulldozer: Equatable {
    public var x: Double
    public var direction: Double        // +1.0 facing right
    public var phase: PlowPhase
    public var wheelRotation: Double
    public var scoopSnowAmount: Double  // 0.0 ... 1.0 visible snow pile in bucket
    public var beaconPhase: Double
    public var autoCooldown: Double
    public var bobOffset: Double
    public var pitchAngle: Double

    public let spriteWidth: Double = 122.0
    public let spriteHeight: Double = 122.0

    public init() {
        self.x = -80.0
        self.direction = 1.0
        self.phase = .idleOffscreen
        self.wheelRotation = 0.0
        self.scoopSnowAmount = 0.0
        self.beaconPhase = 0.0
        self.autoCooldown = 6.0
        self.bobOffset = 0.0
        self.pitchAngle = 0.0
    }

    public var isOnScreen: Bool {
        phase != .idleOffscreen
    }

    public var bladeWorldX: Double {
        x + direction * (spriteWidth * 0.36)
    }
}

public enum MiniTruckPhase: String, Equatable {
    case idle
    case lowering
    case clearingWindow
    case hoistingUp
}

public enum MiniTruckColor: Int, CaseIterable, Equatable {
    case crimsonRed = 0
    case sunnyYellow

    public var next: MiniTruckColor {
        let all = MiniTruckColor.allCases
        return all[(rawValue + 1) % all.count]
    }
}

public struct MiniRopeTruck: Equatable {
    public var x: Double
    public var y: Double               // bottom tire resting Y
    public var direction: Double       // +1.0 facing right, -1.0 facing left
    public var phase: MiniTruckPhase
    public var targetWindowID: UInt32?
    public var spanMinX: Double
    public var spanMaxX: Double
    public var wheelRotation: Double
    public var scoopSnowAmount: Double
    public var carriedSnowVolume: Double
    public var beaconPhase: Double
    public var ropeAnchorX: Double     // top-of-screen rope anchor X (lags slightly for realistic swing)
    public var color: MiniTruckColor
    public var autoCooldown: Double
    public var bobOffset: Double

    public let spriteWidth: Double = 68.0
    public let spriteHeight: Double = 68.0

    public init() {
        self.x = 200.0
        self.y = 950.0
        self.direction = 1.0
        self.phase = .idle
        self.targetWindowID = nil
        self.spanMinX = 0.0
        self.spanMaxX = 0.0
        self.wheelRotation = 0.0
        self.scoopSnowAmount = 0.0
        self.carriedSnowVolume = 0.0
        self.beaconPhase = 0.0
        self.ropeAnchorX = 200.0
        self.color = .crimsonRed
        self.autoCooldown = 8.0
        self.bobOffset = 0.0
    }

    public var isActive: Bool {
        phase != .idle
    }

    public var bladeWorldX: Double {
        x + direction * (spriteWidth * 0.36)
    }
}
