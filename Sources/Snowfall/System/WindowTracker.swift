import Foundation
import AppKit
import CoreGraphics
import SnowfallCore

@MainActor
final class WindowTracker {
    struct ScreenWindowState {
        let ledges: [TrackedWindow]
        let isFullScreen: Bool
        let pollGeneration: UInt64
        let pollDt: Double
    }

    private var lastPollTime: CFAbsoluteTime = 0
    private var lastPollDt: Double = 0.016
    private var pollGeneration: UInt64 = 0
    private var activeMotionUntil: CFAbsoluteTime = 0
    private var previousFrames: [UInt32: CGRect] = [:]
    private var cachedByScreen: [CGDirectDisplayID: ScreenWindowState] = [:]
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    func windowState(for screen: NSScreen) -> ScreenWindowState {
        let now = CFAbsoluteTimeGetCurrent()
        let isDraggingMouse = NSEvent.pressedMouseButtons != 0
        let pollInterval: CFTimeInterval = (isDraggingMouse || now < activeMotionUntil) ? 0.008 : 0.055
        if now - lastPollTime >= pollInterval {
            lastPollDt = lastPollTime > 0 ? min(0.12, max(0.006, now - lastPollTime)) : 0.016
            lastPollTime = now
            pollGeneration &+= 1
            refreshAllScreens(now: now)
        }
        let displayID = screenDisplayID(screen)
        return cachedByScreen[displayID] ?? ScreenWindowState(
            ledges: [],
            isFullScreen: false,
            pollGeneration: pollGeneration,
            pollDt: lastPollDt
        )
    }

    private func refreshAllScreens(now: CFAbsoluteTime) {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let rawList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return
        }

        // Quartz coordinate origin is top-left of the primary display (screen at origin 0,0)
        let primaryScreen = NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.main
        let primaryHeight = Double(primaryScreen?.frame.height ?? 900)

        var cocoaGlobalWindows: [(id: UInt32, rect: CGRect)] = []
        cocoaGlobalWindows.reserveCapacity(rawList.count)

        for entry in rawList {
            if let pid = entry[kCGWindowOwnerPID as String] as? pid_t, pid == ownPID {
                continue
            }
            let owner = entry[kCGWindowOwnerName as String] as? String ?? ""
            if owner == "Dock"
                || owner == "Window Server"
                || owner == "Wallpaper"
                || owner == "Control Center"
                || owner == "Control Centre"
                || owner == "Notification Center"
                || owner == "Notification Centre"
                || owner == "Spotlight" {
                continue
            }
            let title = entry[kCGWindowName as String] as? String ?? ""
            if owner == "Finder" && title.isEmpty {
                continue
            }
            let layer = entry[kCGWindowLayer as String] as? Int ?? 0
            guard layer == 0 else { continue }

            let alpha = entry[kCGWindowAlpha as String] as? Double ?? 1.0
            guard alpha >= 0.45 else { continue }

            guard let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let qRect = CGRect(dictionaryRepresentation: boundsDict),
                  let wid = entry[kCGWindowNumber as String] as? UInt32 else {
                continue
            }

            // Convert Quartz global (top-left origin) -> Cocoa global (bottom-left origin)
            let cocoaY = primaryHeight - Double(qRect.origin.y) - Double(qRect.height)
            let globalCocoa = CGRect(
                x: Double(qRect.origin.x),
                y: cocoaY,
                width: Double(qRect.width),
                height: Double(qRect.height)
            )
            cocoaGlobalWindows.append((wid, globalCocoa))
        }

        // Keep high-refresh polling active whenever any window moves or resizes
        var nextFrames: [UInt32: CGRect] = [:]
        nextFrames.reserveCapacity(cocoaGlobalWindows.count)
        var anyChanged = false
        for w in cocoaGlobalWindows {
            nextFrames[w.id] = w.rect
            if let prev = previousFrames[w.id] {
                if abs(prev.minX - w.rect.minX) > 0.35 ||
                   abs(prev.maxY - w.rect.maxY) > 0.35 ||
                   abs(prev.width - w.rect.width) > 0.35 ||
                   abs(prev.height - w.rect.height) > 0.35 {
                    anyChanged = true
                }
            } else {
                anyChanged = true
            }
        }
        if anyChanged {
            activeMotionUntil = now + 0.55
        }
        previousFrames = nextFrames

        var updated: [CGDirectDisplayID: ScreenWindowState] = [:]
        for screen in NSScreen.screens {
            let sFrame = screen.frame
            let localVisible = CGRect(
                x: screen.visibleFrame.minX - sFrame.minX,
                y: screen.visibleFrame.minY - sFrame.minY,
                width: screen.visibleFrame.width,
                height: screen.visibleFrame.height
            )
            var localRaws: [WindowGeometry.RawWindow] = []

            for w in cocoaGlobalWindows where w.rect.intersects(sFrame) {
                let localRect = CGRect(
                    x: w.rect.minX - sFrame.minX,
                    y: w.rect.minY - sFrame.minY,
                    width: w.rect.width,
                    height: w.rect.height
                )
                localRaws.append(WindowGeometry.RawWindow(windowID: w.id, cocoaFrame: localRect))
            }

            let isFullScreen = WindowGeometry.isFullScreenCovering(
                windowsFrontToBack: localRaws,
                screenSize: sFrame.size,
                visibleLocalFrame: localVisible
            )
            let maxAllowedTopY = Double(localVisible.maxY) - 10.0
            let ledges = WindowGeometry.computeVisibleLedges(
                windowsFrontToBack: localRaws,
                screenSize: sFrame.size,
                maxAllowedTopY: maxAllowedTopY
            )
            updated[screenDisplayID(screen)] = ScreenWindowState(
                ledges: ledges,
                isFullScreen: isFullScreen,
                pollGeneration: pollGeneration,
                pollDt: lastPollDt
            )
        }

        cachedByScreen = updated
    }

    func screenDisplayID(_ screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
