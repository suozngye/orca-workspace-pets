import CoreGraphics
import Foundation

struct PanelDragHitTester: Equatable {
    var pillFrame: CGRect = .zero
    var cornerRadius: CGFloat = 24
    var interactiveFrames: [CGRect] = []

    func shouldStartWindowDrag(at point: CGPoint) -> Bool {
        guard !pillFrame.isEmpty, Self.roundedRect(pillFrame, cornerRadius: cornerRadius, contains: point) else {
            return false
        }
        return !interactiveFrames.contains { $0.contains(point) }
    }

    static func viewPoint(fromLocalPoint point: CGPoint, bounds: CGRect, isFlipped: Bool) -> CGPoint {
        isFlipped ? point : CGPoint(x: point.x, y: bounds.height - point.y)
    }

    static func roundedRect(_ rect: CGRect, cornerRadius: CGFloat, contains point: CGPoint) -> Bool {
        guard rect.contains(point) else { return false }
        let radius = min(max(cornerRadius, 0), min(rect.width, rect.height) / 2)
        guard radius > 0 else { return true }
        let inner = rect.insetBy(dx: radius, dy: radius)
        if point.x >= inner.minX && point.x <= inner.maxX { return true }
        if point.y >= inner.minY && point.y <= inner.maxY { return true }
        let cornerX = point.x < inner.minX ? inner.minX : inner.maxX
        let cornerY = point.y < inner.minY ? inner.minY : inner.maxY
        let dx = point.x - cornerX
        let dy = point.y - cornerY
        return dx * dx + dy * dy <= radius * radius
    }
}

enum PanelPlacement {
    static let defaultInset: CGFloat = 8
    static let defaultSnapDistance: CGFloat = 28

    static func targetScreen(for frame: CGRect, in screens: [CGRect], fallback: CGRect?) -> CGRect? {
        let validScreens = screens.filter { !$0.isNull && !$0.isEmpty }
        guard !validScreens.isEmpty else {
            return fallback.flatMap { (!$0.isNull && !$0.isEmpty) ? $0 : nil }
        }
        guard frame.origin.x.isFinite && frame.origin.y.isFinite && frame.width.isFinite && frame.height.isFinite else {
            return fallback.flatMap { (!$0.isNull && !$0.isEmpty) ? $0 : nil } ?? validScreens.first
        }

        var bestIntersecting: (screen: CGRect, area: CGFloat)?
        for screen in validScreens {
            let overlap = screen.intersection(frame)
            guard !overlap.isNull && !overlap.isEmpty else { continue }
            let area = overlap.width * overlap.height
            if area > (bestIntersecting?.area ?? 0) {
                bestIntersecting = (screen, area)
            }
        }
        if let bestIntersecting {
            return bestIntersecting.screen
        }

        let center = CGPoint(x: frame.midX, y: frame.midY)
        return validScreens.min { left, right in
            distanceSquared(from: center, to: left) < distanceSquared(from: center, to: right)
        } ?? fallback
    }

    static func clampedOrigin(
        for frame: CGRect,
        in screens: [CGRect],
        fallback: CGRect?,
        inset: CGFloat = defaultInset,
        snapDistance: CGFloat = defaultSnapDistance,
        snapping: Bool = false
    ) -> CGPoint {
        guard let screen = targetScreen(for: frame, in: screens, fallback: fallback) else {
            return frame.origin
        }
        let bounds = insetBounds(for: screen, inset: inset)
        let maxX = max(bounds.minX, bounds.maxX - frame.width)
        let maxY = max(bounds.minY, bounds.maxY - frame.height)

        guard frame.origin.x.isFinite && frame.origin.y.isFinite else {
            return CGPoint(x: maxX, y: min(bounds.minY + 130, maxY))
        }

        var x = min(max(frame.minX, bounds.minX), maxX)
        var y = min(max(frame.minY, bounds.minY), maxY)

        if snapping {
            if frame.width <= bounds.width {
                if x - bounds.minX < snapDistance {
                    x = bounds.minX
                } else if maxX - x < snapDistance {
                    x = maxX
                }
            }
            if frame.height <= bounds.height {
                if y - bounds.minY < snapDistance {
                    y = bounds.minY
                } else if maxY - y < snapDistance {
                    y = maxY
                }
            }
        }

        return CGPoint(x: x, y: y)
    }

    static func previewFrame(
        panelFrame: CGRect,
        anchorOffsetX: CGFloat,
        previewSize: CGSize,
        in screens: [CGRect],
        fallback: CGRect?,
        inset: CGFloat = defaultInset
    ) -> CGRect? {
        guard let screen = targetScreen(for: panelFrame, in: screens, fallback: fallback) else {
            return nil
        }
        let bounds = insetBounds(for: screen, inset: inset)
        let anchorX = panelFrame.minX + anchorOffsetX
        let maxX = max(bounds.minX, bounds.maxX - previewSize.width)
        let x = min(max(anchorX - previewSize.width / 2, bounds.minX), maxX)
        let above = panelFrame.maxY + 6
        let maxY = max(bounds.minY, bounds.maxY - previewSize.height)
        let rawY = above + previewSize.height <= bounds.maxY ? above : panelFrame.minY - previewSize.height - 6
        let y = min(max(rawY, bounds.minY), maxY)
        return CGRect(x: x, y: y, width: previewSize.width, height: previewSize.height)
    }

    private static func insetBounds(for screen: CGRect, inset: CGFloat) -> CGRect {
        guard inset > 0, screen.width > inset * 2, screen.height > inset * 2 else {
            return screen
        }
        return screen.insetBy(dx: inset, dy: inset)
    }

    private static func distanceSquared(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let clampedX = min(max(point.x, rect.minX), rect.maxX)
        let clampedY = min(max(point.y, rect.minY), rect.maxY)
        let dx = point.x - clampedX
        let dy = point.y - clampedY
        return dx * dx + dy * dy
    }
}
