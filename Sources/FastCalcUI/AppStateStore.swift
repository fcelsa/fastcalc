//
// Persists calculator state locally and validates external state files.
//

import AppKit
import FastCalcCore

public enum AppStateExternalFileError: LocalizedError {
    case invalidFileURL
    case unsupportedExtension(String)
    case fileAlreadyExists
    case fileTooLarge(maxBytes: Int)
    case invalidFormatIdentifier
    case unsupportedFormatVersion(Int)
    case invalidPayload(String)

    public var errorDescription: String? {
        switch self {
        case .invalidFileURL:
            return "Only local file URLs are supported."
        case .unsupportedExtension(let ext):
            let shown = ext.isEmpty ? "(empty)" : ext
            return "Unsupported state file extension: \(shown)."
        case .fileAlreadyExists:
            return "The destination file already exists."
        case .fileTooLarge(let maxBytes):
            return "State file is too large. Max allowed size is \(maxBytes) bytes."
        case .invalidFormatIdentifier:
            return "Invalid FastCalc state file format identifier."
        case .unsupportedFormatVersion(let version):
            return "Unsupported FastCalc state file version: \(version)."
        case .invalidPayload(let reason):
            return "Invalid FastCalc state file payload: \(reason)"
        }
    }
}

public struct FastCalcAppState: Equatable {
    public var rollText: String
    public var selectedLocation: Int
    public var scrollOffsetY: CGFloat
    public var windowFrame: NSRect?
    public var windowVisible: Bool
    public var totalizerFIFO: [Decimal]

    public init(
        rollText: String = "",
        selectedLocation: Int = 0,
        scrollOffsetY: CGFloat = 0,
        windowFrame: NSRect? = nil,
        windowVisible: Bool = false,
        totalizerFIFO: [Decimal] = []
    ) {
        self.rollText = rollText
        self.selectedLocation = selectedLocation
        self.scrollOffsetY = scrollOffsetY
        self.windowFrame = windowFrame
        self.windowVisible = windowVisible
        self.totalizerFIFO = totalizerFIFO
    }
}

public struct QuickContextPercentTrace: Equatable, Codable {
    public var convertedValue: Decimal
    public var pendingOperator: CalculatorOperator?
    public var baseValue: Decimal?

    public init(
        convertedValue: Decimal,
        pendingOperator: CalculatorOperator?,
        baseValue: Decimal?
    ) {
        self.convertedValue = convertedValue
        self.pendingOperator = pendingOperator
        self.baseValue = baseValue
    }
}

public struct QuickContextSlotState: Equatable, Codable {
    public var slot: Int
    public var rollText: String
    public var selectedLocation: Int
    public var scrollOffsetY: Double
    public var totalizerFIFO: [Decimal]
    public var draftInput: String
    public var draftCursor: Int
    public var hasPendingLeadingNegativeSign: Bool
    public var isNoteModeActive: Bool
    public var noteEditingRow: Int?
    public var noteOriginalText: String
    public var noteDraftInput: String
    public var isTextModeActive: Bool
    public var textEditingRow: Int?
    public var textOriginalText: String
    public var textDraftInput: String
    public var pendingPercentTrace: QuickContextPercentTrace?

    public init(
        slot: Int,
        rollText: String = "",
        selectedLocation: Int = 0,
        scrollOffsetY: Double = 0,
        totalizerFIFO: [Decimal] = [],
        draftInput: String = "",
        draftCursor: Int = 0,
        hasPendingLeadingNegativeSign: Bool = false,
        isNoteModeActive: Bool = false,
        noteEditingRow: Int? = nil,
        noteOriginalText: String = "",
        noteDraftInput: String = "",
        isTextModeActive: Bool = false,
        textEditingRow: Int? = nil,
        textOriginalText: String = "",
        textDraftInput: String = "",
        pendingPercentTrace: QuickContextPercentTrace? = nil
    ) {
        self.slot = slot
        self.rollText = rollText
        self.selectedLocation = selectedLocation
        self.scrollOffsetY = scrollOffsetY
        self.totalizerFIFO = totalizerFIFO
        self.draftInput = draftInput
        self.draftCursor = draftCursor
        self.hasPendingLeadingNegativeSign = hasPendingLeadingNegativeSign
        self.isNoteModeActive = isNoteModeActive
        self.noteEditingRow = noteEditingRow
        self.noteOriginalText = noteOriginalText
        self.noteDraftInput = noteDraftInput
        self.isTextModeActive = isTextModeActive
        self.textEditingRow = textEditingRow
        self.textOriginalText = textOriginalText
        self.textDraftInput = textDraftInput
        self.pendingPercentTrace = pendingPercentTrace
    }

