import NHWindows
import NHUI
import SwiftUI
import TerminalKit

private struct ThemeSheetStyle: ViewModifier {
    private var appearance = NHAppearanceSettings()
    func body(content: Content) -> some View {
        content
            .nhWindowFocus(neutral: true)
            .presentationBackground(appearance.palette.reading)
            .tint(appearance.palette.accent)
            .environment(\.colorScheme, appearance.overrideScheme ?? appearance.systemScheme)
    }
}

public struct NHTerminalThemePicker<Store: NHThemeStore>: View {
    @ObservedObject var store: Store
    let profile: TerminalProfile
    @Binding var selection: String
    var inherits = false
    let tracking: Bool

    public init(
        store: Store, profile: TerminalProfile, selection: Binding<String>,
        inherits: Bool = false, tracking: Bool = true
    ) {
        self.store = store
        self.profile = profile
        self._selection = selection
        self.inherits = inherits
        self.tracking = tracking
    }
    @State private var browsing = false

    public var body: some View {
        HStack(spacing: 8) {
            Picker("Color theme", selection: $selection) {
                if inherits {
                    Text(selection.isEmpty ? "Use profile theme · " + profile.theme : "Use profile theme").tag("")
                    Divider()
                }
                ForEach(store.themes) { theme in Text(theme.id).tag(theme.id) }
            }.labelsHidden().frame(maxWidth: .infinity, alignment: .leading).help(profile.theme)
            Button("Browse…") { browsing = true }.help("Browse terminal color themes")
                #if DEBUG
                    .background(NHActionMarker(identifier: "browse-terminal-themes"))
                #endif
        }.sheet(isPresented: $browsing) {
            let browser = NHTerminalThemeBrowser(store: store, profile: profile, tracking: tracking) { name in
                selection = name
                browsing = false
            }
            .padding(18)
            .modifier(ThemeSheetStyle())
            .frame(
                minWidth: 500, idealWidth: 780, maxWidth: .infinity, minHeight: 340, idealHeight: 540,
                maxHeight: .infinity)
            if #available(macOS 15, *) {
                browser.presentationSizing(.fitted)
            } else {
                browser
            }
        }
    }
}

private struct ThemeRepositorySettings<Store: NHThemeStore>: View {
    @ObservedObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var baseline: ThemeSource?
    @State private var url: String
    @State private var folders: ThemeCollection?
    @State private var selection: String?
    @State private var problem = ""
    @State private var connection: Task<Void, Never>?
    @State private var confirmRemoval = false

    init(store: Store) {
        self.store = store
        _baseline = State(initialValue: store.catalog?.source)
        _url = State(initialValue: store.catalog?.source.repository ?? "")
    }

    private func connect() {
        problem = ""
        selection = nil
        folders = nil
        connection = Task {
            defer { connection = nil }
            do {
                let result = try await ThemeCollection.connect(url)
                try Task.checkCancellation()
                folders = result
            } catch { if !Task.isCancelled { problem = error.localizedDescription } }
        }
    }

