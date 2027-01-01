import NHUI
import NHWindows
import SwiftUI

/// The compact shelf fills each line before starting the next. Other presentations
/// keep a single column aligned with the resource header.
public struct NHDrawerGrid<Content: View>: View {
    private let compact: Bool
    private let preferredWidth: CGFloat
    private let content: Content
    private var rows = NHDrawerRows()
    @State private var availableWidth: CGFloat = 320

    public init(compact: Bool, preferredWidth: CGFloat = 320, @ViewBuilder content: () -> Content) {
        self.compact = compact
        self.preferredWidth = preferredWidth
        self.content = content()
    }

    private var columns: [GridItem] {
        guard compact else { return [GridItem(.flexible())] }
        let minimum = min(max(preferredWidth, 380), max(160, availableWidth))
        return [GridItem(.adaptive(minimum: minimum), spacing: 8)]
    }

    public var body: some View {
        LazyVGrid(columns: columns, spacing: rows.gap) { content }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
    }
}

private struct CompactCardOutline: ViewModifier {
    let compact: Bool
    @Environment(\.displayScale) private var displayScale
    private var appearance = NHAppearanceSettings()

    func body(content: Content) -> some View {
        content.overlay {
            if compact {
                RoundedRectangle(cornerRadius: NHInterfaceMetrics.cardRadius)
                    .strokeBorder(appearance.palette.rim, lineWidth: 1 / displayScale)
                    .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    public func nhCompactCardOutline(_ compact: Bool) -> some View {
        modifier(CompactCardOutline(compact: compact))
    }
}

public struct NHDrawerRows: DynamicProperty {
    public init() {}
    // Keep the existing terminal setting as the single preference, including on upgrade.
    public static let previewKey = "terminalPreviews"
    public static let heightKey = "drawerRowHeight"
    public static let range: ClosedRange<Double> = 32...92
    @AppStorage(previewKey) public var previews = true
    @AppStorage(heightKey) public var points = 40.0
    public var height: CGFloat { min(92, max(32, points.rounded())) }
    public var singleLine: Bool { height < 40 }
    public var inset: CGFloat { min(10, max(2, (height - 28) / 4)) }
    public var contentHeight: CGFloat { height - 2 * inset }
    public var previewWidth: CGFloat { floor(contentHeight / 0.6) }
    public var gap: CGFloat { height < 48 ? 4 : 8 }
    public var avatar: CGFloat { min(28, height - 8) }
}

private struct HoverOnlyKey: EnvironmentKey {
    public static let defaultValue = false
}

extension EnvironmentValues {
    public var previewOnDemand: Bool {
        get { self[HoverOnlyKey.self] }
        set { self[HoverOnlyKey.self] = newValue }
    }
}

// Keep one live view hierarchy when a drawer crosses the stacking threshold.
// In particular a resize must not remount a preview or its observation task.
private struct DrawerRowLayout: Layout {
    let minimumLeading: CGFloat
    let minimumStatus: CGFloat
    let minimumHeight: CGFloat
    let previewWidth: CGFloat
    let reserveMenu: Bool

    private func frames(_ width: CGFloat, _ views: Subviews) -> [CGRect] {
        let actions = views[2].sizeThatFits(.unspecified)
        let status = views[1].sizeThatFits(.unspecified)
        let gap: CGFloat = width < 480 ? 6 : 10
        let actionWidth = max(actions.width, width >= 650 ? 130 : width >= 380 ? 96 : 0)
        let available = width - actionWidth - 2 * gap
        let compactLeading = 120 + previewWidth
        let column: CGFloat
        if width >= 650 {
            column = 124
        } else if width >= 480 {
            column = min(96, max(54, available - compactLeading))
        } else if width >= 340 {
            column = 54
        } else {
            column = min(status.width, max(54, available - compactLeading))
        }
        let leadingWidth = available - max(column, minimumStatus)
        let stacked = leadingWidth < compactLeading
        let leading = views[0].sizeThatFits(.init(width: stacked ? width : leadingWidth, height: nil))
        let statusWidth = stacked ? max(0, width - actions.width - gap) : max(column, minimumStatus)
        let separate = stacked && statusWidth < min(status.width, 84)
        let state = views[1].sizeThatFits(.init(width: separate ? width : statusWidth, height: nil))
        let bottom = max(actions.height, state.height)
        let height = stacked ? leading.height + 6 + bottom : max(minimumHeight, leading.height, bottom)
        let y = stacked ? leading.height + 6 : 0
        return [
            CGRect(
                x: 0, y: stacked ? 0 : (height - leading.height) / 2, width: stacked ? width : leadingWidth,
                height: leading.height),
            CGRect(
                x: stacked ? 0 : leadingWidth + gap, y: separate ? y : y + (height - y - state.height) / 2,
                width: separate ? width : statusWidth, height: state.height),
            CGRect(
                x: width - actions.width - (reserveMenu && actions.width + 34 <= actionWidth ? 34 : 0),
                y: separate ? y + state.height + 4 : y + (height - y - actions.height) / 2,
                width: actions.width, height: actions.height),
        ]
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = max(proposal.width ?? minimumLeading, subviews[2].sizeThatFits(.unspecified).width)
        let height = frames(width, subviews).map(\.maxY).max() ?? 0
        return CGSize(width: width, height: max(minimumHeight, height))
    }
    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        for (view, frame) in zip(subviews, frames(bounds.width, subviews)) {
            view.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: .init(frame.size))
        }
    }
}

public struct NHDrawerItemRow<Leading: View, Status: View, Actions: View>: View {
    public init(
        minimumLeading: CGFloat = 230, minimumStatus: CGFloat = 0, reserveMenu: Bool = false,
        preview: AnyView? = nil, drawsBackground: Bool = true, @ViewBuilder leading: @escaping () -> Leading,
        @ViewBuilder status: @escaping () -> Status, @ViewBuilder actions: @escaping () -> Actions
    ) {
        self.minimumLeading = minimumLeading
        self.minimumStatus = minimumStatus
        self.reserveMenu = reserveMenu
        self.preview = preview
        self.drawsBackground = drawsBackground
        self.leading = leading
        self.status = status
        self.actions = actions
    }
    var minimumLeading: CGFloat = 230
    var minimumStatus: CGFloat = 0
    var reserveMenu = false
    private var rows = NHDrawerRows()
    private let drawsBackground: Bool
    var preview: AnyView? = nil
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var status: () -> Status
    @ViewBuilder var actions: () -> Actions
    private var appearance = NHAppearanceSettings()

