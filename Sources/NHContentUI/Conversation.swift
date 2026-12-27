import NHUI
import SwiftUI

/// The host owns the draft, provider actions, paste policy and keyboard routing.
public struct NHMessageComposer<Editor: View, Attachments: View, Actions: View>: View {
    private let focused: Bool
    private let editor: Editor
    private let attachments: Attachments
    private let actions: Actions
    private var appearance = NHAppearanceSettings()

    public init(
        focused: Bool, @ViewBuilder editor: () -> Editor,
        @ViewBuilder attachments: () -> Attachments, @ViewBuilder actions: () -> Actions
    ) {
        self.focused = focused
        self.editor = editor()
        self.attachments = attachments()
        self.actions = actions()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: NHInterfaceMetrics.composerRadius)
        VStack(alignment: .leading, spacing: 8) {
            editor
            HStack {
                attachments
                actions.buttonStyle(.plain).font(.title2).foregroundStyle(appearance.palette.accent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(NHInterfaceMetrics.inset)
        .background(appearance.palette.surface, in: shape)
        .overlay {
            shape.strokeBorder(focused ? appearance.palette.accent : appearance.palette.rim)
                .allowsHitTesting(false)
        }
    }
}

public struct NHAttachmentButton: View {
    private let name: String
    private let thumbnail: NSImage?
    private let compact: Bool
    private let inspect: () -> Void

    public init(name: String, thumbnail: NSImage?, compact: Bool, inspect: @escaping () -> Void) {
        self.name = name
        self.thumbnail = thumbnail
        self.compact = compact
        self.inspect = inspect
    }

    public var body: some View {
        Button(action: inspect) {
            if let thumbnail {
                Image(nsImage: thumbnail).resizable().scaledToFit().frame(maxWidth: 150, maxHeight: compact ? 30 : 135)
            } else {
                Label(name, systemImage: "doc").lineLimit(1).truncationMode(.middle).frame(maxWidth: 175)
            }
        }.accessibilityLabel("Inspect " + name).help(name)
    }
}

/// Only the host resolves authorized files, SSH paths and image bytes.
public struct NHContentReader<File, Content: View>: View {
    private let name: String
    private let file: File?
    private let failure: String
    private let retry: () -> Void
    private let content: (File) -> Content

    public init(
        name: String, file: File?, failure: String, retry: @escaping () -> Void,
        @ViewBuilder content: @escaping (File) -> Content
    ) {
        self.name = name
        self.file = file
        self.failure = failure
        self.retry = retry
        self.content = content
    }

    public var body: some View {
        VStack(spacing: 0) {
            if let file {
                content(file)
            } else if failure.isEmpty {
                ProgressView("Opening " + name)
            } else {
                ContentUnavailableView(
                    "Unable to open file", systemImage: "doc.badge.ellipsis", description: Text(failure))
                Button("Retry", action: retry).padding()
            }
        }
    }
}

public struct NHReaderFindBar: View {
    @Binding private var query: String
    private let focused: FocusState<Bool>.Binding
    private let found: Bool
    private let next: () -> Void
    private let done: () -> Void

    public init(
        query: Binding<String>, focused: FocusState<Bool>.Binding, found: Bool,
        next: @escaping () -> Void, done: @escaping () -> Void
    ) {
        _query = query
        self.focused = focused
        self.found = found
        self.next = next
        self.done = done
    }

    public var body: some View {
        HStack {
            TextField("Find in file", text: $query).focused(focused).onSubmit(next).onExitCommand(perform: done)
            if !found { Text("No match").foregroundStyle(.secondary) }
            Button("Next", action: next).disabled(query.isEmpty)
            Button("Done", action: done)
        }
    }
}
