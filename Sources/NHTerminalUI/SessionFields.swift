import NHUI
import SwiftUI
import TerminalKit

public enum NHTerminalValidation {
    public static func startup(_ value: String?) throws -> String? {
        guard let command = value else { return nil }
        guard !command.utf8.contains(0), !command.contains(where: { $0.isNewline }),
            command.utf8.count <= 8192
        else {
            throw RemoteFailure("Enter a single command line of up to 8192 UTF-8 bytes.")
        }
        return command.trimmingCharacters(in: .whitespaces).isEmpty ? nil : command
    }
}

/// Plain SSH destinations have no capability to enumerate files or shells.
public struct NHSessionHost: Identifiable {
    public let id: String
    public let destination: String
    fileprivate let helper: RemoteHost?

    public init(id: String, destination: String) {
        self.id = id
        self.destination = destination
        helper = nil
    }
    public init(helper: RemoteHost) {
        id = helper.id
        destination = helper.destination
        self.helper = helper
    }
}

public struct NHTerminalSessionFields: View {
    @Binding var name: String
    @Binding var hostID: String?
    @Binding var folder: String
    @Binding var shell: String
    @Binding var startupCommand: String?
    let prompt: String
    let hosts: [NHSessionHost]
    let creating: Bool
    let locked: Bool
    let savedFolder: String?
    let nameFocused: FocusState<Bool>.Binding
    let browse: () -> Void
    @State private var remoteShells = [String]()
    private var selectedHost: NHSessionHost? { hosts.first { $0.id == hostID } }

    public init(
        name: Binding<String>, prompt: String, hosts: [NHSessionHost], hostID: Binding<String?>,
        folder: Binding<String>, shell: Binding<String>, startupCommand: Binding<String?>,
        creating: Bool, locked: Bool = false, savedFolder: String? = nil,
        nameFocused: FocusState<Bool>.Binding, browse: @escaping () -> Void
    ) {
        _name = name
        self.prompt = prompt
        self.hosts = hosts
        _hostID = hostID
        _folder = folder
        _shell = shell
        _startupCommand = startupCommand
        self.creating = creating
        self.locked = locked
        self.savedFolder = savedFolder
        self.nameFocused = nameFocused
        self.browse = browse
    }

    private var shells: [String] {
        ((try? String(contentsOfFile: "/etc/shells", encoding: .utf8)) ?? "").components(
            separatedBy: "\n"
        )
        .filter { $0.hasPrefix("/") && FileManager.default.isExecutableFile(atPath: $0) }
    }

    public var body: some View {
        Group {
            Text("Shell session").font(.headline)
            NHSetupFormRow(title: "Name", labelWidth: 126) {
                TextField("Name", text: $name, prompt: Text(prompt)).textFieldStyle(.roundedBorder)
                    .frame(height: 27).focused(nameFocused)
            }
            NHSetupFormRow(title: "Host", labelWidth: 126) {
                Picker("Host", selection: $hostID) {
                    Text("This Mac").tag(String?.none)
                    ForEach(hosts) { host in
                        Text("SSH · " + host.destination).tag(Optional(host.id))
                    }
                    if let id = hostID, selectedHost == nil { Text("Unavailable SSH host").tag(Optional(id)) }
                }.labelsHidden().frame(maxWidth: 240, alignment: .leading).frame(height: 27).disabled(
                    !creating || locked
                ).onChange(of: hostID) { _, host in
                    folder = host == nil ? NSHomeDirectory() : "~"
                    shell = ""
                }
            }
            NHSetupFormRow(title: "Directory", labelWidth: 126) {
                if locked {
                    Image(systemName: "lock.fill").foregroundStyle(.secondary)
                    Text(savedFolder ?? folder).lineLimit(1).truncationMode(.middle)
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).help(
                            savedFolder ?? folder)
                } else {
                    TextField("Starting directory", text: $folder).textFieldStyle(.roundedBorder).frame(
                        height: 27)
                }
                if hostID == nil || selectedHost?.helper != nil {
                    Button("Browse…", action: browse).disabled(locked)
                }
            }
            if hostID != nil && selectedHost?.helper == nil {
                Text("Direct SSH · Enter ~ for the login directory or an absolute remote path.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if locked {
                Text("Unlink this terminal from all projects to change its starting directory.")
                    .font(.caption).foregroundStyle(.secondary)
                if let savedFolder, savedFolder != folder {
                    Button("Restore saved directory") { folder = savedFolder }
                }
            }
            NHSetupFormRow(title: "Shell", labelWidth: 126) {
                Picker("Shell", selection: $shell) {
                    Text("Default shell").tag("")
                    ForEach(hostID == nil ? shells : remoteShells, id: \.self) { Text($0).tag($0) }
                    if !shell.isEmpty && !(hostID == nil ? shells : remoteShells).contains(shell) {
                        Text(shell).tag(shell)
                    }
                }.labelsHidden().frame(maxWidth: 240, alignment: .leading).frame(height: 27).task(
                    id: hostID
                ) {
                    remoteShells = []
                    guard let host = selectedHost?.helper else { return }
                    let paths = await Task.detached {
                        guard let process = try? host.command("shells " + host.id),
                            let result = try? HelperProcess.execute(process, nil, label: "List available shells"),
                            let paths = try? JSONDecoder().decode([String].self, from: Data(result.utf8))
                        else { return [String]() }
                        return paths
                    }.value
                    if !Task.isCancelled { remoteShells = paths }
                }
            }
            NHSetupFormRow(title: "Startup command", labelWidth: 126) {
                TextField(
                    "Startup command",
                    text: Binding(
                        get: { startupCommand ?? "" },
                        set: { startupCommand = $0.isEmpty ? nil : $0 }
                    ), prompt: Text("Optional, e.g. ssh iana")
                ).textFieldStyle(.roundedBorder)
            }
            Text("Runs each time this terminal starts. The pane closes when the command exits.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

public struct NHTerminalDefaults: View {
    @Binding var tracking: Bool
    @Binding var notifications: Bool
    @Binding var blocks: Bool

    public init(tracking: Binding<Bool>, notifications: Binding<Bool>, blocks: Binding<Bool>) {
        _tracking = tracking
        _notifications = notifications
        _blocks = blocks
    }

    public var body: some View {
        Group {
            Toggle("Track commands and working directory", isOn: $tracking)
            Toggle("Notify when background commands finish", isOn: $notifications).disabled(!tracking)
            Toggle("Show command blocks", isOn: $blocks)
            Text("Command blocks require shell integration. Profiles can override this setting.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

public struct NHTerminalIntegrationFields: View {
    @Binding var tracking: Bool?
    @Binding var notifications: Bool?
    public init(tracking: Binding<Bool?>, notifications: Binding<Bool?>) {
        _tracking = tracking
        _notifications = notifications
    }
    public var body: some View {
        Group {
            Text("Shell integration").font(.headline)
            Toggle(
                "Track commands and working directory",
                isOn: Binding(get: { tracking != false }, set: { tracking = $0 }))
            Toggle(
                "Notify when background commands finish",
                isOn: Binding(get: { notifications != false }, set: { notifications = $0 })
            )
            .disabled(tracking == false)
            Text("For commands running longer than 10 seconds.").font(.caption).foregroundStyle(
                .secondary
            ).padding(
                .leading, 20)
        }
    }
}
