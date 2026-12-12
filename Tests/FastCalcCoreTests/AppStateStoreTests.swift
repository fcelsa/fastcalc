//
// Tests external state file limits, validation, and round trips.
//

import Foundation
import Testing
@testable import FastCalcUI

@Suite("AppStateStore")
struct AppStateStoreTests {
    @Test func persistsDefaultWindowCorner() {
        let suiteName = "FastCalcTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AppSettingsStore(defaults: defaults)
        var settings = store.loadFormattingSettings()
        settings.defaultWindowCorner = .bottomLeft
        store.saveFormattingSettings(settings)

        #expect(store.loadFormattingSettings().defaultWindowCorner == .bottomLeft)
    }

    @Test func exportsAndImportsTapeAtMaximumRowCount() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let fileURL = directory.appendingPathComponent("valid.fcalc")
        let rows = (0..<AppStateStore.maximumTapeRows).map { index in
            "\t\(index)\t=\t\tcommitted"
        }
        let source = FastCalcAppState(
            rollText: rows.joined(separator: "\n"),
            selectedLocation: AppStateStore.maximumTapeRows - 1,
            totalizerFIFO: [Decimal(10), Decimal(-2.5)]
        )

        let store = AppStateStore()
        try store.exportStateToExternalFile(source, at: fileURL)
        let imported = try store.importStateFromExternalFile(at: fileURL)

        #expect(imported == source)
        #expect(imported.rollText.split(separator: "\n", omittingEmptySubsequences: false).count == 512)
    }

    @Test func rejectsImportedTapeOverMaximumRowCount() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("too-many-rows.fcalc")
        let rollText = (0...AppStateStore.maximumTapeRows)
            .map { "\t\($0)\t=\t\tcommitted" }
            .joined(separator: "\n")
        try writeEnvelope(rollText: rollText, to: fileURL)

        expectInvalidPayload(try AppStateStore().importStateFromExternalFile(at: fileURL), containing: "too many tape rows")
    }

    @Test func rejectsImportedTapeRowOverMaximumLength() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("long-row.fcalc")
        try writeEnvelope(rollText: String(repeating: "x", count: 1_001), to: fileURL)

        expectInvalidPayload(try AppStateStore().importStateFromExternalFile(at: fileURL), containing: "tape row too large")
    }

    @Test func rejectsFilesOverExternalSizeLimitBeforeDecoding() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("oversized.fcalc")
        try Data(repeating: 0, count: 5_000_001).write(to: fileURL)

        #expect(throws: AppStateExternalFileError.self) {
            try AppStateStore().importStateFromExternalFile(at: fileURL)
        }
    }

    @Test func rejectsInvalidFIFOValues() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("invalid-fifo.fcalc")
        try writeEnvelope(rollText: "\t1\t=\t\tcommitted", fifo: ["not-a-decimal"], to: fileURL)

        expectInvalidPayload(try AppStateStore().importStateFromExternalFile(at: fileURL), containing: "invalid FIFO decimal")
    }

    @Test func rejectsMalformedWindowFrames() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("invalid-frame.fcalc")
        try writeEnvelope(rollText: "\t1\t=\t\tcommitted", windowFrame: "{{1, 2}, {-10, 20}}", to: fileURL)

        expectInvalidPayload(try AppStateStore().importStateFromExternalFile(at: fileURL), containing: "invalid window frame")
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FastCalcTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func writeEnvelope(
        rollText: String,
        fifo: [String] = [],
        windowFrame: String? = nil,
        to fileURL: URL
    ) throws {
        var state: [String: Any] = [
            "rollText": rollText,
            "selectedLocation": 0,
            "scrollOffsetY": 0,
            "windowVisible": false,
            "totalizerFIFO": fifo
        ]
        state["windowFrame"] = windowFrame ?? NSNull()
        let envelope: [String: Any] = [
            "format": "fastcalc-state",
            "version": 1,
            "exportedAt": "2026-01-01T00:00:00Z",
            "state": state
        ]
        let data = try JSONSerialization.data(withJSONObject: envelope, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: fileURL)
    }

    private func expectInvalidPayload(_ expression: @autoclosure () throws -> FastCalcAppState, containing reason: String) {
        do {
            _ = try expression()
            Issue.record("Expected AppStateExternalFileError.invalidPayload")
        } catch AppStateExternalFileError.invalidPayload(let actualReason) {
            #expect(actualReason.contains(reason))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}
