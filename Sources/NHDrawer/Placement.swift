import CoreGraphics

public enum NHPanelEdge {
    case left, right, top, bottom

    public var isSide: Bool { self == .left || self == .right }

    public func paneFrame(in area: CGRect, preferredWidth: CGFloat? = nil, drawerHeight: CGFloat? = nil) -> CGRect {
        let sideWidth = min(area.width, max(350, preferredWidth ?? min(470, area.width * 0.29)))
        let depth = isSide ? sideWidth : min(area.height, (drawerHeight ?? area.height * 0.34).rounded())
        let edge: CGRectEdge
        switch self {
        case .left: edge = .minXEdge
        case .right: edge = .maxXEdge
        case .top: edge = .maxYEdge
        case .bottom: edge = .minYEdge
        }
        let split = area.divided(atDistance: depth.rounded(), from: edge)
        return isSide ? split.slice : split.slice.insetBy(dx: min(24, (area.width * 0.02).rounded()), dy: 0)
    }

    public func settingsFrame(in area: CGRect, height: CGFloat, beside workspace: CGRect) -> CGRect {
        let drawer = paneFrame(in: area, drawerHeight: height)
        let width = min(drawer.width, 640)
        let preferredY = self == .top ? workspace.minY - drawer.height - 12 : workspace.maxY + 12
        let y = min(max(preferredY, area.minY), area.maxY - drawer.height)
        return CGRect(x: (drawer.midX - width / 2).rounded(), y: y, width: width, height: drawer.height)
    }

    /// Signed distance in AppKit coordinates from the resting edge to the monitor edge.
    public func drawerTravel(screen: CGRect, visible: CGRect) -> CGFloat {
        switch self {
        case .top: return screen.maxY - visible.maxY
        case .bottom: return screen.minY - visible.minY
        case .left, .right: return 0
        }
    }

    public func transitionFrame(for pane: CGRect, travel: CGFloat) -> CGRect {
        pane.union(pane.offsetBy(dx: 0, dy: travel))
    }
}

public enum NHWorkspaceLayout: String, Codable {
    case center, compact, side
}

public struct NHDisplayPlacement: Codable, Equatable {
    public init(
        floating: NHWorkspaceLayout = .center, dockRight: Bool? = nil, dockWidth: CGFloat = 420,
        center: CGRect? = nil, compact: CGRect? = nil, expandedCenter: CGRect? = nil, expandedCompact: CGRect? = nil
    ) {
        self.floating = floating
        self.dockRight = dockRight
        self.dockWidth = dockWidth
        self.center = center
        self.compact = compact
        self.expandedCenter = expandedCenter
        self.expandedCompact = expandedCompact
    }

    public var floating = NHWorkspaceLayout.center
    public var dockRight: Bool?
    public var dockWidth: CGFloat = 420
    // Floating frames use visible-frame coordinates so desktop rearrangements are harmless.
    public var center: CGRect?
    public var compact: CGRect?
    public var expandedCenter: CGRect?
    public var expandedCompact: CGRect?
    // Once moved together, each clamped frame already has the correct origin.
    public var alignedCenter: Bool?
    public var alignedCompact: Bool?
    public var layout: NHWorkspaceLayout { dockRight == nil ? floating : .side }

    public static func migratingDrawer(top: Bool, height: CGFloat, area: CGRect) -> NHDisplayPlacement {
        var value = NHDisplayPlacement(floating: .compact)
        let edge: NHPanelEdge = top ? .top : .bottom
        value.remember(edge.paneFrame(in: area, drawerHeight: max(280, height)), in: area)
        return value
    }

    public static func clamp(_ frame: CGRect, to area: CGRect) -> CGRect {
        let w = min(area.width, max(360, frame.width))
        let h = min(area.height, max(260, frame.height))
        return CGRect(
            x: min(max(frame.minX, area.minX), area.maxX - w),
            y: min(max(frame.minY, area.minY), area.maxY - h), width: w, height: h)
    }

    public func frame(in area: CGRect, expanded: Bool) -> CGRect {
        if let dockRight {
            return (dockRight ? NHPanelEdge.right : .left).paneFrame(in: area, preferredWidth: max(360, dockWidth))
        }
        let saved = floating == .center ? center : compact
        if expanded, let detail = floating == .center ? expandedCenter : expandedCompact {
            var target = detail.offsetBy(dx: area.minX, dy: area.minY)
            // Older preferences stored two unrelated origins. Retain the
            // detail size but align it with the shelf on that display.
            if let saved, (floating == .center ? alignedCenter : alignedCompact) != true {
                let shelf = saved.offsetBy(dx: area.minX, dy: area.minY)
                target.origin.x = shelf.minX
                if target.minY != shelf.minY && target.maxY != shelf.maxY {
                    target.origin.y = shelf.midY < area.midY ? shelf.minY : shelf.maxY - target.height
                }
            }
            return Self.clamp(target, to: area)
        }
        let size = floating == .center ? CGSize(width: 900, height: 620) : CGSize(width: 1040, height: 320)
        var target =
            saved?.offsetBy(dx: area.minX, dy: area.minY)
            ?? CGRect(
                x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
        if expanded {
            let delta = max(0, 600 - target.height)
            target.origin.y -= target.midY < area.midY ? 0 : delta
            target.size.height += delta
        }
        return Self.clamp(target.integral, to: area)
    }

    // Share the dragged corner while preserving each view's preferred size.
    public mutating func move(_ frame: CGRect, in area: CGRect, expanded: Bool) {
        let moved = Self.clamp(frame, to: area)
        var other = self.frame(in: area, expanded: !expanded)
        other.origin.x = moved.minX
        other.origin.y = moved.midY < area.midY ? moved.minY : moved.maxY - other.height
        if floating == .center { alignedCenter = true } else { alignedCompact = true }
        remember(moved, in: area, expanded: expanded)
        remember(Self.clamp(other, to: area), in: area, expanded: !expanded)
    }

    public mutating func remember(_ frame: CGRect, in area: CGRect, expanded: Bool = false) {
        let value = frame.offsetBy(dx: -area.minX, dy: -area.minY)
        switch layout {
        case .center:
            if expanded { expandedCenter = value } else { center = value }
        case .compact:
            if expanded { expandedCompact = value } else { compact = value }
        case .side: dockWidth = frame.width
        }
    }
}
