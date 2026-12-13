import AppKit
import CoreGraphics

enum SnapZone: Equatable, Hashable {
    case maximize
    case leftHalf
    case rightHalf
    case topLeftQuarter
    case bottomLeftQuarter
    case topRightQuarter
    case bottomRightQuarter

    var displayName: String {
        switch self {
        case .maximize: return "Maximize"
        case .leftHalf: return "Left Half"
        case .rightHalf: return "Right Half"
        case .topLeftQuarter: return "Top-Left Quarter"
        case .bottomLeftQuarter: return "Bottom-Left Quarter"
        case .topRightQuarter: return "Top-Right Quarter"
        case .bottomRightQuarter: return "Bottom-Right Quarter"
        }
    }

    /// Computes the target window frame in Quartz/AX coordinates for a given screen and optional gap.
    func targetQuartzFrame(on screen: NSScreen, gap: CGFloat) -> CGRect {
        let visible = ScreenGeometry.quartzVisibleFrame(of: screen)
        let g = max(0, gap)
        let halfW = (visible.width - g * 3) / 2.0
        let halfH = (visible.height - g * 3) / 2.0

        switch self {
        case .maximize:
            return CGRect(
                x: visible.minX + g,
                y: visible.minY + g,
                width: visible.width - g * 2,
                height: visible.height - g * 2
            )
        case .leftHalf:
            return CGRect(
                x: visible.minX + g,
                y: visible.minY + g,
                width: halfW,
                height: visible.height - g * 2
            )
        case .rightHalf:
            return CGRect(
                x: visible.minX + g * 2 + halfW,
                y: visible.minY + g,
                width: halfW,
                height: visible.height - g * 2
            )
        case .topLeftQuarter:
            return CGRect(
                x: visible.minX + g,
                y: visible.minY + g,
                width: halfW,
                height: halfH
            )
        case .bottomLeftQuarter:
            return CGRect(
                x: visible.minX + g,
                y: visible.minY + g * 2 + halfH,
                width: halfW,
                height: halfH
            )
        case .topRightQuarter:
            return CGRect(
                x: visible.minX + g * 2 + halfW,
                y: visible.minY + g,
                width: halfW,
                height: halfH
            )
        case .bottomRightQuarter:
            return CGRect(
                x: visible.minX + g * 2 + halfW,
                y: visible.minY + g * 2 + halfH,
                width: halfW,
                height: halfH
            )
        }
    }

    /// Detects which SnapZone (if any) a cursor point in Quartz coordinates triggers on its screen.
    static func detect(
        at quartzPoint: CGPoint,
        on screen: NSScreen,
        edgeMargin: CGFloat,
        enableTopMaximize: Bool,
        enableHalves: Bool,
        enableCorners: Bool
    ) -> SnapZone? {
        let full = ScreenGeometry.quartzFrame(of: screen)
        let visible = ScreenGeometry.quartzVisibleFrame(of: screen)

        let margin = max(4, edgeMargin)
        let cornerSize: CGFloat = max(64, margin * 4.5)

        let nearLeft = quartzPoint.x <= full.minX + margin
        let nearRight = quartzPoint.x >= full.maxX - margin
        // Trigger top maximize when hitting the top edge of the screen or menu bar edge
        let nearTop = quartzPoint.y <= max(full.minY + margin, visible.minY + min(margin, 6))
        let nearBottom = quartzPoint.y >= full.maxY - margin || quartzPoint.y >= visible.maxY - margin

        let inTopCornerBand = quartzPoint.y <= visible.minY + cornerSize
        let inBottomCornerBand = quartzPoint.y >= visible.maxY - cornerSize
        let inLeftCornerBand = quartzPoint.x <= full.minX + cornerSize
        let inRightCornerBand = quartzPoint.x >= full.maxX - cornerSize

        // Check corners first (Windows 10/11 Aero Snap corner precedence)
        if enableCorners {
            if (nearLeft && inTopCornerBand) || (nearTop && inLeftCornerBand) {
                return .topLeftQuarter
            }
            if (nearLeft && inBottomCornerBand) || (nearBottom && inLeftCornerBand) {
                return .bottomLeftQuarter
            }
            if (nearRight && inTopCornerBand) || (nearTop && inRightCornerBand) {
                return .topRightQuarter
            }
            if (nearRight && inBottomCornerBand) || (nearBottom && inRightCornerBand) {
                return .bottomRightQuarter
            }
        }

        // Check left/right halves
        if enableHalves {
            if nearLeft {
                return .leftHalf
            }
            if nearRight {
                return .rightHalf
            }
        }

        // Check top maximize
        if enableTopMaximize && nearTop {
            return .maximize
        }

        return nil
    }
}
