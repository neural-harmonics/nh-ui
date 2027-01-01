import SwiftUI
import TerminalKit
import XCTest

@testable import NHTerminalUI

final class ProviderConnectionsTests: XCTestCase {
    func testLocalAppleNeedsNoNameOrServer() {
        let apple = ProviderSettingsDescriptor("apple", "Apple Foundation Models")
        let draft = ProviderConnectionDraft(.init(name: "", provider: "NHAgent", engine: "apple"))
        draft.select(apple, local: true)
        let result = draft.prepared(for: apple, existing: [])
        XCTAssertEqual(result.name, apple.name)
        XCTAssertEqual(result.model, "system")
        XCTAssertTrue(result.local)
        XCTAssertTrue(result.endpoint.isEmpty)
    }

    func testSwitchingToRemoteClearsLocalSettingsAndUsesExplicitServer() {
        let ollama = ProviderSettingsDescriptor("ollama", "Ollama", endpoint: "http://127.0.0.1:11434", managed: true)
        let draft = ProviderConnectionDraft(.init(name: "", provider: "NHAgent", engine: "ollama"))
        draft.select(ollama, local: true)
        XCTAssertEqual(draft.configuration.endpoint, ollama.endpoint)
        draft.configuration.startOnDemand = true
        draft.configuration.idleSeconds = 60
        draft.configuration.authentication = "environment"
        draft.configuration.credentialReference = "LOCAL_KEY"
        draft.configuration.model = "old"
        draft.select(ollama, local: false)
        XCTAssertFalse(draft.configuration.startOnDemand)
        XCTAssertEqual(draft.configuration.idleSeconds, 0)
        XCTAssertEqual(draft.configuration.authentication, "none")
        XCTAssertTrue(draft.configuration.credentialReference.isEmpty)
        XCTAssertTrue(draft.configuration.model.isEmpty)
        XCTAssertTrue(draft.configuration.endpoint.isEmpty)
        draft.configuration.endpoint = " https://studio.example.org:11434 "
        let saved = draft.prepared(for: ollama, existing: [])
        XCTAssertEqual(saved.endpoint, "https://studio.example.org:11434")
        XCTAssertEqual(saved.name, "Ollama · studio.example.org")
        let second = ProviderConnectionDraft(.init(name: "", provider: "NHAgent", engine: "ollama"))
        second.select(ollama, local: false)
        second.configuration.endpoint = saved.endpoint
        XCTAssertEqual(second.prepared(for: ollama, existing: [saved]).name, saved.name + " 2")
    }

    @MainActor func testAppleFieldsSurviveDismissalWithoutMutatingTheNextEdit() throws {
        var apple = ProviderConfiguration(name: "Apple", provider: "NHAgent", engine: "apple")
        apple.model = "system"
        var draft: ProviderConnectionDraft? = ProviderConnectionDraft(apple)
        let fields = try XCTUnwrap(draft).binding
        fields.name.wrappedValue = "On Device"
        let saved = try XCTUnwrap(draft).configuration
        XCTAssertEqual(saved.name, "On Device")

        // The outgoing TextField and Picker can update after Save clears the draft.
        draft = nil
        XCTAssertEqual(fields.name.wrappedValue, saved.name)
        XCTAssertEqual(fields.engine.wrappedValue, "apple")

        draft = ProviderConnectionDraft(saved)
        fields.name.wrappedValue = "Late change"
        XCTAssertEqual(draft?.configuration, saved)
        let cancelled = try XCTUnwrap(draft).binding
        cancelled.name.wrappedValue = "Unsaved"
        draft = nil
        XCTAssertEqual(cancelled.name.wrappedValue, "Unsaved")
        XCTAssertEqual(saved.name, "On Device")
    }
}
