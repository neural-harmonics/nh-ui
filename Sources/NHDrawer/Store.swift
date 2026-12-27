import Foundation
import NHDrawerModel

public typealias NHDrawerTab = NHDrawerModel.NHDrawerTab
public typealias NHDrawerTabID = NHDrawerModel.NHDrawerTabID
public typealias NHDrawerTabPlacement = NHDrawerModel.NHDrawerTabPlacement
public typealias NHDrawerResourceID = NHDrawerModel.NHDrawerResourceID
public typealias NHDrawerState = NHDrawerModel.NHDrawerState
public typealias NHDrawerColor = NHDrawerModel.NHDrawerColor
public typealias NHDrawerError = NHDrawerModel.NHDrawerError

/// Stores own the revision and persist only movable tabs.
@MainActor public protocol NHDrawerStore {
    func load() throws -> (tabs: [NHDrawerTab], revision: UUID?)
    func save(_ tabs: [NHDrawerTab], expecting revision: UUID?) throws -> UUID
}

@MainActor public final class NHDrawerFileStore: NHDrawerStore {
    private struct Document: Codable {
        let version: Int
        let revision: UUID
        let tabs: [NHDrawerTab]
    }
    private let url: URL
    public init(url: URL) { self.url = url }

    public func load() throws -> (tabs: [NHDrawerTab], revision: UUID?) {
        do {
            let document = try JSONDecoder().decode(Document.self, from: Data(contentsOf: url))
            guard document.version == 1 else { throw NHDrawerError.invalidData }
            return (document.tabs, document.revision)
        } catch CocoaError.fileReadNoSuchFile { return ([], nil) }
    }

    public func save(_ tabs: [NHDrawerTab], expecting revision: UUID?) throws -> UUID {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let lock = open(url.path + ".lock", O_CREAT | O_RDWR, 0o600)
        guard lock >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0, try load().revision == revision else {
            throw NHDrawerError.stale
        }
        let next = Document(version: 1, revision: UUID(), tabs: tabs)
        try JSONEncoder().encode(next).write(to: url, options: .atomic)
        return next.revision
    }
}
