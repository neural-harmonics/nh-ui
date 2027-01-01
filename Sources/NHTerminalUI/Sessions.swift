import NHDrawer
import NHUI
import SwiftUI
import TerminalKit
import UserNotifications

public struct NHSessionSettings: View {
    @AppStorage(SessionCloseChoice.key) private var choice = SessionCloseChoice.ask
    @AppStorage(SessionCloseChoice.showMenu) private var show = true
    @AppStorage(SessionCloseChoice.count) private var count = true
    @AppStorage(SessionCloseChoice.badge) private var badge = false
    @AppStorage(SessionCloseChoice.notify) private var notify = false
    @AppStorage(SessionCloseChoice.minutes) private var minutes = 5
    @State private var denied = false
    private let accessory: Bool
    public init(accessory: Bool = false) { self.accessory = accessory }
    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("When closing a terminal window", selection: $choice) {
                ForEach(SessionCloseChoice.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Text("Stopping ends every session in the window. You’ll always review this before it happens.")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            Text("Background visibility").font(.headline)
            if !accessory { Toggle("Show in the menu bar", isOn: $show) }
            Toggle("Show background session count", isOn: $count).disabled(!accessory && !show)
            if !accessory { Toggle("Badge the Dock when attention is needed", isOn: $badge) }
            Toggle("Notify when a session needs attention", isOn: $notify)
                .onChange(of: notify) { _, enabled in
                    if enabled {
                        Task {
                            denied =
                                (try? await UNUserNotificationCenter.current().requestAuthorization(options: [
                                    .alert
                                ])) != true
                            if denied { notify = false }
                        }
                    }
                }
            if denied { Text("Allow notifications in macOS System Settings.").foregroundStyle(.secondary) }
            Divider()
            Label("Unattended sessions", systemImage: "checkmark.shield").font(.headline)
            Picker("Remind me about possible sign-in prompts", selection: $minutes) {
                Text("Never").tag(0)
                ForEach([1, 5, 15, 30, 60], id: \.self) {
                    Text($0 == 1 ? "After 1 minute" : "After \($0) minutes").tag($0)
                }
            }.disabled(!notify)
            Text(
                "Reminders require notifications. Remote prompts and idle SSH sessions can’t always be verified. Silence never stops a command."
            )
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.toggleStyle(.switch).frame(maxWidth: .infinity, alignment: .leading)
    }
}

public struct NHSessionFilter: View {
    @Binding var value: SessionFilter
    public init(_ value: Binding<SessionFilter>) { _value = value }
    public var body: some View {
        Picker("Session filter", selection: $value) {
            ForEach(SessionFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.labelsHidden().fixedSize().controlSize(.small)
    }
}

public struct NHSessionStatus: View {
    let activity: SessionActivity
    let compact: Bool
    public init(_ activity: SessionActivity, compact: Bool = false) {
        self.activity = activity
        self.compact = compact
    }
    private var icon: (String, Color) {
        if activity.sensitive { return ("lock.shield", .orange) }
        if activity.failed { return ("xmark.circle", .red) }
        if activity.attention { return ("exclamationmark.triangle", .orange) }
        if activity.working { return ("play", .mint) }
        if activity.exitCode == 0 { return ("checkmark.circle", .green) }
        if [.connected, .ssh].contains(activity.kind) { return ("network", .blue) }
        return (activity.kind == .unknown ? "questionmark.circle" : "circle", .secondary)
    }
    public var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon.0).foregroundStyle(icon.1)
            if !compact {
                Text(activity.label)
                if let started = activity.started {
                    Text(started, style: .timer).monospacedDigit().fixedSize()
                } else if let elapsed = activity.elapsed, elapsed >= 1 {
                    Text("\(Int(elapsed))s").foregroundStyle(.secondary)
                }
            }
        }.font(.caption).lineLimit(1).help(activity.label)
            .accessibilityElement(children: .combine).accessibilityLabel(activity.label)
    }
}

