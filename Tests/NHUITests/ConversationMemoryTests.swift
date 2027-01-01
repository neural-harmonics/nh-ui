import TerminalKit
import XCTest

@testable import NHTerminalUI

final class ConversationMemoryTests: XCTestCase {
    // Reject engine probes and any deletion except a confirmed, unchanged preview.
    private func fixture() throws -> (ProviderTransport, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let transport = ProviderTransport { arguments in
            XCTAssertEqual(arguments, ["rpc"])
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            process.currentDirectoryURL = directory
            process.arguments = ["-u", "-c", """
                import json, sys
                from pathlib import Path
                config = "0E681C29-905C-4B90-83A0-156DE419E983"
                row = dict(id="idle", configuration=config, revision=1, model="Qwen", updated=1000,
                           bytes=123, cli=False, busy=False, version="preview")
                busy = dict(row, id="active", busy=True, bytes=456)
                for line in sys.stdin:
                    m = json.loads(line)
                    if m["method"] == "initialize":
                        account = "other" if Path("changed").exists() else "original"
                        result = dict(protocolVersion=1, version="1", capabilities=[], sessionCleanup=True,
                                      host=dict(identity="fixture", account=account))
                    elif m["method"] == "session/list":
                        result = [busy] if Path("forgotten").exists() else [row, busy]
                    elif m["method"] == "configuration/list":
                        result = []
                    elif m["method"] == "session/clear":
                        Path("attempted").touch()
                        result = m["params"] == dict(entry=row, confirmed=True)
                        if result: Path("forgotten").touch()
                    else:
                        raise AssertionError(m["method"])
                    print(json.dumps(dict(jsonrpc="2.0", id=m["id"], result=result)))
                """]
            return (process, {})
        }
        return (transport, directory)
    }

    @MainActor func testMemoryWithoutEnginesProtectsActiveConversationAndUpdatesTotal() async throws {
        let (transport, directory) = try fixture()
        let memory = ConversationMemory(transport: transport)
        await memory.refresh()
        XCTAssertNil(memory.errorMessage)
        XCTAssertEqual(memory.entries.count, 2)
        XCTAssertEqual(memory.totalBytes, 579)
        let idle = try XCTUnwrap(memory.entries.first)
        let active = try XCTUnwrap(memory.entries.last)
        XCTAssertEqual(memory.title(for: idle), "Removed engine · Qwen")
        await memory.forget(active)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("attempted").path))
        await memory.forget(idle)
        XCTAssertNil(memory.errorMessage)
        XCTAssertEqual(memory.entries, [active])
        XCTAssertEqual(memory.totalBytes, active.bytes)
        await memory.refresh()
        XCTAssertEqual(memory.entries, [active])
    }

    @MainActor func testChangedExecutionAccountCannotReceiveDeletion() async throws {
        let (transport, directory) = try fixture()
        let memory = ConversationMemory(transport: transport)
        await memory.refresh()
        let entry = try XCTUnwrap(memory.entries.first)
        try Data().write(to: directory.appendingPathComponent("changed"))
        await memory.forget(entry)
        XCTAssertNotNil(memory.errorMessage)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("attempted").path))
        XCTAssertEqual(memory.entries.first, entry)
    }
}