    public init(slot: Int, appState: FastCalcAppState) {
        self.init(
            slot: slot,
            rollText: appState.rollText,
            selectedLocation: appState.selectedLocation,
            scrollOffsetY: appState.scrollOffsetY,
            totalizerFIFO: appState.totalizerFIFO
        )
    }

    public var appState: FastCalcAppState {
        FastCalcAppState(
            rollText: rollText,
            selectedLocation: selectedLocation,
            scrollOffsetY: scrollOffsetY,
            windowFrame: nil,
            windowVisible: false,
            totalizerFIFO: totalizerFIFO
        )
    }
}

public struct QuickContextStoreState: Equatable, Codable {
    public var activeSlot: Int
    public var slots: [QuickContextSlotState]

    public init(activeSlot: Int, slots: [QuickContextSlotState]) {
        self.activeSlot = activeSlot
        self.slots = slots
    }
}

public final class AppStateStore {
    private struct ExternalStatePayload: Codable {
        let rollText: String
        let selectedLocation: Int
        let scrollOffsetY: Double
        let windowFrame: String?
        let windowVisible: Bool
        let totalizerFIFO: [String]
    }

    private struct ExternalStateEnvelope: Codable {
        let format: String
        let version: Int
        let exportedAt: String
        let state: ExternalStatePayload
    }

    private let defaults: UserDefaults
    private let prefix = "fastcalc.appstate"
    private let fileManager: FileManager
    public static let quickContextSlotCount = 5

    private let externalFormatIdentifier = "fastcalc-state"
    private let externalFormatVersion = 1
    private let maxExternalFileSizeBytes = 5_000_000
    private let maxRollTextLength = 512_000
    private let maxRollLineLength = 1_000
    private let maxFIFOItems = 20_000
    private let maxQuickContextFileSizeBytes = 5_000_000
    private let supportedExternalExtensions: Set<String> = ["fastcalc", "fcalc"]
    public static let maximumTapeRows = 512

    private var quickContextStoreKey: String {
        "\(prefix).quickContexts"
    }