public struct NHSessionPanes: View {
    let panes: [SessionPane]
    let activate: (UUID) -> Void
    private let inline: Bool
    private var rows = NHDrawerRows()
    public init(_ panes: [SessionPane], inline: Bool = false, activate: @escaping (UUID) -> Void) {
        self.inline = inline
        self.panes = panes
        self.activate = activate
    }
    // Follow the terminal shelf's Name, Context and Activity columns when they fit.
    private func columns(_ pane: SessionPane) -> some View {
        HStack(spacing: 0) {
            Image(systemName: "rectangle.split.2x1").frame(width: 28).padding(.trailing, 8)
            Text(pane.name).fontWeight(.medium).truncationMode(.middle)
                .frame(minWidth: 152, maxWidth: .infinity, alignment: .leading)
            Text((pane.context as NSString).abbreviatingWithTildeInPath)
                .foregroundStyle(.secondary).truncationMode(.middle)
                .padding(.trailing, 12).frame(width: 212, alignment: .leading)
            HStack {
                NHSessionStatus(pane.activity)
                Spacer()
                Image(systemName: "arrow.right.circle").foregroundStyle(Color.accentColor).frame(width: 28)
            }.frame(width: 324)
        }
        .lineLimit(1).padding(.leading, rows.previews ? rows.previewWidth + 8 : 0)
        .padding(.horizontal, 10).padding(.vertical, 6)
    }

    public var body: some View {
        VStack(spacing: 3) {
            ForEach(panes) { pane in
                Button {
                    activate(pane.id)
                } label: {
                    ViewThatFits(in: .horizontal) {
                        if inline { columns(pane) }
                        HStack(spacing: 8) {
                            Image(systemName: "rectangle.split.2x1")
                            Text(pane.name).fontWeight(.medium).truncationMode(.middle)
                            Spacer(minLength: 4)
                            ViewThatFits(in: .horizontal) {
                                HStack {
                                    Text(pane.context).foregroundStyle(.secondary).truncationMode(.middle)
                                    NHSessionStatus(pane.activity)
                                }.fixedSize()
                                NHSessionStatus(pane.activity)
                            }
                            Image(systemName: "arrow.right.circle").foregroundStyle(Color.accentColor)
                        }.lineLimit(1).padding(6).padding(.horizontal, inline ? 10 : 0)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).help("Open and focus " + pane.name)
                    #if DEBUG
                        .background(NHActionMarker(identifier: "session-focus-" + pane.id.uuidString))
                    #endif
            }
        }.font(.callout)
    }
}

public struct NHSessionSummary: View {
    let panes: [SessionPane]
    let expanded: Bool
    let expand: (() -> Void)?
    let focus: (UUID) -> Void
    @State private var show = false
    public init(_ panes: [SessionPane], expanded: Bool = false, expand: (() -> Void)? = nil, focus: @escaping (UUID) -> Void) {
        self.expanded = expanded
        self.panes = panes
        self.expand = expand
        self.focus = focus
    }
    public var body: some View {
        if let first = panes.priorityPane {
            if panes.count == 1 {
                NHSessionStatus(first.activity)
            } else {
                Button {
                    if let expand { expand() } else { show.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        NHSessionStatus(first.activity, compact: true)
                        Text(panes.activitySummary).lineLimit(1)
                        Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption2)
                    }
                }.buttonStyle(.plain).help(panes.activitySummary)
                    .accessibilityLabel((expanded ? "Hide" : "Show") + " \(panes.count) panes, " + panes.activitySummary)
                    #if DEBUG
                        .background(NHActionMarker(identifier: "session-pane-disclosure"))
                    #endif
                    .popover(isPresented: $show) {
                        ScrollView {
                            NHSessionPanes(panes) { id in
                                show = false
                                focus(id)
                            }
                        }
                        .frame(width: 360, height: min(340, CGFloat(panes.count) * 34)).padding(8)
                    }
            }
        }
    }
}

