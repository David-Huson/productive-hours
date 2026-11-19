import AppKit

/// Template images keep text legible across light/dark menu bars and wallpapers.
@MainActor enum MenuBarReadoutRenderer {
    static func paceSymbol(_ status: String) -> String {
        switch status {
        case "On track": return "checkmark.circle"
        case "Minimum met", "Target met": return "checkmark.circle.fill"
        case "Behind pace", "Below target": return "arrow.down.right.circle"
        case "Above pace", "Above target": return "arrow.up.right.circle"
        case "Schedule not started", "Loading": return "clock"
        default: return "exclamationmark.circle"
        }
    }

    static func activitySymbol(_ status: String) -> String {
        switch status {
        case "Active": return "bolt.fill"
        case "Passive": return "eye"
        case "Inactive": return "zzz"
        case "Work call": return "phone.fill"
        case "Paused": return "pause.fill"
        case "Data gap": return "exclamationmark.triangle"
        default: return "questionmark.circle"
        }
    }

    static func make(_ columns: [(String, String)], weeklyProgress: Double = 0) -> NSImage {
        let heading: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 8, weight: .medium), .foregroundColor: NSColor.black]
        let value: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.black]
        let widths: [CGFloat] = columns.map { ["Pace", "Remaining", "Activity", "Tracking"].contains($0.0) ? 16 : max(($0.0.uppercased() as NSString).size(withAttributes: heading).width, ($0.1 as NSString).size(withAttributes: value).width).rounded(.up) }
        let image = NSImage(size: NSSize(width: widths.reduce(0, +) + CGFloat(max(0, columns.count - 1)) * 6 + 4, height: 22))
        image.lockFocusFlipped(true)
        var x: CGFloat = 2
        for (index, column) in columns.enumerated() {
            if column.0 == "Remaining" {
                let outline = NSRect(x: x + 2, y: 1.5, width: 12, height: 19)
                let path = NSBezierPath(roundedRect: outline, xRadius: 3, yRadius: 3)
                NSColor.black.setStroke(); path.lineWidth = 1; path.stroke()
                let interior = outline.insetBy(dx: 2, dy: 2)
                let progress = weeklyProgress.isFinite ? min(1, max(0, weeklyProgress)) : 0
                let height = interior.height * progress
                NSColor.black.setFill()
                NSBezierPath(roundedRect: NSRect(x: interior.minX, y: interior.maxY - height,
                                               width: interior.width, height: height), xRadius: 1, yRadius: 1).fill()
            } else if ["Pace", "Activity", "Tracking"].contains(column.0) {
                let symbol = column.0 == "Pace" ? paceSymbol(column.1) : activitySymbol(column.1)
                let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: column.1)
                icon?.draw(in: NSRect(x: x, y: 3, width: 16, height: 16), from: .zero,
                           operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            } else {
                (column.0.uppercased() as NSString).draw(at: NSPoint(x: x, y: 0), withAttributes: heading)
                (column.1 as NSString).draw(at: NSPoint(x: x, y: 9), withAttributes: value)
            }
            x += widths[index] + 6
        }
        image.unlockFocus()
        image.isTemplate = true
        return image
    }
}
