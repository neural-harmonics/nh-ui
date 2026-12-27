import Combine
import Foundation
import TerminalKit

public struct NHFolderListing: Decodable {
    public init(path: String, names: [String], missing: [String]? = nil) {
        self.path = path
        self.names = names
        self.missing = missing
    }
    public let path: String
    public let names: [String]

    public var missing: [String]? = nil

    public func matching(_ prefix: String, showHidden: Bool) async throws -> [String] {
        let query = prefix.lowercased()
        return try names.filter {
            try Task.checkCancellation()
            return (showHidden || !$0.hasPrefix(".")) && $0.lowercased().hasPrefix(query)
        }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

public struct NHMissingFolder: LocalizedError {
    public init(path: String, components: [String]) {
        self.path = path
        self.components = components
    }
    public let path: String
    public let components: [String]
    public var errorDescription: String? { "Folder not found." }
}

public protocol NHFolderBrowser {
    var destination: String? { get }
    func create(_ folder: NHMissingFolder) async throws -> String
    func list(_ path: String) async throws -> NHFolderListing
    func validate(_ path: String) async throws -> String
}

public struct NHLocalFolderBrowser: NHFolderBrowser {
    public init() {}
    public let destination: String? = nil

    public func validate(_ path: String) throws -> String {
        let expanded = (path as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/"), !expanded.utf8.contains(0) else {
            throw RemoteFailure("Enter an absolute path or ~/ for home.")
        }
        var parts = expanded.split(separator: "/")
        var parent = "/" + parts.joined(separator: "/")
        let target = parent
        var missing = [String]()
        var info = stat()
        while lstat(parent, &info) != 0 {
            let code = errno
            guard code == ENOENT, let name = parts.popLast() else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
            }
            guard name != ".", name != ".." else { throw RemoteFailure("Enter a path without . or ..") }
            missing.insert(String(name), at: 0)
            parent = "/" + parts.joined(separator: "/")
        }
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: parent, isDirectory: &directory),
            directory.boolValue, FileManager.default.isExecutableFile(atPath: parent)
        else { throw RemoteFailure("Folder unavailable. Check the path and permissions.") }
        if !missing.isEmpty { throw NHMissingFolder(path: target, components: missing) }
        return target
    }

    public func create(_ folder: NHMissingFolder) async throws -> String {
        do { return try validate(folder.path) } catch let current as NHMissingFolder {
            guard current.components == folder.components else {
                throw RemoteFailure("The parent folder changed. Check the path and retry.")
            }
            var parent = String(folder.path.dropLast(folder.components.joined(separator: "/").count))
            for name in folder.components {
                try Task.checkCancellation()
                parent += name
                try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: false)
                parent += "/"
            }
        }
        return try validate(folder.path)
    }

    public func list(_ path: String) async throws -> NHFolderListing {
        let folder = try validate(path)
        let files = FileManager.default
        let names = try files.contentsOfDirectory(atPath: folder).filter { name in
            try Task.checkCancellation()
            var directory: ObjCBool = false
            return files.fileExists(
                atPath: (folder as NSString).appendingPathComponent(name),
                isDirectory: &directory) && directory.boolValue
        }
        return NHFolderListing(path: folder, names: names)
    }
}

public struct NHSSHFolderBrowser: NHFolderBrowser {
    public init(host: RemoteHost) { self.host = host }
    public let host: RemoteHost
    public var destination: String? { host.destination }

    public func create(_ folder: NHMissingFolder) async throws -> String {
        try await request(folder.path, action: "create-folder", confirmed: folder.components).path
    }

