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

    /// Detects whether a screen is currently occupied by a native Full-Screen Space or a maximized/filled window.
    public static func isFullScreenCovering(
        windowsFrontToBack: [RawWindow],
        screenSize: CGSize,
        visibleLocalFrame: CGRect
    ) -> Bool {
        // Native macOS Full-Screen Spaces hide the menu bar so visible height nearly matches full screen height
        if visibleLocalFrame.height >= screenSize.height - 2.0 {
            return true
        }

        let fullScreenWidthThreshold = screenSize.width * 0.94
        let fullScreenHeightThreshold = screenSize.height * 0.90
        let filledWidthThreshold = max(200.0, Double(visibleLocalFrame.width) - 16.0)
        let filledHeightThreshold = max(200.0, Double(visibleLocalFrame.height) - 16.0)

        for win in windowsFrontToBack {
            let f = win.cocoaFrame
            let clampedW = min(Double(screenSize.width), Double(f.maxX)) - max(0.0, Double(f.minX))
            let clampedH = min(Double(screenSize.height), Double(f.maxY)) - max(0.0, Double(f.minY))

            if clampedW >= fullScreenWidthThreshold && clampedH >= fullScreenHeightThreshold {
                return true
            }
            if clampedW >= filledWidthThreshold && clampedH >= filledHeightThreshold {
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