    private static func makeExternalFilenameDateFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd-HH-mm-ss"
        return formatter
    }

    private static func makeExternalISO8601Formatter() -> ISO8601DateFormatter {
        ISO8601DateFormatter()
    }

    public init(defaults: UserDefaults = .standard, fileManager: FileManager = .default) {
        self.defaults = defaults
        self.fileManager = fileManager
    }

    public static func defaultExternalStateFilename(
        date: Date = Date(),
        preferredExtension: String = "fcalc"
    ) -> String {
        let normalizedExtension = ["fastcalc", "fcalc"].contains(preferredExtension.lowercased())
            ? preferredExtension.lowercased()
            : "fcalc"
        let timestamp = makeExternalFilenameDateFormatter().string(from: date)
        return "\(timestamp).\(normalizedExtension)"
    }

    public func load() -> FastCalcAppState {
        loadLegacyState()
    }

    public func loadQuickContextStore() -> QuickContextStoreState {
        let fallbackState = loadLegacyState()
        guard let data = defaults.data(forKey: quickContextStoreKey) else {
            return QuickContextStoreState(
                activeSlot: 1,
                slots: [QuickContextSlotState(slot: 1, appState: fallbackState)]
            )
        }

        guard data.count <= maxQuickContextFileSizeBytes else {
            return QuickContextStoreState(
                activeSlot: 1,
                slots: [QuickContextSlotState(slot: 1, appState: fallbackState)]
            )
        }

        let decoder = JSONDecoder()
        guard let decoded = try? decoder.decode(QuickContextStoreState.self, from: data) else {
            return QuickContextStoreState(
                activeSlot: 1,
                slots: [QuickContextSlotState(slot: 1, appState: fallbackState)]
            )
        }

        return normalizedQuickContextStore(decoded, fallbackState: fallbackState)
    }

    public func saveQuickContextStore(_ store: QuickContextStoreState) {
        let normalized = normalizedQuickContextStore(store, fallbackState: loadLegacyState())
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(normalized) else { return }
        guard data.count <= maxQuickContextFileSizeBytes else { return }
        defaults.set(data, forKey: quickContextStoreKey)
    }

    private func loadLegacyState() -> FastCalcAppState {
        let rollText = cappedRollText(defaults.string(forKey: "\(prefix).rollText") ?? "")
        let selectedLocation = defaults.integer(forKey: "\(prefix).selectedLocation")
        let scrollOffsetY = defaults.double(forKey: "\(prefix).scrollOffsetY")
        let windowVisible = defaults.bool(forKey: "\(prefix).windowVisible")
        let totalizerFIFOStrings = defaults.array(forKey: "\(prefix).totalizerFIFO") as? [String] ?? []
        let totalizerFIFO = Array(totalizerFIFOStrings.suffix(maxFIFOItems)).compactMap { Decimal(string: $0) }

        var frame: NSRect?
        if let frameString = defaults.string(forKey: "\(prefix).windowFrame") {
            frame = NSRectFromString(frameString)
        }

        return FastCalcAppState(
            rollText: rollText,
            selectedLocation: selectedLocation,
            scrollOffsetY: scrollOffsetY,
            windowFrame: frame,
            windowVisible: windowVisible,
            totalizerFIFO: totalizerFIFO
        )
    }

    private func normalizedQuickContextStore(
        _ store: QuickContextStoreState,
        fallbackState: FastCalcAppState
    ) -> QuickContextStoreState {
        var seenSlots = Set<Int>()
        var normalizedSlots: [QuickContextSlotState] = []

        for slotState in store.slots.sorted(by: { $0.slot < $1.slot }) {
            guard (1...Self.quickContextSlotCount).contains(slotState.slot) else { continue }
            guard !seenSlots.contains(slotState.slot) else { continue }
            var normalizedSlot = slotState
            normalizedSlot.rollText = cappedRollText(slotState.rollText)
            normalizedSlot.totalizerFIFO = Array(slotState.totalizerFIFO.suffix(maxFIFOItems))
            normalizedSlot.draftInput = String(slotState.draftInput.prefix(256))
            normalizedSlot.noteDraftInput = String(slotState.noteDraftInput.prefix(12))
            normalizedSlot.textDraftInput = String(slotState.textDraftInput.prefix(20))
            normalizedSlot.draftCursor = max(0, min(slotState.draftCursor, normalizedSlot.draftInput.count))
            normalizedSlot.selectedLocation = max(0, min(slotState.selectedLocation, Self.maximumTapeRows))
            normalizedSlot.scrollOffsetY = slotState.scrollOffsetY.isFinite ? slotState.scrollOffsetY : 0
            normalizedSlot.noteOriginalText = String(slotState.noteOriginalText.prefix(12))
            normalizedSlot.textOriginalText = String(slotState.textOriginalText.prefix(20))
            normalizedSlot.noteEditingRow = slotState.noteEditingRow.map {
                max(0, min($0, Self.maximumTapeRows - 1))
            }
            normalizedSlot.textEditingRow = slotState.textEditingRow.map {
                max(0, min($0, Self.maximumTapeRows - 1))
            }
            normalizedSlots.append(normalizedSlot)
            seenSlots.insert(slotState.slot)
        }

        if normalizedSlots.isEmpty {
            normalizedSlots = [QuickContextSlotState(slot: 1, appState: fallbackState)]
            seenSlots = [1]
        }

        let normalizedActiveSlot = seenSlots.contains(store.activeSlot)
            ? store.activeSlot
            : normalizedSlots[0].slot

        return QuickContextStoreState(activeSlot: normalizedActiveSlot, slots: normalizedSlots)
    }

    public func save(_ state: FastCalcAppState) {
        defaults.set(cappedRollText(state.rollText), forKey: "\(prefix).rollText")
        defaults.set(state.selectedLocation, forKey: "\(prefix).selectedLocation")
        defaults.set(state.scrollOffsetY, forKey: "\(prefix).scrollOffsetY")
        defaults.set(state.windowVisible, forKey: "\(prefix).windowVisible")
        let boundedFIFO = state.totalizerFIFO.suffix(maxFIFOItems)
        defaults.set(boundedFIFO.map { NSDecimalNumber(decimal: $0).stringValue }, forKey: "\(prefix).totalizerFIFO")

        if let windowFrame = state.windowFrame {
            defaults.set(NSStringFromRect(windowFrame), forKey: "\(prefix).windowFrame")
        } else {
            defaults.removeObject(forKey: "\(prefix).windowFrame")
        }
    }

    public func clearAll() {
        [
            "\(prefix).rollText",
            "\(prefix).selectedLocation",
            "\(prefix).scrollOffsetY",
            "\(prefix).windowVisible",
            "\(prefix).windowFrame",
            "\(prefix).totalizerFIFO",
            quickContextStoreKey
        ].forEach(defaults.removeObject(forKey:))
    }

    public func exportStateToExternalFile(
        _ state: FastCalcAppState,
        at fileURL: URL,
        overwrite: Bool = false
    ) throws {
        try validateExternalFileURL(fileURL)

        if fileManager.fileExists(atPath: fileURL.path), !overwrite {
            throw AppStateExternalFileError.fileAlreadyExists
        }

        let payload = ExternalStatePayload(
            rollText: state.rollText,
            selectedLocation: state.selectedLocation,
            scrollOffsetY: state.scrollOffsetY,
            windowFrame: state.windowFrame.map(NSStringFromRect),
            windowVisible: state.windowVisible,
            totalizerFIFO: state.totalizerFIFO.map { NSDecimalNumber(decimal: $0).stringValue }
        )

        let envelope = ExternalStateEnvelope(
            format: externalFormatIdentifier,
            version: externalFormatVersion,
            exportedAt: Self.makeExternalISO8601Formatter().string(from: Date()),
            state: payload
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        _ = try appState(from: payload)
        let data = try encoder.encode(envelope)
        if data.count > maxExternalFileSizeBytes {
            throw AppStateExternalFileError.fileTooLarge(maxBytes: maxExternalFileSizeBytes)
        }
        try data.write(to: fileURL, options: .atomic)

        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    public func exportCurrentStateToExternalFile(
        at fileURL: URL,
        overwrite: Bool = false
    ) throws {
        try exportStateToExternalFile(load(), at: fileURL, overwrite: overwrite)
    }

    public func importStateFromExternalFile(at fileURL: URL) throws -> FastCalcAppState {
        try validateExternalFileURL(fileURL)

        let attributes = try fileManager.attributesOfItem(atPath: fileURL.path)
        if let fileSize = (attributes[.size] as? NSNumber)?.int64Value,
           fileSize > Int64(maxExternalFileSizeBytes)
        {
            throw AppStateExternalFileError.fileTooLarge(maxBytes: maxExternalFileSizeBytes)
        }

        let data = try Data(contentsOf: fileURL, options: .mappedIfSafe)
        if data.count > maxExternalFileSizeBytes {
            throw AppStateExternalFileError.fileTooLarge(maxBytes: maxExternalFileSizeBytes)
        }

        let decoder = JSONDecoder()
        let envelope = try decoder.decode(ExternalStateEnvelope.self, from: data)

        guard envelope.format == externalFormatIdentifier else {
            throw AppStateExternalFileError.invalidFormatIdentifier
        }

        guard envelope.version == externalFormatVersion else {
            throw AppStateExternalFileError.unsupportedFormatVersion(envelope.version)
        }

        return try appState(from: envelope.state)
    }

    @discardableResult
    public func importStateFromExternalFileAndPersist(at fileURL: URL) throws -> FastCalcAppState {
        let state = try importStateFromExternalFile(at: fileURL)
        save(state)
        return state
    }

    private func validateExternalFileURL(_ fileURL: URL) throws {
        guard fileURL.isFileURL else {
            throw AppStateExternalFileError.invalidFileURL
        }

        let ext = fileURL.pathExtension.lowercased()
        guard supportedExternalExtensions.contains(ext) else {
            throw AppStateExternalFileError.unsupportedExtension(ext)
        }
    }

    private func appState(from payload: ExternalStatePayload) throws -> FastCalcAppState {
        if payload.rollText.count > maxRollTextLength {
            throw AppStateExternalFileError.invalidPayload("rollText too large")
        }

        let rollLines = payload.rollText.split(separator: "\n", omittingEmptySubsequences: false)
        if rollLines.count > Self.maximumTapeRows {
            throw AppStateExternalFileError.invalidPayload("too many tape rows")
        }
        if rollLines.contains(where: { $0.count > maxRollLineLength }) {
            throw AppStateExternalFileError.invalidPayload("tape row too large")
        }

        if payload.totalizerFIFO.count > maxFIFOItems {
            throw AppStateExternalFileError.invalidPayload("too many FIFO entries")
        }

        let fifo: [Decimal] = try payload.totalizerFIFO.map { raw in
            guard raw.count <= 128, let decimal = Decimal(string: raw), !decimal.isNaN else {
                throw AppStateExternalFileError.invalidPayload("invalid FIFO decimal value: \(raw)")
            }
            return decimal
        }

        let frame: NSRect?
        if let frameString = payload.windowFrame, !frameString.isEmpty {
            let parsedFrame = NSRectFromString(frameString)
            guard parsedFrame.origin.x.isFinite,
                  parsedFrame.origin.y.isFinite,
                  parsedFrame.size.width.isFinite,
                  parsedFrame.size.height.isFinite,
                  parsedFrame.size.width > 0,
                  parsedFrame.size.width <= 100_000,
                  parsedFrame.size.height > 0,
                  parsedFrame.size.height <= 100_000
            else {
                throw AppStateExternalFileError.invalidPayload("invalid window frame")
            }
            frame = parsedFrame
        } else {
            frame = nil
        }

        let scrollOffset = payload.scrollOffsetY.isFinite ? payload.scrollOffsetY : 0

        return FastCalcAppState(
            rollText: payload.rollText,
            selectedLocation: max(0, payload.selectedLocation),
            scrollOffsetY: scrollOffset,
            windowFrame: frame,
            windowVisible: payload.windowVisible,
            totalizerFIFO: fifo
        )
    }

    private func cappedRollText(_ text: String) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        return lines
            .suffix(Self.maximumTapeRows)
            .map { String($0.prefix(maxRollLineLength)) }
            .joined(separator: "\n")
    }
}
