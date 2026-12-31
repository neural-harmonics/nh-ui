import NHUI
import SwiftUI

public enum NHTabColorMode: String, Codable { case automatic, manual, theme }

public protocol NHNamedTabItem {
    var id: UUID { get }
    var name: String { get }
    var color: NHResourceColor? { get }
    var colorMode: NHTabColorMode? { get }
}

@MainActor public protocol NHDrawerDragHost: AnyObject {
    var workspaceDrag: NHDrawerDrag? { get set }
}

/// All frames are measured before visual offsets, so crossing a midpoint
/// cannot move that midpoint back under the pointer.
@MainActor public final class NHDrawerDrag: ObservableObject {
    public init() {}
    // An imported layout and its original terminal can share a UUID.
    // Pointer slots must distinguish the complete typed tab identity.
    private var slots: [NHDrawerTabID: UUID] = [:]
    func slot(for id: NHDrawerTabID) -> UUID {
        if let slot = slots[id] { return slot }
        let slot = UUID()
        slots[id] = slot
        return slot
    }
    public struct Preview {
        let id: UUID
        let order: [UUID]
        let frames: [CGRect]
        let source: Int
        public internal(set) var target: Int
        var translation: CGFloat = 0

        func shift(_ item: UUID) -> CGFloat {
            guard let i = order.firstIndex(of: item) else { return 0 }
            let stride = frames[source].width + 3
            if i > source && i <= target { return -stride }
            if i < source && i >= target { return stride }
            if i == source {
                return target > source
                    ? frames[target].maxX - frames[source].maxX : frames[target].minX - frames[source].minX
            }
            return 0
        }
    }

    @Published public private(set) var preview: Preview?
    public let tabs = NSMapTable<NSUUID, NSView>.strongToWeakObjects()
    private weak var pressed: NHDrawerPointer.Sensor?
    private var timer: Timer?
    private var origin = CGPoint.zero
    private var point = CGPoint.zero

    func press(_ sensor: NHDrawerPointer.Sensor, at location: CGPoint) {
        cancel()
        (sensor.window as? any NHDrawerDragHost)?.workspaceDrag = self
        pressed = sensor
        origin = location
        point = location
        let hold = Timer(timeInterval: 0.35, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.begin() }
        }
        timer = hold
        RunLoop.main.add(hold, forMode: .common)
    }

    private func begin() {
        guard let pressed, let input = pressed.input, let window = pressed.window, window.isKeyWindow,
            let source = input.order.firstIndex(of: input.item.id)
        else {
            cancel()
            return
        }
        let frames = input.order.compactMap { id -> CGRect? in
            guard let view = tabs.object(forKey: id as NSUUID), view.window === window else { return nil }
            return view.convert(view.bounds, to: pressed)
        }
        guard frames.count == input.order.count else {
            cancel()
            return
        }
        origin = pressed.convert(origin, from: nil)
        preview = Preview(id: input.item.id, order: input.order, frames: frames, source: source, target: source)
        let scroll = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.scrollIfNeeded() }
        }
        timer = scroll
        RunLoop.main.add(scroll, forMode: .common)
    }

    private func scrollIfNeeded() {
        guard let pressed, pressed.window?.isKeyWindow == true else {
            cancel()
            return
        }
        guard let scroll = pressed.enclosingScrollView else { return }
        let clip = scroll.contentView
        let p = clip.convert(point, from: nil)
        guard clip.bounds.contains(p) else { return }
        let step: CGFloat = p.x < clip.bounds.minX + 25 ? -6 : p.x > clip.bounds.maxX - 25 ? 6 : 0
        guard step != 0 else { return }
        var rect = clip.bounds
        rect.origin.x += step
        clip.scroll(to: clip.constrainBoundsRect(rect).origin)
        scroll.reflectScrolledClipView(clip)
        update(point)
    }

    @discardableResult func update(_ location: CGPoint) -> Bool {
        point = location
        guard let pressed else { return false }
        guard var drag = preview else {
            if hypot(location.x - origin.x, location.y - origin.y) > 5 { cancel() }
            return false
        }
        let p = pressed.convert(location, from: nil)
        drag.translation = p.x - origin.x
        drag.target =
            drag.frames.indices.filter { index in
                let middle = drag.frames[index].midX
                return index < drag.source ? middle < p.x : index > drag.source && middle <= p.x
            }.count
        preview = drag
        guard let first = drag.frames.first, let last = drag.frames.last else { return false }
        if let clip = pressed.enclosingScrollView?.contentView,
            !clip.bounds.contains(clip.convert(location, from: nil))
        {
            return false
        }
        return first.union(last).contains(p)
    }

    func release(_ sensor: NHDrawerPointer.Sensor, event: NSEvent) {
        guard sensor === pressed, let input = sensor.input else { return }
        let valid = update(event.locationInWindow)
        let drag = preview
        let clicked = pressed != nil && sensor.bounds.contains(sensor.convert(event.locationInWindow, from: nil))
        cancel()
        if let drag {
            if valid, drag.order == input.order, drag.target != drag.source { input.move(drag.target) }
        } else if clicked {
            if input.projectActions != nil, let panel = sensor.window, panel is any NHDrawerDragHost,
                panel.attachedSheet == nil
            {
                panel.makeKeyAndOrderFront(nil)
            }
            if event.clickCount == 2 { input.rename() } else { input.select() }
        }
    }

    public func cancel() {
        timer?.invalidate()
        timer = nil
        pressed = nil
        if preview != nil { preview = nil }
    }
}