    private func save(remove: Bool) {
        do {
            let next: ThemeCatalog?
            if remove {
                next = nil
            } else if let selection, let folders {
                next = try folders.catalog(selection)
            } else {
                return
            }
            try store.configure(next, replacing: baseline)
            dismiss()
        } catch { problem = error.localizedDescription }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Theme repository").font(.headline)
            Text("Connect to a public HTTPS Git repository, then choose the folder containing .itermcolors files.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("Git URL", text: $url).textFieldStyle(.roundedBorder).help(url)
                    .disabled(connection != nil)
                    .onChange(of: url) {
                        folders = nil
                        selection = nil
                        problem = ""
                    }
                if connection != nil { ProgressView().controlSize(.small) }
                Button("Connect…", action: connect).disabled(url.isEmpty || connection != nil)
                    #if DEBUG
                        .background(NHActionMarker(identifier: "connect-theme-repository"))
                    #endif
            }
            if let folders {
                Picker("Theme folder", selection: $selection) {
                    Text("Choose a folder…").tag(String?.none)
                    ForEach(folders.folders, id: \.self) { folder in
                        Text("\(folder.isEmpty ? "Repository root" : folder) · \(folders.count(folder)) themes")
                            .tag(Optional(folder))
                    }
                }
                #if DEBUG
                    .background(NHActionMarker(identifier: "choose-theme-folder"))
                #endif
            } else if let baseline {
                Text("Saved folder · \(baseline.folder.isEmpty ? "Repository root" : baseline.folder)")
                    .lineLimit(1).truncationMode(.middle)
            }
            if !problem.isEmpty {
                Text(problem).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            Text(
                "Browsing works offline. Refresh downloads changes and updates installed themes from this source."
            )
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                if baseline != nil {
                    Button("Remove…", role: .destructive) { confirmRemoval = true }.disabled(connection != nil)
                }
                Spacer()
                Button("Cancel") {
                    connection?.cancel()
                    dismiss()
                }.keyboardShortcut(.cancelAction)
                    #if DEBUG
                        .background(NHActionMarker(identifier: "cancel-theme-repository"))
                    #endif
                Button("Save") { save(remove: false) }.disabled(selection == nil).keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 520)
            .interactiveDismissDisabled()
            .onDisappear { connection?.cancel() }
            .alert("Remove this repository?", isPresented: $confirmRemoval) {
                Button("Remove", role: .destructive) { save(remove: true) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Installed themes and favorites stay on this Mac.")
            }
    }
}

public struct NHTerminalThemeBrowser<Store: NHThemeStore>: View {
    @ObservedObject private var store: Store
    private let profile: TerminalProfile
    private let tracking: Bool
    private let use: ((String) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var favoritesOnly = false
    @State private var selection: String?
    @State private var problem = ""
    @State private var available = [String]()
    @State private var configuring = false
    @State private var proposal: ThemeLink?
    @State private var refresh: Task<Void, Never>?
    @State private var status = ""
    @FocusState private var navigating: Bool
    @State private var listFraction: CGFloat = 0.34
    @GestureState private var drag: CGFloat = 0

    public init(
        store: Store, profile: TerminalProfile = TerminalProfile(), tracking: Bool = true,
        use: ((String) -> Void)? = nil
    ) {
        self.store = store
        self.profile = profile
        self.tracking = tracking
        self.use = use
        _selection = State(initialValue: profile.theme)
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            problem = ""
        } catch { problem = error.localizedDescription }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.title = "Import iTerm colors"
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        perform {
            guard url.pathExtension.lowercased() == "itermcolors",
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 1_048_576
            else {
                throw RemoteFailure("Select an .itermcolors file up to 1 MB.")
            }
            let theme = try ShellPalette.parse(
                Data(contentsOf: url), name: url.deletingPathExtension().lastPathComponent)
            try store.install(theme)
            query = ""
            favoritesOnly = false
            selection = theme.id
        }
    }

    private func refreshCatalog() {
        guard let source = store.catalog?.source, refresh == nil else { return }
        status = ""
        problem = ""
        refresh = Task {
            defer { refresh = nil }
            do {
                let result = try await ThemeCollection.connect(source.repository)
                let catalog = try result.catalog(source.folder)
                try Task.checkCancellation()
                let updates = try store.configure(catalog, replacing: source, refresh: true)
                status = "Refreshed · \(updates) updated · \(catalog.skipped) skipped"
            } catch { if !Task.isCancelled { problem = error.localizedDescription } }
        }
    }

    private var names: [String] {
        let installed = store.themes.map(\.id)
        let ids = Set(installed)
        let all = installed + available.filter { !ids.contains($0) }
        let stars = store.favorites
        return all.filter {
            (!favoritesOnly || stars.contains($0)) && (query.isEmpty || $0.localizedCaseInsensitiveContains(query))
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            TextField("Search color themes", text: $query).textFieldStyle(.roundedBorder)
                .onSubmit { navigating = true }
            Toggle(isOn: $favoritesOnly) {
                Label("Favorites", systemImage: favoritesOnly ? "star.fill" : "star")
            }.toggleStyle(.button).help("Show favorite themes")
            Button(action: importFile) {
                Label("Import…", systemImage: "square.and.arrow.down")
            }.help("Import .itermcolors…")
            if use == nil {
                Button(store.catalog == nil ? "Add repository…" : "Repository…", systemImage: "shippingbox") {
                    configuring = true
                }.disabled(refresh != nil).help("Configure theme repository")
                    #if DEBUG
                        .background(NHActionMarker(identifier: "theme-repository"))
                    #endif
                if refresh != nil {
                    Button("Cancel refresh", systemImage: "xmark.circle") { refresh?.cancel() }
                        .labelStyle(.iconOnly).help("Cancel refresh")
                } else {
                    Button("Refresh", systemImage: "arrow.clockwise", action: refreshCatalog)
                        .labelStyle(.iconOnly).disabled(store.catalog == nil)
                        .help("Refresh collection and update installed themes")
                }
            }
        }
    }