    private func request(_ path: String, action: String, confirmed: [String]? = nil) async throws -> NHFolderListing {
        let process = try host.command(action + " " + host.id)
        return try await withTaskCancellationHandler {
            var input = try JSONEncoder().encode(path)
            if let confirmed {
                input.append(10)
                input.append(try JSONEncoder().encode(confirmed))
            }
            let json = try HelperProcess.execute(process, input, label: "SSH command")
            let result = try JSONDecoder().decode(NHFolderListing.self, from: Data(json.utf8))
            guard result.path.hasPrefix("/") else { throw RemoteFailure("Invalid SSH folder response.") }
            if let missing = result.missing, !missing.isEmpty {
                throw NHMissingFolder(path: result.path, components: missing)
            }
            return result
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }

    public func list(_ path: String) async throws -> NHFolderListing {
        try await request(path, action: "folders")
    }

    public func validate(_ path: String) async throws -> String {
        let legacy = host.version.compare("1.8.0", options: .numeric) == .orderedAscending
        return try await request(path, action: legacy ? "validate-folder" : "check-folder").path
    }
}

@MainActor
public final class NHFolderPickerModel: ObservableObject {
    public init() {}
    @Published public private(set) var path = ""
    @Published public private(set) var names: [String] = []
    @Published public private(set) var highlighted: String?
    @Published public private(set) var busy = false
    @Published public private(set) var error: String?
    @Published public var showHidden = false { didSet { refresh() } }
    @Published public private(set) var missing: NHMissingFolder?
    @Published public private(set) var creating = false
    public var destination: String? { browser?.destination }
    private var browser: (any NHFolderBrowser)?
    private var work: Task<Void, Never>?
    private var cache: [String: (date: Date, listing: NHFolderListing)] = [:]
    private var directory = ""
    private var pendingCompletion = false
    private var completion: ((String?) -> Void)?
    public var active: Bool { browser != nil }
    public var candidate: String {
        if let highlighted { return directory + highlighted }
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    public func open(_ browser: any NHFolderBrowser, initial: String, completion: @escaping (String?) -> Void) {
        if active { dismiss() }
        cache.removeAll()
        self.browser = browser
        self.completion = completion
        navigate(initial.isEmpty ? "~" : initial)
    }

    public func dismiss(_ result: String? = nil) {
        work?.cancel()
        work = nil
        missing = nil
        creating = false
        browser = nil
        cache.removeAll()
        directory = ""
        busy = false
        path = ""
        let finish = completion
        completion = nil
        finish?(result)
    }

    public func navigate(_ folder: String) {
        guard active, !creating else { return }
        path = folder.hasSuffix("/") ? folder : folder + "/"
        refresh()
    }

    public func parent() {
        let folder = error == nil && !directory.isEmpty ? directory : path
        guard folder.hasPrefix("/") || folder.hasPrefix("~/") else { return }
        navigate((folder as NSString).deletingLastPathComponent)
    }

    public func edit(_ text: String) {
        guard active, !creating, text != path else { return }
        path = text
        refresh(debounce: true)
    }

    public func move(_ delta: Int) {
        guard !names.isEmpty else { return }
        let index = highlighted.flatMap { names.firstIndex(of: $0) } ?? (delta > 0 ? -1 : names.count)
        highlighted = names[min(max(0, index + delta), names.count - 1)]
    }

    public func openChild(_ name: String) { navigate(directory + name) }

    public func complete() {
        if busy {
            pendingCompletion = true
            return
        }
        if let name = highlighted ?? names.first { navigate(directory + name) }
    }

    public func enter() {
        if highlighted != nil || (!path.hasSuffix("/") && !names.isEmpty) {
            complete()
        } else if !path.isEmpty {
            navigate(path)
        }
    }

    public func cancelCreation() {
        missing = nil
        error = nil
    }

    public func create() {
        guard let browser, let missing, !busy else { return }
        creating = true
        self.missing = nil
        error = nil
        work?.cancel()
        busy = true
        work = Task {
            do {
                let result = try await browser.create(missing)
                try Task.checkCancellation()
                dismiss(result)
            } catch { failed(error) }
        }
    }

    public func select() {
        guard let browser, !creating, error == nil, !path.isEmpty else { return }
        let selection = candidate
        work?.cancel()
        busy = true
        error = nil
        work = Task {
            do {
                let result = try await browser.validate(selection)
                guard !Task.isCancelled else { return }
                dismiss(result)
            } catch { failed(error) }
        }
    }

    private func failed(_ failure: Error) {
        guard !Task.isCancelled else { return }
        busy = false
        cache.removeAll()
        creating = false
        missing = failure as? NHMissingFolder
        error = failure.localizedDescription
    }

    public func refresh(debounce: Bool = false) {
        guard let browser, !creating else { return }
        work?.cancel()
        busy = true
        error = nil
        missing = nil
        names = []
        highlighted = nil
        pendingCompletion = false
        directory = ""
        let input = path
        work = Task {
            do {
                if debounce { try await Task.sleep(for: .milliseconds(140)) }
                try Task.checkCancellation()
                guard input.hasPrefix("/") || input.hasPrefix("~/") || input == "~" else {
                    throw RemoteFailure("Enter an absolute path or ~/ for home.")
                }
                let split = input.lastIndex(of: "/").map { input.index(after: $0) } ?? input.endIndex
                let base = String(input[..<split])
                let prefix = String(input[split...])
                let listing: NHFolderListing
                if let cached = cache[base], Date().timeIntervalSince(cached.date) < 10 {
                    listing = cached.listing
                } else {
                    do { listing = try await browser.list(base) } catch is NHMissingFolder where !prefix.isEmpty {
                        try Task.checkCancellation()
                        _ = try await browser.validate(input)
                        listing = try await browser.list(base)
                    }
                    try Task.checkCancellation()
                    if cache.count >= 16 { cache.removeAll() }
                    cache[base] = (Date(), listing)
                }
                let matches = try await listing.matching(prefix, showHidden: showHidden)
                try Task.checkCancellation()
                directory = listing.path.hasSuffix("/") ? listing.path : listing.path + "/"
                if !debounce { path = directory + prefix }
                names = matches
                busy = false
                if pendingCompletion { complete() }
            } catch { failed(error) }
        }
    }
}