public struct NHDrawerPointer: NSViewRepresentable {
    public init(
        item: any NHNamedTabItem, order: [UUID], drag: NHDrawerDrag, select: @escaping () -> Void,
        rename: @escaping () -> Void, requestDeletion: @escaping () -> Void, move: @escaping (Int) -> Void,
        color: @escaping (NHTabColorMode, NHResourceColor?) -> Void,
        customColor: String? = nil, chooseCustom: (() -> Void)? = nil,
        projectActions: [(String, () -> Void)]? = nil,
        extraActions: [(String, () -> Void)] = [], deleteTitle: String = "Delete Workspace…"
    ) {
        self.item = item
        self.order = order
        self.drag = drag
        self.select = select
        self.rename = rename
        self.requestDeletion = requestDeletion
        self.move = move
        self.color = color
        self.customColor = customColor
        self.chooseCustom = chooseCustom
        self.projectActions = projectActions
        self.extraActions = extraActions
        self.deleteTitle = deleteTitle
    }
    let extraActions: [(String, () -> Void)]
    let deleteTitle: String
    public let item: any NHNamedTabItem
    let order: [UUID]
    let drag: NHDrawerDrag
    let select: () -> Void
    let rename: () -> Void
    let requestDeletion: () -> Void
    let move: (Int) -> Void
    let color: (NHTabColorMode, NHResourceColor?) -> Void
    let customColor: String?
    let chooseCustom: (() -> Void)?

    var projectActions: [(String, () -> Void)]? = nil

    public func makeNSView(context: Context) -> Sensor { Sensor() }
    public func updateNSView(_ view: Sensor, context: Context) {
        view.input = self
        drag.tabs.setObject(view, forKey: item.id as NSUUID)
    }

    public final class Sensor: NSView {
        public fileprivate(set) var input: NHDrawerPointer?
        public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        public override func mouseDown(with event: NSEvent) {
            if event.modifierFlags.contains(.control) {
                rightMouseDown(with: event)
                return
            }
            input?.drag.press(self, at: event.locationInWindow)
        }
        public override func mouseDragged(with event: NSEvent) { input?.drag.update(event.locationInWindow) }
        public override func mouseUp(with event: NSEvent) { input?.drag.release(self, event: event) }
        public override func rightMouseDown(with event: NSEvent) {
            if let menu = menu(for: event) { NSMenu.popUpContextMenu(menu, with: event, for: self) }
        }
        public override func menu(for event: NSEvent) -> NSMenu? {
            guard let input, let index = input.order.firstIndex(of: input.item.id) else { return nil }
            input.drag.cancel()
            let menu = NSMenu()
            menu.autoenablesItems = false
            func add(_ title: String, enabled: Bool = true, checked: Bool = false, action: @escaping () -> Void) {
                let entry = menu.addItem(withTitle: title, action: #selector(invoke(_:)), keyEquivalent: "")
                entry.target = self
                entry.representedObject = action
                entry.isEnabled = enabled
                entry.state = checked ? .on : .off
            }
            if input.projectActions == nil { add("Rename…", action: input.rename) }
            add("Move Left", enabled: index > 0) { input.move(index - 1) }
            add("Move Right", enabled: index + 1 < input.order.count) { input.move(index + 1) }
            menu.addItem(.separator())
            if let actions = input.projectActions {
                for (title, action) in actions { add(title, action: action) }
                return menu
            }
            let colors = NHResourceColor.allCases
            let palette = NSMenu.palette(colors: colors.map(\.swatch), titles: colors.map { $0.rawValue.capitalized }) {
                menu in
                if let item = menu.selectedItems.first, let i = menu.items.firstIndex(of: item),
                    colors.indices.contains(i)
                {
                    input.color(.manual, colors[i])
                }
            }
            // The default palette allows multiple selections. Only an explicit
            // preset should be checked, never the resolved automatic tint.
            palette.selectionMode = .selectOne
            // Legacy workspaces can have a preset without an explicit mode.
            if input.customColor == nil, (input.item.colorMode ?? .manual) == .manual,
                let i = colors.firstIndex(where: { $0 == input.item.color }) {
                palette.selectedItems = [palette.items[i]]
            }
            menu.addItem(withTitle: "Tab color", action: nil, keyEquivalent: "").submenu = palette
            if let choose = input.chooseCustom {
                add("Custom Color…", checked: input.customColor != nil, action: choose)
                menu.items.last?.image = NSImage(systemSymbolName: "paintpalette", accessibilityDescription: nil)
            }
            add("Use automatic color", checked: input.customColor == nil && input.item.colorMode == .automatic) {
                input.color(.automatic, nil)
            }
            add("Use theme color", checked: input.customColor == nil && input.item.colorMode == .theme) {
                input.color(.theme, nil)
            }
            menu.addItem(.separator())
            for (title, action) in input.extraActions { add(title, action: action) }
            add(input.deleteTitle, action: input.requestDeletion)
            menu.items.last?.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
            return menu
        }
        @objc private func invoke(_ sender: NSMenuItem) { (sender.representedObject as? () -> Void)?() }
    }
}

public struct NHNamedTab: View {
    public init(input: NHDrawerPointer, dragState: NHDrawerDrag, selected: Bool, accent: Color, palette: NHPalette) {
        self.input = input
        self.dragState = dragState
        self.selected = selected
        self.accent = accent
        self.palette = palette
    }
    let input: NHDrawerPointer
    @ObservedObject var dragState: NHDrawerDrag
    let selected: Bool
    let accent: Color
    let palette: NHPalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @State private var hovered = false