    private func themeList(_ names: [String], installed: [String: ShellPalette], showColors: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollViewReader { scroll in
                // Keep row identities stable as filtering moves a selected
                // scheme. AppKit can reenter its delegate when moving rows.
                let row = Binding<Int?>(
                    get: {
                        selection.flatMap { names.firstIndex(of: $0) }
                    },
                    set: { index in
                        if let index, names.indices.contains(index) { selection = names[index] }
                    })
                List(names.indices, id: \.self, selection: row) { index in
                    let name = names[index]
                    HStack(spacing: 7) {
                        let favorite = store.favorites.contains(name)
                        Button {
                            perform { try store.favorite(name) }
                        } label: {
                            Image(systemName: favorite ? "star.fill" : "star")
                                .foregroundStyle(favorite ? Color.yellow : Color.secondary)
                        }.buttonStyle(.plain).help(favorite ? "Remove favorite" : "Add favorite")
                            .accessibilityLabel((favorite ? "Unfavorite " : "Favorite ") + name)
                        Text(name).lineLimit(1).truncationMode(.tail).help(name)
                        Spacer(minLength: 0)
                        if showColors, let palette = installed[name] ?? store.catalog?.entries[name]?.palette {
                            HStack(spacing: 2) {
                                let colors =
                                    [palette.background, palette.foreground]
                                    + Array(palette.ansi.dropFirst().prefix(2))
                                ForEach(colors.indices, id: \.self) { index in
                                    Circle().fill(Color(nsColor: ShellPalette.color(colors[index]))).frame(
                                        width: 8, height: 8)
                                }
                            }.accessibilityHidden(true)
                        }
                        if installed[name] != nil {
                            Image(systemName: "checkmark").font(.caption.bold()).accessibilityLabel("Installed")
                        }
                    }
                    .frame(minHeight: 22)
                    .contentShape(Rectangle())
                    .tag(index)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .focused($navigating)
                .overlay {
                    if names.isEmpty {
                        Text("No matching themes")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                }
                .onChange(of: names, initial: true) { _, visible in
                    if !visible.contains(selection ?? "") { selection = visible.first }
                    if let selection, let index = visible.firstIndex(of: selection), index > 0 {
                        DispatchQueue.main.async { scroll.scrollTo(index) }
                    }
                }
            }
            HStack {
                Text("\(names.count) themes").monospacedDigit()
                Spacer(minLength: 4)
                if let source = store.catalog?.source, let url = URL(string: source.repository) {
                    Link(source.folder.isEmpty ? "Root" : source.folder, destination: url)
                        .lineLimit(1).truncationMode(.middle).help(source.repository)
                }
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
        }
        .padding(.trailing, 8)
    }

    @ViewBuilder private func action(_ sample: ShellPalette, installed: Bool) -> some View {
        if let use {
            Button(installed ? "Use Theme" : "Install & Use") {
                perform {
                    if !installed { try store.install(sample, from: store.catalog?.source) }
                    use(sample.id)
                }
            }.buttonStyle(.borderedProminent)
                #if DEBUG
                    .background(NHActionMarker(identifier: "use-terminal-theme"))
                #endif
        } else if installed {
            Menu("Apply to profile…") {
                ForEach(store.profiles) { profile in
                    Button(profile.name) {
                        perform {
                            try store.applyTheme(sample.id, to: profile)
                        }
                    }
                }
            }.fixedSize()
        } else {
            Button("Install theme") { perform { try store.install(sample, from: store.catalog?.source) } }
                .buttonStyle(.borderedProminent)
        }
    }

    private var cancelButton: some View {
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            #if DEBUG
                .background(NHActionMarker(identifier: "cancel-terminal-theme"))
            #endif
    }

    private func detail(_ name: String, installed: ShellPalette?, compact: Bool) -> some View {
        let sample = installed ?? store.catalog?.entries[name]?.palette
        return VStack(alignment: .leading, spacing: compact ? 6 : 12) {
            HStack(spacing: 8) {
                Text(name).font(.headline).lineLimit(1).help(name)
                Spacer(minLength: 0)
                if installed != nil { Text("Installed").font(.caption).foregroundStyle(.secondary) }
            }
            if let sample {
                NHTerminalThemeSample(
                    style: PaneStyle(profile: profile, palette: sample), tracking: tracking,
                    project: store.themePreviewProject
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 3) {
                    ForEach(sample.ansi.indices, id: \.self) { index in
                        let color = sample.ansi[index]
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color(nsColor: ShellPalette.color(color)))
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.secondary.opacity(0.28)))
                            .padding(.leading, index == 8 ? 5 : 0)
                            .help(String(format: "ANSI %d · #%06X", index, color))
                    }
                }.frame(height: compact ? 12 : 20)
                    .accessibilityElement(children: .ignore).accessibilityLabel("Normal and bright ANSI colors")
            }
            if use == nil, let installed, let link = store.themeLibrary.linkCandidate(for: installed) {
                Button("Link to repository…") { proposal = link }
                    .disabled(refresh != nil)
                    #if DEBUG
                        .background(NHActionMarker(identifier: "link-theme"))
                    #endif
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            HStack {
                Spacer(minLength: 0)
                if use != nil { cancelButton }
                if let sample { action(sample, installed: installed != nil) }
            }
        }
        .padding(.leading, 14)
    }

