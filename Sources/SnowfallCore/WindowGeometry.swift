import Foundation
import CoreGraphics

public enum WindowGeometry {
    public struct RawWindow {
        public let windowID: UInt32
        public let cocoaFrame: CGRect

        public init(windowID: UInt32, cocoaFrame: CGRect) {
            self.windowID = windowID
            self.cocoaFrame = cocoaFrame
        }
    }

    /// Detects whether a screen is currently occupied by a true native Full-Screen Space or full-display app window.
    /// Regular maximized/zoomed windows below the menu bar or auto-hide menu bars on an empty desktop return false.
    public static func isFullScreenCovering(
        windowsFrontToBack: [RawWindow],
        screenSize: CGSize,
        visibleLocalFrame: CGRect
    ) -> Bool {
        let menuBarHidden = visibleLocalFrame.height >= screenSize.height - 2.0
        let fullW = screenSize.width - 8.0
        let fullH = menuBarHidden ? (screenSize.height - 42.0) : (screenSize.height - 8.0)

        for win in windowsFrontToBack {
            let f = win.cocoaFrame
            let clampedW = min(Double(screenSize.width), Double(f.maxX)) - max(0.0, Double(f.minX))
            let clampedH = min(Double(screenSize.height), Double(f.maxY)) - max(0.0, Double(f.minY))

            if clampedW >= fullW && clampedH >= fullH && f.minX <= 6.0 && f.minY <= 6.0 {
                return true
            }
        }
        return false
    }

    /// Computes unoccluded horizontal top-edge spans for windows ordered front-to-back.
    public static func computeVisibleLedges(
        windowsFrontToBack: [RawWindow],
        screenSize: CGSize,
        maxAllowedTopY: Double
    ) -> [TrackedWindow] {
        var result: [TrackedWindow] = []
        var occluders: [CGRect] = []
        occluders.reserveCapacity(windowsFrontToBack.count)

        for win in windowsFrontToBack {
            let f = win.cocoaFrame
            guard f.width >= 120, f.height >= 80 else {
                occluders.append(f)
                continue
            }

            let topY = f.maxY
            // Skip windows touching the menu bar, full-width top-of-screen windows, or offscreen vertically
            let isNearTopFullWidth = Double(f.width) >= Double(screenSize.width) * 0.92 && topY >= Double(screenSize.height) - 70.0
            guard topY <= maxAllowedTopY, topY >= 46, !isNearTopFullWidth else {
                occluders.append(f)
                continue
            }

            let clampedMinX = max(0.0, Double(f.minX))
            let clampedMaxX = min(Double(screenSize.width), Double(f.maxX))
            guard clampedMaxX - clampedMinX >= 24 else {
                occluders.append(f)
                continue
            }

            var spans: [(minX: Double, maxX: Double)] = [(clampedMinX, clampedMaxX)]
            for occ in occluders {
                // Does occluder cover this top edge vertically?
                if occ.minY <= topY + 2.0 && occ.maxY >= topY - 3.0 {
                    spans = subtractSpan(spans, cutMin: Double(occ.minX), cutMax: Double(occ.maxX))
                    if spans.isEmpty { break }
                }
            }

            spans = spans.filter { $0.maxX - $0.minX >= 24.0 }
            if !spans.isEmpty {
                result.append(TrackedWindow(windowID: win.windowID, cocoaFrame: f, visibleTopSpans: spans))
            }

            occluders.append(f)
        }

        return result
    }

    public static func subtractSpan(
        _ spans: [(minX: Double, maxX: Double)],
        cutMin: Double,
        cutMax: Double
    ) -> [(minX: Double, maxX: Double)] {
        guard cutMax > cutMin else { return spans }
        var next: [(minX: Double, maxX: Double)] = []
        next.reserveCapacity(spans.count + 1)

        for s in spans {
            if cutMax <= s.minX || cutMin >= s.maxX {
                next.append(s)
            } else {
                if cutMin > s.minX {
                    next.append((s.minX, cutMin))
                }
                if cutMax < s.maxX {
                    next.append((cutMax, s.maxX))
                }
            }
        }
        return next
    }
}