@MainActor public enum NHSessionDialog {
    public static func rename(_ current: String?, save: (String?) -> Void) {
        let alert = NSAlert()
        alert.messageText = "Rename Pane"
        alert.informativeText = "Leave blank to use the automatic name."
        let field = NSTextField(string: current ?? "")
        field.frame.size = NSSize(width: 260, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        save(text.isEmpty ? nil : String(text.prefix(80)))
    }

    /// Called only for a user-initiated window close. Docking and internal cleanup bypass it.
    public static func close(
        _ window: NSWindow, panes: [SessionPane], settings: String,
        keep: @escaping () -> Void, stop: @escaping () async throws -> Void
    ) {
        guard window.attachedSheet == nil else { return }
        let choice = SessionCloseChoice.preferred()
        guard !panes.isEmpty, choice != .keep else {
            keep()
            return
        }
        let title = window.title
        let summary = "\(panes.count) \(panes.count == 1 ? "session" : "sessions") · " + panes.activitySummary
        func remember(_ value: SessionCloseChoice, _ enabled: Bool) {
            if enabled { UserDefaults.standard.set(value.rawValue, forKey: SessionCloseChoice.key) }
        }
        func review(_ save: Bool) {
            let alert = NSAlert()
            alert.messageText = "Stop “\(title)”?"
            alert.informativeText =
                summary
                + "\n\nThis ends all sessions in this terminal, including hidden panes. The saved terminal stays in your library."
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Stop Terminal").hasDestructiveAction = true
            alert.beginSheetModal(for: window) { response in
                guard response == .alertSecondButtonReturn else { return }
                Task { @MainActor in
                    do {
                        try await stop()
                        remember(.stop, save)
                    } catch { NSAlert(error: error).runModal() }
                }
            }
        }
        if choice == .stop {
            review(false)
            return
        }
        let sheet = NSPanel(
            contentRect: .zero, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        sheet.titlebarAppearsTransparent = true
        sheet.titleVisibility = .hidden
        sheet.isReleasedWhenClosed = false
        sheet.appearance = window.effectiveAppearance
        let model = SessionCloseModel()
        let content = NSHostingView(
            rootView: SessionCloseView(
                model: model, title: title, summary: summary, settings: settings,
                width: max(380, min(520, window.frame.width - 32))
            ) { [weak window, weak sheet] response in
                if let sheet { window?.endSheet(sheet, returnCode: response) }
            })
        content.safeAreaRegions = []
        sheet.contentView = content
        sheet.setContentSize(content.fittingSize)
        window.beginSheet(sheet) { response in
            if response == .alertFirstButtonReturn {
                remember(.keep, model.save)
                keep()
            }
            if response == .alertThirdButtonReturn { review(model.save) }
        }
    }
}

private final class SessionCloseModel: ObservableObject {
    @Published var save = false
}

private struct SessionCloseView: View {
    @ObservedObject var model: SessionCloseModel
    let title: String
    let summary: String
    let settings: String
    let width: CGFloat
    let finish: (NSApplication.ModalResponse) -> Void
    private var appearance = NHAppearanceSettings()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(systemName: "terminal").font(.system(size: 30)).foregroundStyle(appearance.palette.accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Close “\(title)”?").font(.title2.bold()).lineLimit(2).truncationMode(.middle)
                    Text(summary).font(.callout).foregroundStyle(.secondary)
                }
            }
            Text(
                "Keep your sessions running in the background. Reopen this terminal from the drawer to return to your panes."
            )
            .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Remember my choice", isOn: $model.save).toggleStyle(.checkbox)
                    #if DEBUG
                        .background(NHActionMarker(identifier: "session-remember"))
                    #endif
                Text("Change this in " + settings + ".").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button("Stop Terminal…", role: .destructive) { finish(.alertThirdButtonReturn) }
                Spacer()
                Button("Cancel") { finish(.alertSecondButtonReturn) }.keyboardShortcut(.cancelAction)
                Button("Keep Running") { finish(.alertFirstButtonReturn) }.keyboardShortcut(.defaultAction)
            }.padding(.top, 4)
        }.padding(22).frame(width: width, alignment: .leading)
            .background(NHMaterialSurface(shape: Rectangle())).tint(appearance.palette.accent)
    }
}