    private func listWidth(_ width: CGFloat, delta: CGFloat) -> CGFloat {
        let minimum = min(150, width * 0.36)
        let maximum = max(minimum, min(width * 0.55, width - 215))
        return min(maximum, max(minimum, width * listFraction + delta))
    }

    private func divider(_ width: CGFloat) -> some View {
        Divider().overlay {
            Color.clear.frame(width: 10).contentShape(Rectangle())
                .onHover { if $0 { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
                .gesture(
                    DragGesture(coordinateSpace: .global)
                        .updating($drag) { value, state, _ in state = value.translation.width }
                        .onEnded { listFraction = listWidth(width, delta: $0.translation.width) / max(1, width) }
                )
                .accessibilityLabel("Theme list width")
                .accessibilityAdjustableAction { direction in
                    listFraction = listWidth(width, delta: direction == .increment ? 16 : -16) / max(1, width)
                }
        }
    }

    public var body: some View {
        let visible = names
        let installed = Dictionary(store.themes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        GeometryReader { area in
            let width = area.size.width
            VStack(alignment: .leading, spacing: 10) {
                if width < 560 { toolbar.labelStyle(.iconOnly) } else { toolbar }
                if !problem.isEmpty {
                    Text(problem).font(.caption).foregroundStyle(.red)
                } else if refresh != nil {
                    Text("Refreshing themes…").font(.caption)
                } else if !status.isEmpty {
                    Text(status).font(.caption).foregroundStyle(.secondary)
                } else if use == nil && store.catalog == nil {
                    Text("Add a public Git repository or import a local .itermcolors file.").font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 0) {
                    let sidebar = listWidth(width, delta: drag)
                    themeList(visible, installed: installed, showColors: sidebar >= 216)
                        .frame(width: sidebar)
                    divider(width)
                    Group {
                        if let selection, visible.contains(selection) {
                            detail(selection, installed: installed[selection], compact: area.size.height < 360)
                        } else {
                            VStack {
                                Spacer()
                                if use != nil { cancelButton }
                            }
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }.frame(width: width, height: area.size.height, alignment: .topLeading)
        }
        .onChange(of: selection) { problem = "" }
        .sheet(isPresented: $configuring) {
            ThemeRepositorySettings(store: store).modifier(ThemeSheetStyle())
        }
        .sheet(item: $proposal) { link in
            VStack(alignment: .leading, spacing: 12) {
                Text("Link " + link.id + " to repository?").font(.headline).lineLimit(1)
                Text(link.source.repository).lineLimit(1).truncationMode(.middle).help(link.source.repository)
                Text(link.entry.path).lineLimit(1).truncationMode(.middle).help(link.entry.path).foregroundStyle(.secondary)
                Text(
                    "These colors will replace the installed palette in every profile and terminal using it. Refresh will follow this file."
                )
                .fixedSize(horizontal: false, vertical: true)
                NHTerminalThemeSample(
                    style: PaneStyle(profile: profile, palette: link.entry.palette),
                    tracking: tracking, project: store.themePreviewProject)
                HStack {
                    Spacer()
                    Button("Cancel") { proposal = nil }.keyboardShortcut(.cancelAction)
                        #if DEBUG
                            .background(NHActionMarker(identifier: "cancel-theme-link"))
                        #endif
                    Button("Link and update") {
                        perform { try store.linkTheme(link) }
                        proposal = nil
                    }.buttonStyle(.borderedProminent)
                        #if DEBUG
                            .background(NHActionMarker(identifier: "confirm-theme-link"))
                        #endif
                }
            }.padding(20).frame(width: 500, height: 450).modifier(ThemeSheetStyle())
        }
        .onChange(of: configuring) {
            if configuring {
                status = ""
                problem = ""
            }
        }
        .onDisappear { refresh?.cancel() }
        // Mount the installed rows before inserting a large local catalog.
        .task(id: store.catalog?.source) { available = store.catalog?.entries.keys.sorted() ?? [] }
    }
}
