import Foundation
import AppKit
import MetalKit
import SnowfallCore

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class MenuClosureTarget: NSObject {
    let block: () -> Void
    init(_ block: @escaping () -> Void) {
        self.block = block
    }
    @objc func invoke() {
        block()
    }
}

@MainActor
final class SnowMetalView: MTKView {
    let simulation: SnowSimulation
    let settings: SnowSettings
    var isContextMenuOpen: Bool = false

    init(frame: NSRect, device: MTLDevice?, simulation: SnowSimulation, settings: SnowSettings) {
        self.simulation = simulation
        self.settings = settings
        super.init(frame: frame, device: device)
        wantsLayer = true
        layer?.isOpaque = false
        (layer as? CAMetalLayer)?.isOpaque = false
        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        framebufferOnly = true
        enableSetNeedsDisplay = false
        isPaused = false
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        layer?.isOpaque = false
        (layer as? CAMetalLayer)?.isOpaque = false
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let option = event.modifierFlags.contains(.option)
        simulation.pointerDown(at: pt, settings: settings, optionHeld: option)
        if simulation.isDragging {
            NSCursor.closedHand.set()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let option = event.modifierFlags.contains(.option)
        simulation.pointerDragged(to: pt, settings: settings, optionHeld: option)
        if simulation.isDragging {
            NSCursor.closedHand.set()
        }
    }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        simulation.pointerUp(at: pt, settings: settings)
        updateHoverCursor(at: pt)
    }

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        simulation.currentCursorPoint = pt
        updateHoverCursor(at: pt)
    }

    override func rightMouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if let sm = simulation.hitTestSnowman(at: pt, settings: settings) {
            let menu = buildSnowmanMenu(for: sm)
            isContextMenuOpen = true
            NSMenu.popUpContextMenu(menu, with: event, for: self)
            isContextMenuOpen = false
        } else if let sb = simulation.hitTestSnowball(at: pt, settings: settings) {
            let menu = buildSnowballMenu(for: sb)
            isContextMenuOpen = true
            NSMenu.popUpContextMenu(menu, with: event, for: self)
            isContextMenuOpen = false
        }
    }

    func updateHoverCursor(at point: CGPoint) {
        if simulation.isDragging {
            NSCursor.closedHand.set()
        } else if simulation.canInteract(at: point, settings: settings) {
            NSCursor.openHand.set()
        }
    }

    private func makeItem(title: String, checked: Bool = false, action: @escaping () -> Void) -> NSMenuItem {
        let target = MenuClosureTarget(action)
        let item = NSMenuItem(title: title, action: #selector(MenuClosureTarget.invoke), keyEquivalent: "")
        item.target = target
        item.representedObject = target
        item.state = checked ? .on : .off
        return item
    }

    private func buildSnowmanMenu(for sm: Snowman) -> NSMenu {
        let menu = NSMenu(title: "Snowman")

        let hatMenu = NSMenu(title: "Hat")
        for hat in HatStyle.allCases {
            hatMenu.addItem(makeItem(title: "\(hat.emoji) \(hat.displayName)", checked: sm.style.hat == hat) { [weak self] in
                self?.settings.defaultHat = hat
                self?.simulation.updateSnowmanStyle(id: sm.id) { $0.hat = hat }
            })
        }
        let hatRoot = NSMenuItem(title: "Hat", action: nil, keyEquivalent: "")
        hatRoot.submenu = hatMenu
        menu.addItem(hatRoot)

        let scarfMenu = NSMenu(title: "Scarf")
        for scarf in ScarfStyle.allCases {
            scarfMenu.addItem(makeItem(title: scarf.displayName, checked: sm.style.scarf == scarf) { [weak self] in
                self?.settings.defaultScarf = scarf
                self?.simulation.updateSnowmanStyle(id: sm.id) { $0.scarf = scarf }
            })
        }
        let scarfRoot = NSMenuItem(title: "Scarf", action: nil, keyEquivalent: "")
        scarfRoot.submenu = scarfMenu
        menu.addItem(scarfRoot)

        let lookMenu = NSMenu(title: "Look")
        for acc in AccessoryStyle.allCases {
            lookMenu.addItem(makeItem(title: acc.displayName, checked: sm.style.accessory == acc) { [weak self] in
                self?.settings.defaultAccessory = acc
                self?.simulation.updateSnowmanStyle(id: sm.id) { $0.accessory = acc }
            })
        }
        let lookRoot = NSMenuItem(title: "Look", action: nil, keyEquivalent: "")
        lookRoot.submenu = lookMenu
        menu.addItem(lookRoot)

        menu.addItem(.separator())
        menu.addItem(makeItem(title: "Remove Snowman") { [weak self] in
            self?.simulation.deleteSnowman(id: sm.id)
        })
        return menu
    }

    private func buildSnowballMenu(for sb: Snowball) -> NSMenu {
        let menu = NSMenu(title: "Snowball")
        menu.addItem(makeItem(title: "Throw Snowball") { [weak self] in
            let dir: Double = Bool.random() ? 1.0 : -1.0
            self?.simulation.throwSnowball(id: sb.id, velocity: CGVector(dx: dir * 420.0, dy: 340.0))
        })
        menu.addItem(makeItem(title: "Melt Snowball") { [weak self] in
            self?.simulation.deleteSnowball(id: sb.id)
        })
        return menu
    }
}