    public var body: some View {
        DrawerRowLayout(
            minimumLeading: minimumLeading, minimumStatus: minimumStatus,
            minimumHeight: rows.contentHeight,
            previewWidth: rows.previews && preview != nil ? rows.previewWidth + 8 : 0,
            reserveMenu: reserveMenu
        ) {
            HStack(spacing: 8) {
                if rows.previews, let preview {
                    preview.frame(width: rows.previewWidth, height: rows.contentHeight)
                }
                leading()
            }.frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) {
                    if !rows.previews, let preview {
                        preview.environment(\.previewOnDemand, true).allowsHitTesting(false)
                    }
                }
            HStack(spacing: 6, content: status).font(.caption).lineLimit(1)
                .frame(minWidth: 0, alignment: .leading)
            HStack(spacing: 6, content: actions).fixedSize()
                .foregroundStyle(appearance.palette.accent).tint(appearance.palette.accent)
        }
        .padding(.horizontal, 10).padding(.vertical, rows.inset)
        .controlSize(.small)
        #if DEBUG
            .background(NHActionMarker(identifier: "drawer-resource-row"))
        #endif
        .background(
            drawsBackground ? appearance.palette.surface : Color.clear,
            in: RoundedRectangle(cornerRadius: NHInterfaceMetrics.cardRadius)
        )
        .contentShape(RoundedRectangle(cornerRadius: NHInterfaceMetrics.cardRadius))
    }
}

public enum NHDrawerAction: String {
    case open = "arrow.right.circle"
    case detach = "arrow.up.right.square"
    case dock = "arrow.down.left.square"
    case start = "play.fill"
    case pin = "pin"
    case unpin = "pin.fill"
    case inspect = "eye"
}

extension View {
    public func nhDrawerControl(_ label: String) -> some View {
        font(.system(size: 14, weight: .medium))
            .frame(width: 28, height: 28)
            .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
            .help(label).accessibilityLabel(label)
    }
}

public struct NHDrawerActionButton: View {
    @Environment(\.nhDragBarStyle) private var barStyle
    let icon: NHDrawerAction
    let label: String
    let id: UUID
    let perform: () -> Void

    public init(_ icon: NHDrawerAction, _ label: String, _ id: UUID, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.id = id
        perform = action
    }

    public var body: some View {
        let identifier = "drawer-\(icon.rawValue)-\(id.uuidString)"
        if barStyle != nil {
            NHToolbarButton(title: label, symbol: icon.rawValue, identifier: identifier, action: perform)
        } else {
            Button(action: perform) {
                Image(systemName: icon.rawValue).frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain).nhDrawerControl(label)
            .accessibilityIdentifier(identifier)
            #if DEBUG
                .background(NHActionMarker(identifier: identifier))
            #endif
        }
    }
}

// Match the full-width ResourceColumns and DrawerRowLayout tracks.
public struct NHResourceHeader: View {
    private let sessions: Bool
    public init(sessions: Bool = false) { self.sessions = sessions }
    private var rows = NHDrawerRows()
    public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                Text("Name").frame(minWidth: 152, maxWidth: .infinity, alignment: .leading)
                if !sessions { Text("Provider").frame(width: 178, alignment: .leading) }
                Text(sessions ? "Context" : "Location").frame(width: 212, alignment: .leading)
                Text(sessions ? "Activity" : "Status").frame(width: sessions ? 324 : 264, alignment: .leading)
            }.padding(.leading, 46 + (rows.previews ? rows.previewWidth + 8 : 0))
                .padding(.trailing, 10).font(.caption).foregroundStyle(.secondary)
            Color.clear.frame(height: 0)
        }.accessibilityHidden(true)
    }
}

public func nhDrawerLocation(host: String, folder: String) -> String {
    let leaf = folder.split(separator: "/").last.map(String.init) ?? folder
    let visible = UUID(uuidString: leaf) == nil ? leaf : "Private workspace"
    return [host, visible].filter { !$0.isEmpty }.joined(separator: " · ")
}

public struct NHResourceName: View {
    let search: (term: String, accent: Color)?
    public init(name: String, detail: String, search: (term: String, accent: Color)? = nil) {
        self.name = name
        self.detail = detail
        self.search = search
    }
    let name: String
    var detail = ""
    private var rows = NHDrawerRows()
    private var title: Text {
        guard let search else { return Text(name) }
        var value = AttributedString(name)
        if let range = value.range(of: search.term, options: .caseInsensitive) {
            value[range].foregroundColor = search.accent
        }
        return Text(value)
    }
    public var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            title.font(.headline).lineLimit(1)
            if !rows.singleLine && !detail.isEmpty {
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }.help(detail.isEmpty ? name : name + " · " + detail)
    }
}