    private var tint: Color {
        if let hex = input.customColor { return nhTerminalTint(hex, fallback: input.item.color ?? .mint) }
        guard input.item.colorMode != .theme, let color = input.item.color else { return accent }
        return Color(nsColor: color.swatch)
    }

    private var label: some View {
        let shape = RoundedRectangle(cornerRadius: 5)
        return HStack(spacing: 6) {
            Text(input.item.name).font(.caption.weight(selected ? .semibold : .medium)).lineLimit(1)
            if input.chooseCustom != nil {
                Circle().fill(tint).frame(width: 8, height: 8)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.28), lineWidth: 0.5))
            }
        }
            .frame(maxWidth: 180).padding(.horizontal, 10).padding(.vertical, 4)
            .foregroundStyle(.primary)
            .background(tint.opacity((selected ? 0.32 : 0.15) + (hovered ? 0.07 : 0)), in: shape)
            .background(opaque ? palette.reading : Color.clear, in: shape)
            .overlay(
                shape.strokeBorder(
                    selected ? tint : palette.increasedContrast ? palette.rim : .clear,
                    lineWidth: palette.increasedContrast ? 2 : 1))
    }

    public var body: some View {
        let drag = dragState.preview
        let id = input.item.id
        let moving = drag?.id == id
        Button(action: input.select) {
            label.opacity(moving ? 0.24 : 1)
                .overlay(alignment: .leading) {
                    if moving { Rectangle().fill(tint).frame(width: 2).offset(x: -2) }
                }
                .offset(x: drag?.shift(id) ?? 0)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: drag?.target)
        }
        .buttonStyle(.plain)
        .overlay(input)
        .overlay {
            if moving, let drag {
                label.background(palette.reading, in: RoundedRectangle(cornerRadius: 5))
                    .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                    .offset(x: drag.translation, y: -1).allowsHitTesting(false)
            }
        }
        .zIndex(moving ? 1 : 0)
        .onHover { hovered = $0 }
        .help(input.item.name)
        .accessibilityAddTraits(selected ? .isSelected : [])

        .accessibilityActions {
            if let actions = input.projectActions {
                ForEach(actions.indices, id: \.self) { i in Button(actions[i].0, action: actions[i].1) }
            } else {
                Button("Rename", action: input.rename)
                if let choose = input.chooseCustom { Button("Custom Color", action: choose) }
                ForEach(input.extraActions.indices, id: \.self) { index in
                    Button(input.extraActions[index].0, action: input.extraActions[index].1)
                }
                Button(input.deleteTitle, action: input.requestDeletion)
            }
            if let index = input.order.firstIndex(of: id) {
                if index > 0 { Button("Move Left") { input.move(index - 1) } }
                if index + 1 < input.order.count { Button("Move Right") { input.move(index + 1) } }
            }
        }
    }
}
