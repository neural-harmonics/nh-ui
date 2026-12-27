import Foundation
import TerminalKit

public struct ThemeSource: Codable, Equatable {
    public init(repository: String, folder: String, revision: String) {
        self.repository = repository
        self.folder = folder
        self.revision = revision
    }

    public let repository: String
    public let folder: String
    public let revision: String
}

public struct ThemeOrigin: Codable, Equatable {
    public init(repository: String, path: String) {
        self.repository = repository
        self.path = path
    }

    public let repository: String
    public let path: String
}

public struct ThemeCatalog: Codable, Equatable {
    public init(source: ThemeSource, entries: [String: Entry], skipped: Int) {
        self.source = source
        self.entries = entries
        self.skipped = skipped
    }

    public struct Entry: Codable, Equatable {
        public init(path: String, palette: ShellPalette) {
            self.path = path
            self.palette = palette
        }

        public let path: String
        public let palette: ShellPalette
    }
    public let source: ThemeSource
    public let entries: [String: Entry]
    public let skipped: Int
}

/// A connection is a draft. Only the chosen folder is persisted.
public struct ThemeCollection {
    public let repository: String
    public let revision: String
    private var files = [String: [String: ThemeCatalog.Entry]]()
    private var skipped = [String: Int]()
    public var folders: [String] { files.keys.sorted() }
    public func count(_ folder: String) -> Int { files[folder]?.count ?? 0 }
    public func catalog(_ folder: String) throws -> ThemeCatalog {
        guard let entries = files[folder], !entries.isEmpty else {
            throw RemoteFailure(
                "No valid .itermcolors files in this folder. Reconnect and choose another folder.")
        }
        return ThemeCatalog(
            source: ThemeSource(repository: repository, folder: folder, revision: revision),
            entries: entries, skipped: skipped[folder] ?? 0)
    }

    public static func address(_ input: String) throws -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URLComponents(string: trimmed), url.scheme?.lowercased() == "https",
            let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
            url.query == nil, url.fragment == nil, url.path.count > 1,
            !trimmed.contains("\\"),
            !trimmed.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else {
            throw RemoteFailure(
                "Enter a public HTTPS Git repository URL without credentials, query or fragment.")
        }
        return trimmed
    }

    public static func connect(_ input: String) async throws -> Self {
        let repository = try address(input)
        return try await download(repository, remote: repository, transport: "https")
    }

    #if DEBUG
        public static func fixture(_ local: URL, repository: String) async throws -> Self {
            try await download(repository, remote: local.absoluteString, transport: "file")
        }
    #endif

    private static func download(_ repository: String, remote: String, transport: String) async throws
        -> Self
    {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: work) }
        let git = ThemeGit(work: work, transport: transport)
        // Let Git resolve the default branch. No checkout, submodules, filters or hooks.
        _ = try await git.run([
            "clone", "--bare", "--depth=1", "--no-tags", "--filter=blob:none", "--", remote, "repo",
        ])
        let head = try await git.run(["-C", "repo", "rev-parse", "HEAD"])
        var result = Self(
            repository: repository,
            revision: String(decoding: head, as: UTF8.self).trimmingCharacters(in: .newlines))
        let tree = try await git.run(["-C", "repo", "ls-tree", "-rz", "HEAD"])
        var candidates = [(id: String, folder: String, path: String, name: String)]()
        for line in tree.split(separator: 0) {
            guard let tab = line.firstIndex(of: 9),
                let path = String(data: line[(tab + 1)...], encoding: .utf8),
                path.lowercased().hasSuffix(".itermcolors")
            else { continue }
            let fields = String(decoding: line[..<tab], as: UTF8.self).split(separator: " ")
            guard fields.count == 3, fields[0] == "100644" || fields[0] == "100755", fields[1] == "blob"
            else { continue }
            let folder = path.lastIndex(of: "/").map { String(path[..<$0]) } ?? ""
            let name = String((path as NSString).lastPathComponent.dropLast(".itermcolors".count))
            candidates.append((String(fields[2]), folder, path, name))
        }
        guard !candidates.isEmpty else {
            throw RemoteFailure("No .itermcolors files found on the default branch.")
        }
        guard candidates.count <= 10000 else {
            throw RemoteFailure("This repository contains more than 10,000 theme files.")
        }
        // Batch object requests so a large collection needs no per-theme network trips.
        let ids = Array(Set(candidates.map(\.id))).sorted()
        let input = ids.joined(separator: "\n") + "\n"
        let objects = try await git.run([
            "-C", "repo", "rev-list", "--objects", "--missing=print", "HEAD",
        ])
        let missing = Set(
            String(decoding: objects, as: UTF8.self).split(separator: "\n")
                .filter { $0.first == "?" }.map { String($0.dropFirst()) })
        let requested = ids.filter { missing.contains($0) }
        if !requested.isEmpty {
            _ = try await git.run(
                [
                    "-C", "repo", "fetch", "--refetch", "--quiet", "--no-tags", "--no-write-fetch-head",
                    "--stdin", "origin",
                ],
                input: requested.joined(separator: "\n") + "\n")
        }
        let sizes = try await git.run(["-C", "repo", "cat-file", "--batch-check"], input: input)
        var accepted = [String]()
        var total = 0
        for line in String(decoding: sizes, as: UTF8.self).split(separator: "\n") {
            let fields = line.split(separator: " ")
            guard fields.count == 3, fields[1] == "blob", let size = Int(fields[2]), size <= 1_048_576
            else { continue }
            total += size
            accepted.append(String(fields[0]))
        }
        guard total <= 64 * 1024 * 1024 else {
            throw RemoteFailure("The combined theme files exceed 64 MB.")
        }
        let data = try await git.run(
            ["-C", "repo", "cat-file", "--batch"], input: accepted.joined(separator: "\n") + "\n")
        var offset = 0
        var blobs = [String: Data]()
        for id in accepted {
            guard offset < data.count, let end = data[offset...].firstIndex(of: 10),
                let size = Int(
                    String(decoding: data[offset..<end], as: UTF8.self).split(separator: " ").last ?? ""),
                size >= 0, size < data.count - end
            else { throw RemoteFailure("Incomplete Git theme download.") }
            blobs[id] = data[(end + 1)..<(end + 1 + size)]
            offset = end + size + 2
        }
        for file in candidates {
            try Task.checkCancellation()
            guard let bytes = blobs[file.id],
                let palette = try? ShellPalette.parse(bytes, name: file.name),
                result.files[file.folder]?[file.name] == nil
            else {
                result.skipped[file.folder, default: 0] += 1
                continue
            }
            result.files[file.folder, default: [:]][file.name] = ThemeCatalog.Entry(
                path: file.path, palette: palette)
        }
        guard !result.files.isEmpty else {
            throw RemoteFailure("No valid .itermcolors files found. Each file must be at most 1 MB.")
        }
        return result
    }
}

