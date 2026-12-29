import Carbon
import NHUI
import NHWindows
import SwiftUI

extension NHFolderPickerModel {
    public func handle(_ event: NSEvent) -> Bool {
        guard active else { return false }
        if creating { return true }
        if missing != nil && event.keyCode == kVK_Escape {
            cancelCreation()
            return true
        }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch (Int(event.keyCode), modifiers) {
        case (kVK_UpArrow, []): move(-1)
        case (kVK_DownArrow, []): move(1)
        case (kVK_Tab, []): complete()
        case (kVK_Return, []), (kVK_ANSI_KeypadEnter, []): enter()
        case (kVK_Return, .command): select()
        case (kVK_UpArrow, .command): parent()
        case (kVK_ANSI_H, [.command, .shift]): navigate("~")
        default: return false
        }
        return true
    }
}

public struct NHFolderPicker: View {
    public init(picker: NHFolderPickerModel, palette: NHPalette) {
        self.picker = picker
        self.palette = palette
    }
    @ObservedObject var picker: NHFolderPickerModel
    private var destination: String? { picker.destination }
    public let palette: NHPalette
    @FocusState private var editing: Bool

    public var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Select Folder").font(.headline)
                Spacer()
                Label(
                    destination.map { "SSH · " + $0 } ?? "This Mac",
                    systemImage: destination == nil ? "desktopcomputer" : "network"
                )
                .lineLimit(1).foregroundStyle(.secondary)
            }.allowsHitTesting(false).nhDragBar(inset: 24).padding([.top, .horizontal], -24)
            HStack {
                Button {
                    picker.parent()
                } label: {
                    Image(systemName: "arrow.up")
                }
                .help("Parent folder (⌘↑)")
                Button {
                    picker.navigate("~")
                } label: {
                    Image(systemName: "house")
                }
                .help("Home (⇧⌘H)")
                TextField("Folder path", text: Binding(get: { picker.path }, set: picker.edit))
                    .font(.system(.body, design: .monospaced))
                    .focused($editing).help("Tab completes a folder. Return opens it.")
            }.controlSize(.large)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 1) {
                        if let missing = picker.missing {
                            VStack(spacing: 10) {
                                Label(
                                    missing.components.count == 1
                                        ? "Create missing folder?" : "Create missing folders?",
                                    systemImage: "folder.badge.plus"
                                )
                                .font(.headline)
                                Text(destination.map { "SSH · " + $0 } ?? "This Mac")
                                Text(verbatim: missing.path)
                                    .font(.system(.body, design: .monospaced)).textSelection(.enabled)
                                Text("Folders to create: " + missing.components.joined(separator: " / "))
                                    .foregroundStyle(.secondary)
                            }.padding()
                        } else if let error = picker.error {
                            Text(error).foregroundStyle(.red).textSelection(.enabled)
                            Button("Retry") { picker.refresh() }
                        } else if picker.busy {
                            ProgressView().controlSize(.small).padding()
                        } else {
                            if picker.path != "/" {
                                row("..", icon: "arrow.turn.up.left") { picker.parent() }
                            }
                            ForEach(picker.names, id: \.self) { name in
                                row(name, icon: "folder.fill") { picker.openChild(name) }.id(name)
                            }
                            if picker.names.isEmpty {
                                Text("No matching folders").foregroundStyle(.secondary).padding()
                            }
                        }
                    }.padding(6)
                }
                .background(palette.field, in: RoundedRectangle(cornerRadius: 10))
                .onChange(of: picker.highlighted) {
                    if let name = picker.highlighted { proxy.scrollTo(name) }
                }
                .onChange(of: picker.path) { editing = true }
            }
            HStack(spacing: 12) {
                Toggle("Show hidden folders", isOn: $picker.showHidden)
                Spacer()
                if picker.missing != nil {
                    Button("Cancel") {
                        picker.cancelCreation()
                        editing = true
                    }
                    Button("Create Folder") { picker.create() }.buttonStyle(.borderedProminent)
                } else {
                    Button("Cancel") { picker.dismiss() }
                    Button("Select Folder") { picker.select() }
                        .buttonStyle(.borderedProminent)
                        .disabled(picker.busy || picker.path.isEmpty || picker.error != nil)
                        .help("Select \(picker.candidate) (⌘Return)")
                }
            }.controlSize(.large)
        }
        .disabled(picker.creating)
        .padding(24)
        .onAppear { editing = true }
    }

    private func row(_ name: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: icon).foregroundStyle(palette.accent).frame(width: 20)
                Text(name).lineLimit(1).truncationMode(.middle)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8).frame(height: 28)
            .background(
                picker.highlighted == name ? palette.accent.opacity(0.24) : .clear,
                in: RoundedRectangle(cornerRadius: 6)
            )
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