@MainActor
final class OverlayWindowController {
    let displayKey: String
    private(set) var screen: NSScreen
    let window: OverlayWindow
    let metalView: SnowMetalView
    let simulation: SnowSimulation
    private let renderer: SnowRenderer
    private let settings: SnowSettings
    private let windowTracker: WindowTracker
    private var globalMouseMonitor: Any?
    private var wasHoveringInteractive = false
    private var lastSyncedPollGeneration: UInt64 = 0

    init(
        screen: NSScreen,
        displayKey: String,
        hasSnowPlow: Bool,
        settings: SnowSettings,
        windowTracker: WindowTracker,
        initialSnowmen: [Snowman],
        onSnowmenChanged: @escaping ([Snowman]) -> Void
    ) throws {
        self.screen = screen
        self.displayKey = displayKey
        self.settings = settings
        self.windowTracker = windowTracker

        let baseY = Self.groundBaseY(for: screen, respectDock: settings.respectDock)
        self.simulation = SnowSimulation(screenSize: screen.frame.size, groundBaseY: baseY, initialSnowmen: initialSnowmen, hasSnowPlow: hasSnowPlow)
        self.simulation.onSnowmenChanged = onSnowmenChanged

        let win = OverlayWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = false
        win.ignoresMouseEvents = true
        win.acceptsMouseMovedEvents = true
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        win.isReleasedWhenClosed = false

        let device = MTLCreateSystemDefaultDevice()
        let view = SnowMetalView(
            frame: NSRect(origin: .zero, size: screen.frame.size),
            device: device,
            simulation: simulation,
            settings: settings
        )
        view.autoresizingMask = [.width, .height]

        let renderer = try SnowRenderer(mtkView: view, simulation: simulation, settings: settings)
        view.delegate = renderer

        win.contentView = view

        self.window = win
        self.metalView = view
        self.renderer = renderer

        renderer.onFrameTick = { [weak self] sim in
            guard let self else { return }
            self.tickScreenInputs(sim)
        }

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshHitTesting()
            }
        }

        applySettings()
        win.orderFrontRegardless()
    }

    func updateScreen(_ screen: NSScreen) {
        self.screen = screen
        window.setFrame(screen.frame, display: true)
        let baseY = Self.groundBaseY(for: screen, respectDock: settings.respectDock)
        simulation.updateScreenGeometry(size: screen.frame.size, groundBaseY: baseY)
    }

    func applySettings() {
        let baseY = Self.groundBaseY(for: screen, respectDock: settings.respectDock)
        simulation.updateScreenGeometry(size: screen.frame.size, groundBaseY: baseY)

        metalView.preferredFramesPerSecond = settings.fpsMode.fps

        switch settings.layerMode {
        case .overWindows:
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        case .behindWindows:
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        }
        refreshHitTesting()
    }

    func ensureOrderedOnActiveSpace() {
        switch settings.layerMode {
        case .overWindows:
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
            window.orderFrontRegardless()
        case .behindWindows:
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            window.orderBack(nil)
        }
    }

    func close() {
        if let monitor = globalMouseMonitor {
            NSEvent.removeMonitor(monitor)
            globalMouseMonitor = nil
        }
        metalView.isPaused = true
        window.orderOut(nil)
        window.close()
    }

    private func refreshHitTesting() {
        if metalView.isContextMenuOpen || simulation.isDragging {
            window.ignoresMouseEvents = false
            return
        }

        let globalMouse = NSEvent.mouseLocation
        guard screen.frame.contains(globalMouse) else {
            window.ignoresMouseEvents = true
            return
        }

        let localPt = CGPoint(
            x: globalMouse.x - screen.frame.minX,
            y: globalMouse.y - screen.frame.minY
        )
        let interactive = simulation.canInteract(at: localPt, settings: settings)
        window.ignoresMouseEvents = !interactive

        if interactive {
            metalView.updateHoverCursor(at: localPt)
            wasHoveringInteractive = true
        } else if wasHoveringInteractive {
            NSCursor.arrow.set()
            wasHoveringInteractive = false
        }
    }

    private func tickScreenInputs(_ sim: SnowSimulation) {
        let baseY = Self.groundBaseY(for: screen, respectDock: settings.respectDock)
        if abs(sim.groundBaseY - baseY) > 0.5 {
            sim.updateScreenGeometry(size: screen.frame.size, groundBaseY: baseY)
        }

        let globalMouse = NSEvent.mouseLocation
        if screen.frame.contains(globalMouse) {
            sim.currentCursorPoint = CGPoint(
                x: globalMouse.x - screen.frame.minX,
                y: globalMouse.y - screen.frame.minY
            )
        } else {
            sim.currentCursorPoint = nil
        }

        let state = windowTracker.windowState(for: screen)
        let isFreshPoll = state.pollGeneration != lastSyncedPollGeneration
        lastSyncedPollGeneration = state.pollGeneration
        sim.isScreenFullScreen = state.isFullScreen

        let allowLedges = settings.layerMode == .overWindows && settings.accumulateOnWindows && !sim.isQuietFullScreen(settings: settings)
        let tracked = allowLedges ? state.ledges : []
        sim.syncTrackedWindows(tracked, allowAccumulation: allowLedges, pollDt: state.pollDt, isFreshPoll: isFreshPoll)

        refreshHitTesting()
    }

    private static func groundBaseY(for screen: NSScreen, respectDock: Bool) -> Double {
        guard respectDock else { return 0 }
        return max(0, Double(screen.visibleFrame.minY - screen.frame.minY))
    }
}