/// Isolate Git from user credentials, repository rewrites and working directories.
/// File-backed standard streams avoid a full pipe blocking either side of a batch.
private struct ThemeGit {
    let work: URL
    let transport: String

    func run(_ arguments: [String], input: String = "") async throws -> Data {
        try Task.checkCancellation()
        let process = Process()
        process.currentDirectoryURL = work
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments =
            ["-c", "core.hooksPath=/dev/null", "-c", "http.followRedirects=false"] + arguments
        process.environment = [
            "PATH": "/usr/bin:/bin", "HOME": work.path, "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_TERMINAL_PROMPT": "0", "GIT_ALLOW_PROTOCOL": transport,
            "GIT_HTTP_LOW_SPEED_LIMIT": "1", "GIT_HTTP_LOW_SPEED_TIME": "30", "LC_ALL": "C",
        ]
        let source = work.appendingPathComponent("input")
        let destination = work.appendingPathComponent("output")
        try Data(input.utf8).write(to: source)
        try Data().write(to: destination)
        let reader = try FileHandle(forReadingFrom: source)
        let writer = try FileHandle(forWritingTo: destination)
        defer {
            try? reader.close()
            try? writer.close()
        }
        process.standardInput = reader
        process.standardOutput = writer
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch {
            throw RemoteFailure("Git is unavailable. Install the Xcode command line tools and retry.")
        }
        defer { if process.isRunning { process.terminate() } }
        let deadline = Date().addingTimeInterval(90)
        while process.isRunning {
            try await Task.sleep(for: .milliseconds(35))
            if Date() > deadline { throw RemoteFailure("Git timed out. Check the connection and retry.") }
        }
        try Task.checkCancellation()
        guard process.terminationStatus == 0 else {
            throw RemoteFailure(
                "Git could not read the repository. Check the public HTTPS clone URL, connection and Git installation."
            )
        }
        return try Data(contentsOf: destination)
    }
}
