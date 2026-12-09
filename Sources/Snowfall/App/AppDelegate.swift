import Foundation
import AppKit
import SwiftUI
import Combine
import SnowfallCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = SnowSettings()
    private let windowTracker = WindowTracker()
    private let persistence = SnowPersistence()
    private var persistencePayload = SnowPersistencePayload()

    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var popoverHosting: NSHostingController<MenuPopoverView>?
    private var overlayControllers: [String: OverlayWindowController] = [:]
    private var hotKeys: GlobalHotKeyManager?

    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        persistencePayload = persistence.load()

        setupStatusBar()
        rebuildOverlays()
        setupObservers()

        hotKeys = GlobalHotKeyManager { [weak self] action in
            guard let self else { return }
            switch action {
            case .toggleWorkshop:
                self.addQuickSnowmanAtCursor()
            case .toggleSnow:
                self.settings.isSnowing.toggle()
            case .triggerGust:
                self.triggerGustAll()
            case .triggerPlow:
                self.triggerBulldozerOnPrimary()
            }
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeSpaceChanged),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeSpaceChanged),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
    }

    func applicationWillTerminate(_ notification: Notification) {
        saveAllSnowmen()
        hotKeys = nil
    }

    // MARK: - Setup

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateStatusIcon()
        if let btn = statusItem.button {
            btn.action = #selector(statusItemClicked(_:))
            btn.target = self
            btn.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        let pop = NSPopover()
        pop.behavior = .transient
        pop.animates = true
        let hc = NSHostingController(rootView: makePopoverView())
        hc.sizingOptions = [.intrinsicContentSize]
        hc.view.layoutSubtreeIfNeeded()
        pop.contentViewController = hc
        pop.contentSize = hc.sizeThatFits(in: NSSize(width: 316, height: 640))
        self.popover = pop
        self.popoverHosting = hc
    }

    private func updateStatusIcon() {
        guard let btn = statusItem.button else { return }
        let symbol = settings.isSnowing ? "snowflake" : "snowflake.slash"
        let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "Snowfall")
            ?? NSImage(systemSymbolName: "snowflake", accessibilityDescription: "Snowfall")
        img?.isTemplate = true
        btn.image = img
        btn.toolTip = "Snowfall — Drag snow on screen to build snowmen"
    }

    private func makePopoverView() -> MenuPopoverView {
        MenuPopoverView(
            settings: settings,
            snowmanCount: totalSnowmanCount(),
            onAddSnowman: { [weak self] in
                self?.popover.performClose(nil)
                self?.addQuickSnowmanAtCursor()
            },
            onSendPlow: { [weak self] in
                self?.popover.performClose(nil)
                self?.triggerBulldozerOnPrimary()
            },
            onTriggerGust: { [weak self] in self?.triggerGustAll() },
            onMeltSnow: { [weak self] in self?.meltSnowAll() },
            onClearSnowmen: { [weak self] in self?.clearSnowmenAll() },
            onClose: { [weak self] in self?.popover.performClose(nil) },
            onQuit: { NSApp.terminate(nil) }
        )
    }

    private func refreshOverlaysAndUI() {
        for controller in overlayControllers.values {
            controller.applySettings()
        }
        updateStatusIcon()
        refreshPopoverIfOpen()
    }

    private func setupObservers() {
        let scheduleRefresh: () -> Void = { [weak self] in
            Task { @MainActor [weak self] in
                self?.refreshOverlaysAndUI()
            }
        }

        settings.$isSnowing.dropFirst().sink { _ in scheduleRefresh() }.store(in: &cancellables)
        settings.$layerMode.dropFirst().sink { _ in scheduleRefresh() }.store(in: &cancellables)
        settings.$respectDock.dropFirst().sink { _ in scheduleRefresh() }.store(in: &cancellables)
        settings.$bottomOnlyInFullScreen.dropFirst().sink { _ in scheduleRefresh() }.store(in: &cancellables)
        settings.$fpsMode.dropFirst().sink { _ in scheduleRefresh() }.store(in: &cancellables)
        settings.$accumulateOnGround.dropFirst().sink { _ in scheduleRefresh() }.store(in: &cancellables)
        settings.$accumulateOnWindows.dropFirst().sink { _ in scheduleRefresh() }.store(in: &cancellables)
        settings.$enableBulldozer.dropFirst().sink { _ in scheduleRefresh() }.store(in: &cancellables)
    }

    // MARK: - Overlay Lifecycle

    @objc private func screensChanged() {
        rebuildOverlays()
    }

    @objc private func activeSpaceChanged() {
        for controller in overlayControllers.values {
            controller.ensureOrderedOnActiveSpace()
        }
    }

    private func displayKey(for screen: NSScreen) -> String {
        let id = windowTracker.screenDisplayID(screen)
        return "display-\(id)"
    }

    private func rebuildOverlays() {
        let currentScreens = NSScreen.screens
        var validKeys = Set<String>()

        let primaryDisplayID = (NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.screens.first)
            .map { windowTracker.screenDisplayID($0) }

        for screen in currentScreens {
            let key = displayKey(for: screen)
            let isPrimaryScreen = windowTracker.screenDisplayID(screen) == primaryDisplayID
            validKeys.insert(key)

            if let existing = overlayControllers[key] {
                existing.updateScreen(screen)
                existing.applySettings()
            } else {
                let savedSnowmen = persistencePayload.snowmenByDisplayKey[key] ?? []
                do {
                    let ctrl = try OverlayWindowController(
                        screen: screen,
                        displayKey: key,
                        hasSnowPlow: isPrimaryScreen,
                        settings: settings,
                        windowTracker: windowTracker,
                        initialSnowmen: savedSnowmen,
                        onSnowmenChanged: { [weak self] updated in
                            guard let self else { return }
                            self.persistencePayload.snowmenByDisplayKey[key] = updated
                            self.persistence.save(self.persistencePayload)
                            self.refreshPopoverIfOpen()
                        }
                    )
                    overlayControllers[key] = ctrl
                } catch {
                    NSLog("Snowfall: failed to create overlay for %@: %@", key, error.localizedDescription)
                }
            }
        }

        let staleKeys = overlayControllers.keys.filter { !validKeys.contains($0) }
        for key in staleKeys {
            overlayControllers[key]?.close()
            overlayControllers.removeValue(forKey: key)
        }
    }

    // MARK: - Actions

    @objc private func statusItemClicked(_ sender: Any?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popoverHosting?.rootView = makePopoverView()
            if let hc = popoverHosting {
                hc.view.layoutSubtreeIfNeeded()
                popover.contentSize = hc.sizeThatFits(in: NSSize(width: 316, height: 640))
            }
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .maxY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func addQuickSnowmanAtCursor() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen, let ctrl = overlayControllers[displayKey(for: screen)] else { return }
        let pt: CGPoint
        if screen.frame.contains(mouse) {
            pt = CGPoint(x: mouse.x - screen.frame.minX, y: mouse.y - screen.frame.minY)
        } else {
            pt = CGPoint(x: screen.frame.width * 0.5, y: 24)
        }
        ctrl.simulation.spawnQuickSnowman(at: pt, settings: settings)
    }

    private func triggerBulldozerOnPrimary() {
        settings.enableBulldozer = true
        for ctrl in overlayControllers.values {
            if ctrl.simulation.hasSnowPlow {
                ctrl.simulation.triggerBulldozerPlow()
            }
            _ = ctrl.simulation.triggerMiniTruckPlow(minPeakSnow: 0.5, minAvgSnow: 0.2)
        }
    }

    private func triggerGustAll() {
        let dir = Bool.random() ? 1.0 : -1.0
        for ctrl in overlayControllers.values {
            ctrl.simulation.triggerWindGust(direction: dir)
        }
    }

    private func meltSnowAll() {
        for ctrl in overlayControllers.values {
            ctrl.simulation.meltAllSnow()
        }
    }

    private func clearSnowmenAll() {
        for ctrl in overlayControllers.values {
            ctrl.simulation.clearSnowmen()
        }
        saveAllSnowmen()
        refreshPopoverIfOpen()
    }

    private func totalSnowmanCount() -> Int {
        overlayControllers.values.reduce(0) { $0 + $1.simulation.snowmen.count }
    }

    private func saveAllSnowmen() {
        for (key, ctrl) in overlayControllers {
            persistencePayload.snowmenByDisplayKey[key] = ctrl.simulation.snowmen
        }
        persistence.save(persistencePayload)
    }

    private func refreshPopoverIfOpen() {
        if popover.isShown {
            popoverHosting?.rootView = makePopoverView()
            if let hc = popoverHosting {
                hc.view.layoutSubtreeIfNeeded()
                popover.contentSize = hc.sizeThatFits(in: NSSize(width: 316, height: 640))
            }
        }
    }
}
