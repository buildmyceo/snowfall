import Foundation
import Combine

public enum LayerMode: String, Codable, CaseIterable, Identifiable {
    case overWindows = "over"
    case behindWindows = "behind"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .overWindows: return "Over Everything"
        case .behindWindows: return "Desktop (Behind Windows)"
        }
    }

    public var subtitle: String {
        switch self {
        case .overWindows: return "Snow & snowmen appear above all open apps"
        case .behindWindows: return "Snow falls on your wallpaper behind windows"
        }
    }
}

public enum FPSMode: String, Codable, CaseIterable, Identifiable {
    case eco30 = "eco30"
    case smooth60 = "smooth60"
    case proMotion120 = "proMotion120"

    public var id: String { rawValue }

    public var fps: Int {
        switch self {
        case .eco30: return 30
        case .smooth60: return 60
        case .proMotion120: return 120
        }
    }

    public var displayName: String {
        switch self {
        case .eco30: return "30 Hz (Eco)"
        case .smooth60: return "60 Hz"
        case .proMotion120: return "120 Hz"
        }
    }
}

public final class SnowSettings: ObservableObject {
    private enum Keys {
        static let isSnowing = "snowfall.isSnowing"
        static let layerMode = "snowfall.layerMode"
        static let intensity = "snowfall.intensity"
        static let windStrength = "snowfall.windStrength"
        static let autoGusts = "snowfall.autoGusts"
        static let accumulateOnGround = "snowfall.accumulateOnGround"
        static let accumulateOnWindows = "snowfall.accumulateOnWindows"
        static let showIcicles = "snowfall.showIcicles"
        static let cursorInteraction = "snowfall.cursorInteraction"
        static let respectDock = "snowfall.respectDock"
        static let bottomOnlyInFullScreen = "snowfall.bottomOnlyInFullScreen"
        static let enableBulldozer = "snowfall.enableBulldozer"
        static let autoPlowSnow = "snowfall.autoPlowSnow"
        static let plowHeightLimit = "snowfall.plowHeightLimit"
        static let fpsMode = "snowfall.fpsMode"
        static let activeHat = "snowfall.activeHat"
        static let activeScarf = "snowfall.activeScarf"
        static let activeAccessory = "snowfall.activeAccessory"
    }

    private let defaults: UserDefaults

    @Published public var isSnowing: Bool {
        didSet { defaults.set(isSnowing, forKey: Keys.isSnowing) }
    }
    @Published public var layerMode: LayerMode {
        didSet { defaults.set(layerMode.rawValue, forKey: Keys.layerMode) }
    }
    @Published public var intensity: Double {
        didSet { defaults.set(intensity, forKey: Keys.intensity) }
    }
    @Published public var windStrength: Double {
        didSet { defaults.set(windStrength, forKey: Keys.windStrength) }
    }
    @Published public var autoGusts: Bool {
        didSet { defaults.set(autoGusts, forKey: Keys.autoGusts) }
    }
    @Published public var accumulateOnGround: Bool {
        didSet { defaults.set(accumulateOnGround, forKey: Keys.accumulateOnGround) }
    }
    @Published public var accumulateOnWindows: Bool {
        didSet { defaults.set(accumulateOnWindows, forKey: Keys.accumulateOnWindows) }
    }
    @Published public var showIcicles: Bool {
        didSet { defaults.set(showIcicles, forKey: Keys.showIcicles) }
    }
    @Published public var cursorInteraction: Bool {
        didSet { defaults.set(cursorInteraction, forKey: Keys.cursorInteraction) }
    }
    @Published public var respectDock: Bool {
        didSet { defaults.set(respectDock, forKey: Keys.respectDock) }
    }
    @Published public var bottomOnlyInFullScreen: Bool {
        didSet { defaults.set(bottomOnlyInFullScreen, forKey: Keys.bottomOnlyInFullScreen) }
    }
    public var snowInFullScreen: Bool {
        get { !bottomOnlyInFullScreen }
        set { bottomOnlyInFullScreen = !newValue }
    }
    @Published public var enableBulldozer: Bool {
        didSet { defaults.set(enableBulldozer, forKey: Keys.enableBulldozer) }
    }
    @Published public var autoPlowSnow: Bool {
        didSet { defaults.set(autoPlowSnow, forKey: Keys.autoPlowSnow) }
    }
    @Published public var plowHeightLimit: Double {
        didSet { defaults.set(plowHeightLimit, forKey: Keys.plowHeightLimit) }
    }
    @Published public var fpsMode: FPSMode {
        didSet { defaults.set(fpsMode.rawValue, forKey: Keys.fpsMode) }
    }

    // Default style for newly created snowmen
    @Published public var defaultHat: HatStyle {
        didSet { defaults.set(defaultHat.rawValue, forKey: Keys.activeHat) }
    }
    @Published public var defaultScarf: ScarfStyle {
        didSet { defaults.set(defaultScarf.rawValue, forKey: Keys.activeScarf) }
    }
    @Published public var defaultAccessory: AccessoryStyle {
        didSet { defaults.set(defaultAccessory.rawValue, forKey: Keys.activeAccessory) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.isSnowing = defaults.object(forKey: Keys.isSnowing) as? Bool ?? true
        self.layerMode = LayerMode(rawValue: defaults.string(forKey: Keys.layerMode) ?? "") ?? .overWindows
        self.intensity = defaults.object(forKey: Keys.intensity) as? Double ?? 0.85
        self.windStrength = defaults.object(forKey: Keys.windStrength) as? Double ?? 0.18
        self.autoGusts = defaults.object(forKey: Keys.autoGusts) as? Bool ?? true
        self.accumulateOnGround = defaults.object(forKey: Keys.accumulateOnGround) as? Bool ?? true
        self.accumulateOnWindows = defaults.object(forKey: Keys.accumulateOnWindows) as? Bool ?? true
        self.showIcicles = defaults.object(forKey: Keys.showIcicles) as? Bool ?? true
        self.cursorInteraction = defaults.object(forKey: Keys.cursorInteraction) as? Bool ?? true
        self.respectDock = defaults.object(forKey: Keys.respectDock) as? Bool ?? false
        self.bottomOnlyInFullScreen = defaults.object(forKey: Keys.bottomOnlyInFullScreen) as? Bool ?? true
        self.enableBulldozer = defaults.object(forKey: Keys.enableBulldozer) as? Bool ?? true
        self.autoPlowSnow = defaults.object(forKey: Keys.autoPlowSnow) as? Bool ?? true
        self.plowHeightLimit = defaults.object(forKey: Keys.plowHeightLimit) as? Double ?? 34.0
        self.fpsMode = FPSMode(rawValue: defaults.string(forKey: Keys.fpsMode) ?? "") ?? .smooth60
        self.defaultHat = HatStyle(rawValue: defaults.string(forKey: Keys.activeHat) ?? "") ?? .topHat
        self.defaultScarf = ScarfStyle(rawValue: defaults.string(forKey: Keys.activeScarf) ?? "") ?? .crimson
        self.defaultAccessory = AccessoryStyle(rawValue: defaults.string(forKey: Keys.activeAccessory) ?? "") ?? .classic
    }
}
