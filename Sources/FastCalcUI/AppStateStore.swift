import AppKit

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

    private let externalFormatIdentifier = "fastcalc-state"
    private let externalFormatVersion = 1
    private let maxExternalFileSizeBytes = 5_000_000
    private let maxRollTextLength = 2_000_000
    private let maxFIFOItems = 20_000
    private let supportedExternalExtensions: Set<String> = ["fastcalc", "fcalc"]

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
        let rollText = defaults.string(forKey: "\(prefix).rollText") ?? ""
        let selectedLocation = defaults.integer(forKey: "\(prefix).selectedLocation")
        let scrollOffsetY = defaults.double(forKey: "\(prefix).scrollOffsetY")
        let windowVisible = defaults.bool(forKey: "\(prefix).windowVisible")
        let totalizerFIFOStrings = defaults.array(forKey: "\(prefix).totalizerFIFO") as? [String] ?? []
        let totalizerFIFO = totalizerFIFOStrings.compactMap { Decimal(string: $0) }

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

    public func save(_ state: FastCalcAppState) {
        defaults.set(state.rollText, forKey: "\(prefix).rollText")
        defaults.set(state.selectedLocation, forKey: "\(prefix).selectedLocation")
        defaults.set(state.scrollOffsetY, forKey: "\(prefix).scrollOffsetY")
        defaults.set(state.windowVisible, forKey: "\(prefix).windowVisible")
        defaults.set(state.totalizerFIFO.map { NSDecimalNumber(decimal: $0).stringValue }, forKey: "\(prefix).totalizerFIFO")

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
            "\(prefix).totalizerFIFO"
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
        let data = try encoder.encode(envelope)
        try data.write(to: fileURL, options: .atomic)

        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    public func exportCurrentStateToExternalFile(
        at fileURL: URL,
        overwrite: Bool = false
    ) throws {
        try exportStateToExternalFile(load(), at: fileURL, overwrite: overwrite)
    }

    public func importStateFromExternalFile(at fileURL: URL) throws -> FastCalcAppState {
        try validateExternalFileURL(fileURL)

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

        if payload.totalizerFIFO.count > maxFIFOItems {
            throw AppStateExternalFileError.invalidPayload("too many FIFO entries")
        }

        let fifo: [Decimal] = try payload.totalizerFIFO.map { raw in
            guard let decimal = Decimal(string: raw) else {
                throw AppStateExternalFileError.invalidPayload("invalid FIFO decimal value: \(raw)")
            }
            return decimal
        }

        let frame: NSRect?
        if let frameString = payload.windowFrame, !frameString.isEmpty {
            frame = NSRectFromString(frameString)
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
}
