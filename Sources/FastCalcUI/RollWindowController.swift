//
// This file manages the FastCalc paper-roll window.
// It uses a table-based tape renderer for stable column alignment,
// keyboard navigation, and calculator input routing.
//

import AppKit
import AVFoundation
import FastCalcCore
import UniformTypeIdentifiers

private final class RollWindow: NSWindow, NSDraggingDestination {
    var onDraggingEntered: ((NSDraggingInfo) -> NSDragOperation)?
    var onPerformDragOperation: ((NSDraggingInfo) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDraggingEntered?(sender) ?? []
    }

    func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onPerformDragOperation?(sender) ?? false
    }
}

private final class TapeTableView: NSTableView {
    var onKeyEvent: ((NSEvent) -> Bool)?

    override func keyDown(with event: NSEvent) {
        if onKeyEvent?(event) == true {
            return
        }
        super.keyDown(with: event)
    }
}

private final class AppearanceAwareScrollView: NSScrollView {
    var onAppearanceChanged: (() -> Void)?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearanceChanged?()
    }
}

private final class TapeSeparatorGraphicView: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard bounds.width > 0 else { return }

        let y = bounds.midY
        // Keep the separator visually aligned with right-aligned calc values.
        let rightInset: CGFloat = 6
        let minLeftInset: CGFloat = 6
        let desiredLength = max(80, bounds.width * 0.72)
        let startX = max(minLeftInset, bounds.width - rightInset - desiredLength)
        let endX = bounds.width - rightInset
        let path = NSBezierPath()
        path.move(to: NSPoint(x: startX, y: y))
        path.line(to: NSPoint(x: endX, y: y))
        path.lineWidth = 1.0
        NSColor(calibratedWhite: 0.22, alpha: 0.55).setStroke()
        path.stroke()
    }
}

private final class StatusLedView: NSView {
    private let slotCount: Int
    private let ledDiameter: CGFloat = 8
    private let ledSpacing: CGFloat = 4
    private var ledViews: [NSView] = []

    init(slotCount: Int) {
        self.slotCount = max(1, slotCount)
        super.init(frame: .zero)
        wantsLayer = false
        setupLeds()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        let width = (CGFloat(slotCount) * ledDiameter) + (CGFloat(max(0, slotCount - 1)) * ledSpacing)
        return NSSize(width: width, height: ledDiameter)
    }

    func setActiveSlot(_ slot: Int, isFocused: Bool) {
        let activeColor = isFocused ? NSColor.systemGreen : NSColor.systemOrange
        let inactiveColor = NSColor(calibratedWhite: 0.45, alpha: 0.25)

        for (index, ledView) in ledViews.enumerated() {
            let isActive = (index + 1) == slot
            ledView.layer?.backgroundColor = (isActive ? activeColor : inactiveColor).cgColor
        }
    }

    private func setupLeds() {
        var previousLed: NSView?

        for index in 0..<slotCount {
            let ledView = NSView(frame: .zero)
            ledView.translatesAutoresizingMaskIntoConstraints = false
            ledView.wantsLayer = true
            ledView.layer?.cornerRadius = ledDiameter / 2
            ledView.layer?.backgroundColor = NSColor(calibratedWhite: 0.45, alpha: 0.25).cgColor
            addSubview(ledView)
            ledViews.append(ledView)

            NSLayoutConstraint.activate([
                ledView.widthAnchor.constraint(equalToConstant: ledDiameter),
                ledView.heightAnchor.constraint(equalToConstant: ledDiameter),
                ledView.centerYAnchor.constraint(equalTo: centerYAnchor)
            ])

            if let previousLed {
                ledView.leadingAnchor.constraint(equalTo: previousLed.trailingAnchor, constant: ledSpacing).isActive = true
            } else {
                ledView.leadingAnchor.constraint(equalTo: leadingAnchor).isActive = true
            }

            if index == slotCount - 1 {
                ledView.trailingAnchor.constraint(equalTo: trailingAnchor).isActive = true
            }

            previousLed = ledView
        }
    }
}

private struct TapePrintableLine {
    let text: String
    let isNegative: Bool
    let isSeparator: Bool
    let calcColumnStart: Int
    let calcColumnEnd: Int
    let lineNumberLength: Int
}

private final class TapePrintPageView: NSView {
    private let lines: [TapePrintableLine]
    private let headerLeft: String
    private let headerRight: String
    private let pageSize: NSSize

    private let marginLeft: CGFloat = 54
    private let marginRight: CGFloat = 36
    private let marginTop: CGFloat = 36
    private let marginBottom: CGFloat = 32
    private let headerGap: CGFloat = 18
    private let footerGap: CGFloat = 4

    private let bodyFont = NSFont.monospacedSystemFont(ofSize: 9, weight: .regular)
    private let headerFont = NSFont.monospacedSystemFont(ofSize: 8, weight: .semibold)
    private let footerFont = NSFont.monospacedSystemFont(ofSize: 8, weight: .regular)

    private let lineHeight: CGFloat
    private let rowsPerPage: Int
    private let totalPages: Int

    override var isFlipped: Bool { true }

    init(lines: [TapePrintableLine], headerLeft: String, headerRight: String, pageSize: NSSize) {
        self.lines = lines
        self.headerLeft = headerLeft
        self.headerRight = headerRight
        self.pageSize = pageSize

        let measuredLineHeight = ceil(("0" as NSString).size(withAttributes: [.font: bodyFont]).height)
        self.lineHeight = max(measuredLineHeight, 11)

        let contentHeight = pageSize.height - marginTop - marginBottom - headerGap - footerGap
        self.rowsPerPage = max(1, Int(floor(contentHeight / self.lineHeight)))
        self.totalPages = max(1, Int(ceil(Double(lines.count) / Double(self.rowsPerPage))))

        let frame = NSRect(x: 0, y: 0, width: pageSize.width, height: pageSize.height * CGFloat(self.totalPages))
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func knowsPageRange(_ range: NSRangePointer) -> Bool {
        range.pointee = NSRange(location: 1, length: totalPages)
        return true
    }

    override func rectForPage(_ page: Int) -> NSRect {
        NSRect(x: 0, y: CGFloat(page - 1) * pageSize.height, width: pageSize.width, height: pageSize.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        let currentPage = max(1, NSPrintOperation.current?.currentPage ?? 1)
        drawPage(number: currentPage)
    }

    private func drawPage(number pageNumber: Int) {
        let pageOriginY = CGFloat(pageNumber - 1) * pageSize.height
        let pageRect = NSRect(x: 0, y: pageOriginY, width: pageSize.width, height: pageSize.height)

        NSColor.white.setFill()
        pageRect.fill()

        // Visual guide: border on configured print margins.
        let marginRect = NSRect(
            x: marginLeft,
            y: pageOriginY + marginTop,
            width: pageSize.width - marginLeft - marginRight,
            height: pageSize.height - marginTop - marginBottom
        ).insetBy(dx: -5, dy: -5)
        let marginPath = NSBezierPath(rect: marginRect)
        marginPath.lineWidth = 0.5
        NSColor(calibratedWhite: 0.2, alpha: 0.35).setStroke()
        marginPath.stroke()

        let headerTop = pageOriginY + (marginTop / 2)
        let contentTop = headerTop + headerGap
        let contentBottom = pageOriginY + pageSize.height - (marginBottom / 2) - footerGap

        let paragraphLeft = NSMutableParagraphStyle()
        paragraphLeft.alignment = .left
        let paragraphRight = NSMutableParagraphStyle()
        paragraphRight.alignment = .right
        let paragraphCenter = NSMutableParagraphStyle()
        paragraphCenter.alignment = .center

        let headerLeftAttributes: [NSAttributedString.Key: Any] = [
            .font: headerFont,
            .foregroundColor: NSColor.textColor,
            .paragraphStyle: paragraphLeft
        ]
        let headerRightAttributes: [NSAttributedString.Key: Any] = [
            .font: headerFont,
            .foregroundColor: NSColor.textColor,
            .paragraphStyle: paragraphRight
        ]
        let bodyAttributes: [NSAttributedString.Key: Any] = [
            .font: bodyFont,
            .foregroundColor: NSColor.textColor,
            .paragraphStyle: paragraphLeft
        ]
        let bodyNegativeAttributes: [NSAttributedString.Key: Any] = [
            .font: bodyFont,
            .foregroundColor: NSColor.systemRed,
            .paragraphStyle: paragraphLeft
        ]
        let footerAttributes: [NSAttributedString.Key: Any] = [
            .font: footerFont,
            .foregroundColor: NSColor.textColor,
            .paragraphStyle: paragraphCenter
        ]

        let printableWidth = pageSize.width - marginLeft - marginRight
        let bodyCharWidth = ("0" as NSString).size(withAttributes: [.font: bodyFont]).width
        let leftHeaderRect = NSRect(x: marginLeft, y: headerTop, width: printableWidth * 0.6, height: 12)
        let rightHeaderRect = NSRect(x: marginLeft + printableWidth * 0.4, y: headerTop, width: printableWidth * 0.6, height: 12)
        headerLeft.draw(in: leftHeaderRect, withAttributes: headerLeftAttributes)
        headerRight.draw(in: rightHeaderRect, withAttributes: headerRightAttributes)

        let firstLineIndex = (pageNumber - 1) * rowsPerPage
        let lastLineIndex = min(firstLineIndex + rowsPerPage, lines.count)

        var y = contentTop
        if firstLineIndex < lastLineIndex {
            for line in lines[firstLineIndex..<lastLineIndex] {
                let lineRect = NSRect(x: marginLeft, y: y, width: printableWidth, height: lineHeight)
                if line.isSeparator {
                    drawSeparator(
                        in: lineRect,
                        charWidth: bodyCharWidth,
                        calcColumnStart: line.calcColumnStart,
                        calcColumnEnd: line.calcColumnEnd
                    )
                } else {
                    let baseAttributes = line.isNegative ? bodyNegativeAttributes : bodyAttributes
                    let renderedLine = NSMutableAttributedString(string: line.text, attributes: baseAttributes)
                    let lineNumberRange = NSRange(location: 0, length: min(line.lineNumberLength, renderedLine.length))
                    if lineNumberRange.length > 0 {
                        renderedLine.addAttribute(
                            .foregroundColor,
                            value: NSColor(calibratedWhite: 0.50, alpha: 1.0),
                            range: lineNumberRange
                        )
                    }
                    renderedLine.draw(in: lineRect)
                }
                y += lineHeight
            }
        }

        let footerText = L10n.Roll.printFooterPage(pageNumber, totalPages)
        let footerRect = NSRect(x: marginLeft, y: max(contentBottom, pageOriginY + pageSize.height - marginBottom), width: printableWidth, height: 12)
        footerText.draw(in: footerRect, withAttributes: footerAttributes)
    }

    private func drawSeparator(in rect: NSRect, charWidth: CGFloat, calcColumnStart: Int, calcColumnEnd: Int) {
        let calcStartX = rect.minX + CGFloat(max(0, calcColumnStart)) * charWidth
        let calcEndX = rect.minX + CGFloat(max(calcColumnStart + 1, calcColumnEnd)) * charWidth
        let rightInset: CGFloat = 0.5
        let startX = calcStartX
        let endX = calcEndX - rightInset
        let y = rect.midY

        let path = NSBezierPath()
        path.move(to: NSPoint(x: startX, y: y))
        path.line(to: NSPoint(x: endX, y: y))
        path.lineWidth = 0.7
        NSColor(calibratedWhite: 0.22, alpha: 0.55).setStroke()
        path.stroke()
    }
}

@MainActor
public final class RollWindowController: NSWindowController, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private struct PrintableTapeRow {
        let lineNumber: Int?
        let calc: String
        let note: String
        let operand: String
        let isSeparator: Bool
    }

    private struct PercentTrace {
        let convertedValue: Decimal
        let pendingOperator: CalculatorOperator?
        let baseValue: Decimal?
    }

    private struct FullClearUndoSnapshot {
        let committedRows: [TapeRow]
        let totalizerFIFO: [Decimal]
        let draftInput: String
        let draftCursor: Int
        let hasPendingLeadingNegativeSign: Bool
        let isNoteModeActive: Bool
        let noteEditingRow: Int?
        let noteOriginalText: String
        let noteDraftInput: String
        let isTextModeActive: Bool
        let textEditingRow: Int?
        let textOriginalText: String
        let textDraftInput: String
        let pendingPercentTrace: PercentTrace?
        let selectedRow: Int
    }

    private let specialColumnChars = 3
    private let calcColumnChars = 20
    private let noteColumnChars = 12
    private let operandColumnChars = 3

    private let stateStore: AppStateStore
    private let settingsStore: AppSettingsStore
    private var engine: CalculatorEngine
    private var quickContextStore: QuickContextStoreState
    private var activeSettings: FastCalcFormatSettings
    private let scrollView: AppearanceAwareScrollView
    private let tableView: TapeTableView

    private var committedRows: [TapeRow] = [] {
        didSet { invalidateDisplayRowsCache() }
    }
    private var draftInput = "" {
        didSet { invalidateDisplayRowsCache() }
    }
    private var draftCursor = 0
    private var hasPendingLeadingNegativeSign = false
    private var isNoteModeActive = false {
        didSet { invalidateDisplayRowsCache() }
    }
    private var noteEditingRow: Int? {
        didSet { invalidateDisplayRowsCache() }
    }
    private var noteOriginalText = ""
    private var noteDraftInput = "" {
        didSet { invalidateDisplayRowsCache() }
    }
    private var isTextModeActive = false {
        didSet { invalidateDisplayRowsCache() }
    }
    private var textEditingRow: Int? {
        didSet { invalidateDisplayRowsCache() }
    }
    private var textOriginalText = ""
    private var textDraftInput = "" {
        didSet { invalidateDisplayRowsCache() }
    }
    private var editingCommittedRow: Int?
    private var isEditingModeActive = false
    private var pendingPercentTrace: PercentTrace?
    private var lastFullClearSnapshot: FullClearUndoSnapshot?
    private var isAdjustingWindowHeight = false
    private var isOperandColumnLocked = true
    // Reserve extra breathing room on the right so overlay scroller never clips text.
    private let operandRightPadding: CGFloat = 26
    private var activeAlpha: CGFloat {
        CGFloat(max(0.1, min(1.0, activeSettings.activeWindowOpacity)))
    }

    private var inactiveAlpha: CGFloat {
        CGFloat(max(0.1, min(1.0, activeSettings.inactiveWindowOpacity)))
    }
    private let statusBarHeight: CGFloat = 22
    private let defaultRowHeight: CGFloat = 21
    private let separatorRowHeight: CGFloat = 8
    private let minimumCalcColumnWidth: CGFloat = 120
    private let maxInlineNoteCharacters = 12
    private let maxTextRowCharacters = 20
    private let maxNumericInputCharacters = 256
    private let maxWindowHeightFraction: CGFloat = 0.80
    private var hasInputFocus = false
    private var markerSelectedRow = -1
    private var cachedDisplayRows: [TapeRow]?

    private let statusBarView = NSView(frame: .zero)
    private let statusLedView = StatusLedView(slotCount: AppStateStore.quickContextSlotCount)
    private let fifoCountLabel = NSTextField(labelWithString: "")
    private var fifoCountWidthConstraint: NSLayoutConstraint?
    private let speechSynthesizer = AVSpeechSynthesizer()
    private let statusLabel = NSTextField(labelWithString: "")
    private let multiFunctionPopover = MultiFunctionPopoverController()
    private let helpPopover = HelpPopoverController()
    private let fifoMemoryPopover = FIFOMemoryPopoverController()
    private var activeMultiFunctionTrigger: MultiFunctionTrigger?

    private static let resetBaselineRow = TapeRow(special: "", calc: "0", operand: "C", kind: .reset)
    private static let totalSeparatorMarker = "__SEP__"
    private static let totalSeparatorGlyph = "—"
    private static let defaultVersion = "1.0"
    private static let rawDecimalFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = .current
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 16
        return formatter
    }()

    public var onEscapeFocusReturnRequested: (@MainActor () -> Void)?

    public init(stateStore: AppStateStore) {
        self.stateStore = stateStore
        self.settingsStore = .shared
        self.engine = CalculatorEngine()
        self.quickContextStore = stateStore.loadQuickContextStore()
        self.activeSettings = settingsStore.loadFormattingSettings()

        let contentSize = WindowPlacement.minimumSize
        let initialScreen = RollWindowController.resolvePreferredScreen(from: activeSettings)
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let defaultWindowCorner = activeSettings.defaultWindowCorner
        let frame = initialScreen.map { WindowPlacement.bottomFrame(on: $0, corner: defaultWindowCorner, size: contentSize) }
            ?? NSRect(origin: .zero, size: contentSize)

        let styleMask: NSWindow.StyleMask = activeSettings.floatingWindowEnabled ? [.titled] : [.borderless]

        let window = RollWindow(
            contentRect: frame,
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        window.title = activeSettings.floatingWindowEnabled ? L10n.App.displayName : ""
        window.titleVisibility = activeSettings.floatingWindowEnabled ? .visible : .hidden
        window.titlebarAppearsTransparent = !activeSettings.floatingWindowEnabled
        window.isReleasedWhenClosed = false
        window.level = activeSettings.alwaysOnTop ? .floating : .normal
        window.hasShadow = true
        window.isMovableByWindowBackground = activeSettings.floatingWindowEnabled
        window.minSize = WindowPlacement.minimumSize
        window.backgroundColor = NSColor(calibratedRed: 0.97, green: 0.95, blue: 0.90, alpha: 1.0)
        window.isOpaque = false
        window.alphaValue = CGFloat(max(0.1, min(1.0, activeSettings.inactiveWindowOpacity)))

        self.scrollView = AppearanceAwareScrollView(frame: window.contentView?.bounds ?? .zero)
        self.tableView = TapeTableView(frame: .zero)

        super.init(window: window)
        self.window?.delegate = self

        setupView()
        configureWindowFileDrop()
        configureMultiFunctionPopover()
        configureFIFOMemoryPopover()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(settingsDidChange),
            name: .fastCalcSettingsDidChange,
            object: nil
        )
        applyWindowBehaviorSettings(repositionToPreferredScreen: false)
        restoreQuickContextState(currentQuickContextState())
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self, name: .fastCalcSettingsDidChange, object: nil)
    }

    @objc
    private func settingsDidChange() {
        activeSettings = settingsStore.loadFormattingSettings()
        applyWindowBehaviorSettings(repositionToPreferredScreen: true)
        reloadTape(moveToDraft: false)
    }

    private static func resolvePreferredScreen(from settings: FastCalcFormatSettings) -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }

        if let preferredScreenIndex = settings.preferredScreenIndex,
           preferredScreenIndex >= 0,
           preferredScreenIndex < screens.count
        {
            return screens[preferredScreenIndex]
        }

        return NSScreen.main ?? screens.first
    }

    private func frameOnScreenBottomCorner(screen: NSScreen, currentSize: NSSize) -> NSRect {
        let maxWidth = max(WindowPlacement.minimumSize.width, screen.visibleFrame.width - WindowPlacement.margin * 2)
        let maxHeight = max(WindowPlacement.minimumSize.height, screen.visibleFrame.height - WindowPlacement.margin * 2)
        let constrainedSize = NSSize(width: min(currentSize.width, maxWidth), height: min(currentSize.height, maxHeight))
        return WindowPlacement.bottomFrame(on: screen, corner: activeSettings.defaultWindowCorner, size: constrainedSize)
    }

    private func applyWindowBehaviorSettings(repositionToPreferredScreen: Bool) {
        guard let window else { return }

        window.styleMask = activeSettings.floatingWindowEnabled ? [.titled] : [.borderless]
        window.title = activeSettings.floatingWindowEnabled ? L10n.App.displayName : ""
        window.titleVisibility = activeSettings.floatingWindowEnabled ? .visible : .hidden
        window.titlebarAppearsTransparent = !activeSettings.floatingWindowEnabled
        window.level = activeSettings.alwaysOnTop ? .floating : .normal
        window.isMovableByWindowBackground = activeSettings.floatingWindowEnabled

        var behavior: NSWindow.CollectionBehavior = [.fullScreenAuxiliary]
        if activeSettings.showOnAllSpaces {
            behavior.insert(.canJoinAllSpaces)
        } else {
            behavior.insert(.moveToActiveSpace)
        }
        window.collectionBehavior = behavior

        if !activeSettings.floatingWindowEnabled {
            applyMinimalBottomRightPlacement()
        } else if repositionToPreferredScreen,
                  let preferredScreen = Self.resolvePreferredScreen(from: activeSettings)
        {
            let target = frameOnScreenBottomCorner(screen: preferredScreen, currentSize: window.frame.size)
            window.setFrame(target, display: true, animate: true)
            saveCurrentState(isVisible: window.isVisible)
        }

        DispatchQueue.main.async { [weak self] in
            self?.ensureInteractiveFirstResponder()
        }
    }

    public var currentText: String {
        displayRows()
            .map { "\($0.special)\t\($0.calc)\t\($0.operand)" }
            .joined(separator: "\n")
    }

    public func copyTapeTextToClipboard() {
        let rows = makePrintableRows()
        let lines = makePrintableLines(from: rows)
        let payload = lines.map(\.text).joined(separator: "\n")

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(payload, forType: .string)
    }

    public func copyPreferredNumericToClipboard() {
        let payload: String?

        if let selectedRow = selectedCommittedNumericRow(),
           let parsed = TapeFormatter.parseLocaleAwareDecimal(selectedRow.calc)
        {
            payload = localizedRawDecimalString(parsed)
        } else if let lastResultRow = lastResultCommittedRow(),
                  let parsed = TapeFormatter.parseLocaleAwareDecimal(lastResultRow.calc)
        {
            payload = localizedRawDecimalString(parsed)
        } else {
            payload = nil
        }

        guard let payload else {
            NSSound.beep()
            return
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(payload, forType: .string)
    }

    private func localizedRawDecimalString(_ value: Decimal) -> String {
        if let localized = Self.rawDecimalFormatter.string(from: NSDecimalNumber(decimal: value)) {
            return localized
        }

        return NSDecimalNumber(decimal: value).stringValue
    }

    private func selectedCommittedNumericRow() -> TapeRow? {
        let selected = tableView.selectedRow
        guard selected >= 0, selected < committedRows.count else { return nil }
        let row = committedRows[selected]
        guard TapeFormatter.parseLocaleAwareDecimal(row.calc) != nil else { return nil }
        return row
    }

    private func selectedCommittedNumericValue() -> Decimal? {
        guard let selectedRow = selectedCommittedNumericRow() else { return nil }
        return TapeFormatter.parseLocaleAwareDecimal(selectedRow.calc)
    }

    private func speakSelectedNumericValue() {
        guard let row = selectedCommittedNumericRow(),
              let parsed = TapeFormatter.parseLocaleAwareDecimal(row.calc)
        else {
            NSSound.beep()
            return
        }

        speechSynthesizer.stopSpeaking(at: .immediate)
        let spoken = localizedRawDecimalString(parsed)
        let utterance = AVSpeechUtterance(string: spoken)
        let language = Locale.current.identifier.replacingOccurrences(of: "_", with: "-")
        utterance.voice = AVSpeechSynthesisVoice(language: language)
        speechSynthesizer.speak(utterance)
    }

    private func lastResultCommittedRow() -> TapeRow? {
        for row in committedRows.reversed() {
            let role = classifyRowRole(row)
            if role == "result" || role == "totalResult" {
                return row
            }
        }
        return nil
    }

    public func copyVisibleWindowPNGToClipboard() {
        guard let pngData = makeFullWindowPNGData() else {
            NSSound.beep()
            return
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(pngData, forType: .png)
    }

    private func makeFullWindowPNGData() -> Data? {
        guard let offscreenTableView = makeOffscreenSnapshotTableView() else { return nil }

        let documentBounds = offscreenTableView.bounds.integral
        guard documentBounds.width > 0, documentBounds.height > 0 else { return nil }

        let statusBounds = statusBarView.bounds.integral
        let compositeWidth = max(documentBounds.width, statusBounds.width)
        let compositeHeight = documentBounds.height + statusBounds.height
        guard compositeWidth > 0, compositeHeight > 0 else { return nil }

                guard let documentRep = offscreenTableView.bitmapImageRepForCachingDisplay(in: documentBounds),
              let statusRep = statusBarView.bitmapImageRepForCachingDisplay(in: statusBounds),
              let outputRep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: Int(ceil(compositeWidth)),
                pixelsHigh: Int(ceil(compositeHeight)),
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
              )
        else {
            return nil
        }

        documentRep.size = documentBounds.size
        statusRep.size = statusBounds.size
        offscreenTableView.cacheDisplay(in: documentBounds, to: documentRep)
        statusBarView.cacheDisplay(in: statusBounds, to: statusRep)

        let documentImage = NSImage(size: documentBounds.size)
        documentImage.addRepresentation(documentRep)
        let statusImage = NSImage(size: statusBounds.size)
        statusImage.addRepresentation(statusRep)

        NSGraphicsContext.saveGraphicsState()
        guard let context = NSGraphicsContext(bitmapImageRep: outputRep) else {
            NSGraphicsContext.restoreGraphicsState()
            return nil
        }
        NSGraphicsContext.current = context

        NSColor.windowBackgroundColor.setFill()
        NSRect(x: 0, y: 0, width: compositeWidth, height: compositeHeight).fill()

        // Coordinate system is bottom-left: place status bar at bottom, full tape above it.
        statusImage.draw(in: NSRect(x: 0, y: 0, width: statusBounds.width, height: statusBounds.height))
        documentImage.draw(in: NSRect(x: 0, y: statusBounds.height, width: documentBounds.width, height: documentBounds.height))

        NSGraphicsContext.restoreGraphicsState()
        return outputRep.representation(using: .png, properties: [:])
    }

    private func makeOffscreenSnapshotTableView() -> TapeTableView? {
        let rowCount = numberOfRows(in: tableView)
        let tableWidth = max(1, tableView.bounds.width)
        let tableHeight = max(totalHeightForDisplayRows(max(rowCount, 1)), tableView.rowHeight)

        let snapshotTable = TapeTableView(frame: NSRect(x: 0, y: 0, width: tableWidth, height: tableHeight))
        snapshotTable.headerView = nil
        snapshotTable.usesAlternatingRowBackgroundColors = false
        snapshotTable.rowHeight = tableView.rowHeight
        snapshotTable.intercellSpacing = tableView.intercellSpacing
        snapshotTable.gridStyleMask = tableView.gridStyleMask
        snapshotTable.backgroundColor = tableView.backgroundColor
        snapshotTable.focusRingType = .none
        snapshotTable.selectionHighlightStyle = .none
        snapshotTable.columnAutoresizingStyle = tableView.columnAutoresizingStyle
        snapshotTable.delegate = self
        snapshotTable.dataSource = self

        for sourceColumn in tableView.tableColumns {
            let copiedColumn = NSTableColumn(identifier: sourceColumn.identifier)
            copiedColumn.width = sourceColumn.width
            copiedColumn.minWidth = sourceColumn.minWidth
            copiedColumn.maxWidth = sourceColumn.maxWidth
            copiedColumn.resizingMask = sourceColumn.resizingMask
            snapshotTable.addTableColumn(copiedColumn)
        }

        snapshotTable.reloadData()
        snapshotTable.layoutSubtreeIfNeeded()
        return snapshotTable
    }

    public func printTape() {
        let printInfo = makeA4PrintInfo()
        let pageView = makePrintablePageView(printInfo: printInfo)

        let operation = NSPrintOperation(view: pageView, printInfo: printInfo)
        operation.printPanel.options = [.showsPreview, .showsCopies, .showsPageRange, .showsPaperSize]
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        _ = operation.run()
    }

    public func exportTapePDF() {
        let panel = NSSavePanel()
        panel.title = L10n.Roll.exportPdfPanelTitle
        panel.nameFieldStringValue = L10n.Roll.exportPdfDefaultFileName(exportDateFormatter.string(from: Date()))
        panel.allowedContentTypes = [.pdf]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let destinationURL = panel.url else {
            return
        }

        let printInfo = makeA4PrintInfo()
        printInfo.jobDisposition = NSPrintInfo.JobDisposition.save
        printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = destinationURL

        let pageView = makePrintablePageView(printInfo: printInfo)
        let operation = NSPrintOperation(view: pageView, printInfo: printInfo)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = true

        if !operation.run() {
            let alert = NSAlert()
            alert.messageText = L10n.Errors.pdfExportTitle
            alert.informativeText = L10n.Errors.pdfExportBody
            alert.alertStyle = .warning
            alert.runModal()
        }
    }

    public func saveStateToExternalFile() {
        saveCurrentState(isVisible: window?.isVisible ?? false)

        let panel = NSSavePanel()
        panel.title = L10n.Roll.saveStatePanelTitle
        panel.nameFieldStringValue = suggestedExternalStateBaseFilename()
        panel.canCreateDirectories = true
        let allowedTypes = externalStateContentTypes
        if !allowedTypes.isEmpty {
            panel.allowedContentTypes = allowedTypes
        }

        presentSavePanel(panel) { [weak self] destinationURL in
            guard let self else { return }
            do {
                let normalizedDestinationURL = normalizePotentialDuplicateStateExtension(in: destinationURL)
                try stateStore.exportCurrentStateToExternalFile(at: normalizedDestinationURL, overwrite: true)
            } catch {
                showErrorAlert(
                    title: L10n.Errors.stateExportTitle,
                    message: L10n.Errors.stateExportBody(error.localizedDescription)
                )
            }
        }
    }

    public func openStateFromExternalFile() {
        let panel = NSOpenPanel()
        panel.title = L10n.Roll.openStatePanelTitle
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        let allowedTypes = externalStateContentTypes
        if !allowedTypes.isEmpty {
            panel.allowedContentTypes = allowedTypes
        }

        presentOpenPanel(panel) { [weak self] sourceURL in
            guard let self else { return }
            _ = importExternalStateAndApply(from: sourceURL, showAlertOnFailure: true)
        }
    }

    private func configureWindowFileDrop() {
        guard let rollWindow = window as? RollWindow else { return }
        rollWindow.registerForDraggedTypes([.fileURL, .URL])

        rollWindow.onDraggingEntered = { [weak self] draggingInfo in
            guard let self else { return [] }
            guard canAcceptStateFileDrop else { return [] }
            guard let firstURL = firstDroppedFileURL(from: draggingInfo), firstURL.isFileURL else { return [] }
            guard firstURL.pathExtension.lowercased() == "fcalc" else { return [] }
            return .copy
        }

        rollWindow.onPerformDragOperation = { [weak self] draggingInfo in
            guard let self else { return false }
            guard canAcceptStateFileDrop else { return false }
            guard let firstURL = firstDroppedFileURL(from: draggingInfo), firstURL.isFileURL else { return false }
            guard firstURL.pathExtension.lowercased() == "fcalc" else { return false }
            return importExternalStateAndApply(from: firstURL, showAlertOnFailure: false)
        }
    }

    private var canAcceptStateFileDrop: Bool {
        guard draftInput.isEmpty else { return false }
        guard !multiFunctionPopover.isShown, !helpPopover.isShown, !fifoMemoryPopover.isShown else { return false }
        guard window?.attachedSheet == nil else { return false }
        guard NSApp.modalWindow == nil else { return false }

        guard let mainWindow = window else { return false }
        let hasBlockingAuxiliaryWindow = NSApp.windows.contains { candidate in
            guard candidate != mainWindow else { return false }
            guard candidate.isVisible, !candidate.isMiniaturized else { return false }
            if candidate is NSPanel { return true }
            return candidate.canBecomeKey || candidate.canBecomeMain
        }
        return !hasBlockingAuxiliaryWindow
    }

    private func firstDroppedFileURL(from draggingInfo: NSDraggingInfo) -> URL? {
        let pasteboard = draggingInfo.draggingPasteboard
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL],
              let firstURL = urls.first
        else {
            return nil
        }
        return firstURL.standardizedFileURL
    }

    @discardableResult
    private func importExternalStateAndApply(from sourceURL: URL, showAlertOnFailure: Bool) -> Bool {
        let previousUndoSnapshot = lastFullClearSnapshot
        let snapshotBeforeImport = makeFullClearUndoSnapshot()
        if isMeaningfulFullClearUndoSnapshot(snapshotBeforeImport) {
            lastFullClearSnapshot = snapshotBeforeImport
        } else {
            lastFullClearSnapshot = nil
        }

        do {
            let importedState = try stateStore.importStateFromExternalFileAndPersist(at: sourceURL)
            restoreState(importedState)
            saveCurrentState(isVisible: window?.isVisible ?? false)
            return true
        } catch {
            lastFullClearSnapshot = previousUndoSnapshot
            if showAlertOnFailure {
                showErrorAlert(
                    title: L10n.Errors.stateImportTitle,
                    message: L10n.Errors.stateImportBody(error.localizedDescription)
                )
            }
            return false
        }
    }

    private var externalStateContentTypes: [UTType] {
        ["fcalc", "fastcalc"].compactMap { UTType(filenameExtension: $0) }
    }

    private func suggestedExternalStateBaseFilename() -> String {
        let filenameWithExtension = AppStateStore.defaultExternalStateFilename()
        return (filenameWithExtension as NSString).deletingPathExtension
    }

    private func normalizePotentialDuplicateStateExtension(in fileURL: URL) -> URL {
        let ext = fileURL.pathExtension.lowercased()
        guard ext == "fcalc" || ext == "fastcalc" else {
            return fileURL
        }

        let withoutLastExtension = fileURL.deletingPathExtension()
        if withoutLastExtension.pathExtension.lowercased() == ext {
            return withoutLastExtension
        }

        return fileURL
    }

    private func showErrorAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        if shouldPresentDialogAsSheet {
            guard let window else { return }
            alert.beginSheetModal(for: window, completionHandler: nil)
        } else {
            alert.window.center()
            alert.runModal()
        }
    }

    private func presentSavePanel(_ panel: NSSavePanel, onSelection: @escaping (URL) -> Void) {
        if shouldPresentDialogAsSheet {
            guard let window else { return }
            panel.beginSheetModal(for: window) { response in
                guard response == .OK, let selectedURL = panel.url else { return }
                onSelection(selectedURL)
            }
        } else {
            panel.center()
            guard panel.runModal() == .OK, let selectedURL = panel.url else { return }
            onSelection(selectedURL)
        }
    }

    private func presentOpenPanel(_ panel: NSOpenPanel, onSelection: @escaping (URL) -> Void) {
        if shouldPresentDialogAsSheet {
            guard let window else { return }
            panel.beginSheetModal(for: window) { response in
                guard response == .OK, let selectedURL = panel.url else { return }
                onSelection(selectedURL)
            }
        } else {
            panel.center()
            guard panel.runModal() == .OK, let selectedURL = panel.url else { return }
            onSelection(selectedURL)
        }
    }

    private var shouldPresentDialogAsSheet: Bool {
        guard let window, window.isVisible else { return false }
        return activeSettings.floatingWindowEnabled && window.styleMask.contains(.titled)
    }

    private var exportDateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    private var dateTimeFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }

    private func appVersionString() -> String {
        if let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           !short.isEmpty
        {
            return short
        }

        if let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
           !build.isEmpty
        {
            return build
        }

        return Self.defaultVersion
    }

    private func makeA4PrintInfo() -> NSPrintInfo {
        let printInfo = makePanelPrintInfo()
        printInfo.paperSize = NSSize(width: 595.276, height: 841.89)
        printInfo.topMargin = 0
        printInfo.bottomMargin = 0
        printInfo.leftMargin = 0
        printInfo.rightMargin = 0
        printInfo.orientation = .portrait
        printInfo.horizontalPagination = .automatic
        printInfo.verticalPagination = .automatic
        return printInfo
    }

    private func makePanelPrintInfo() -> NSPrintInfo {
        let printInfo = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo.shared
        printInfo.horizontalPagination = .automatic
        printInfo.verticalPagination = .automatic
        return printInfo
    }

    private func makePrintablePageView(printInfo: NSPrintInfo) -> TapePrintPageView {
        let printableRows = makePrintableRows(includeSeparatorLineNumbers: false)
        let lines = makePrintableLines(from: printableRows)
        let versionHeader = L10n.Roll.printHeaderVersion(appVersionString())
        let timestamp = dateTimeFormatter.string(from: Date())
        return TapePrintPageView(
            lines: lines,
            headerLeft: versionHeader,
            headerRight: timestamp,
            pageSize: printInfo.paperSize
        )
    }

    private func makePrintableRows(includeSeparatorLineNumbers: Bool = true) -> [PrintableTapeRow] {
        var rows: [PrintableTapeRow] = []
        rows.reserveCapacity(committedRows.count)
        var visibleLineNumber = 0

        for (index, row) in committedRows.enumerated() {
            if row.kind == .draft {
                continue
            }

            let isSeparator = row.kind == .separator || row.operand == Self.totalSeparatorMarker

            let calcValue: String
            if isSeparator {
                calcValue = separatorLineText(totalWidth: max(12, calcColumnChars))
            } else {
                calcValue = row.calc
            }

            let lineNumber: Int?
            if includeSeparatorLineNumbers {
                lineNumber = index + 1
            } else if isSeparator {
                lineNumber = nil
            } else {
                visibleLineNumber += 1
                lineNumber = visibleLineNumber
            }

            let operandValue = row.operand == Self.totalSeparatorMarker ? "" : row.operand
            rows.append(PrintableTapeRow(lineNumber: lineNumber, calc: calcValue, note: row.annotation, operand: operandValue, isSeparator: isSeparator))
        }

        return rows
    }

    private func makePrintableLines(from rows: [PrintableTapeRow]) -> [TapePrintableLine] {
        let calcColumnWidth = max(rows.map(\.calc.count).max() ?? 1, calcColumnChars)
        let noteColumnWidth = max(rows.map(\.note.count).max() ?? 1, noteColumnChars)
        let lineColumnWidth = max(rows.compactMap(\.lineNumber).map { String($0).count }.max() ?? 1, 2)

        var lines: [TapePrintableLine] = []
        lines.reserveCapacity(max(rows.count, 1))
        if rows.isEmpty {
            lines.append(
                TapePrintableLine(
                    text: "0",
                    isNegative: false,
                    isSeparator: false,
                    calcColumnStart: 0,
                    calcColumnEnd: 1,
                    lineNumberLength: 0
                )
            )
            return lines
        }

        for row in rows {
            let lineNumber = row.lineNumber.map { leftPadded(String($0), toLength: lineColumnWidth) }
                ?? String(repeating: " ", count: lineColumnWidth)
            let note = leftPadded(row.note, toLength: noteColumnWidth)
            let calc = leftPadded(row.calc, toLength: calcColumnWidth)
            let operand = leftPadded(row.operand, toLength: 2)
            let lineText = "\(lineNumber)  \(note)  \(calc)  \(operand)"
            let calcColumnStart = lineNumber.count + 2 + note.count + 2
            let calcColumnEnd = calcColumnStart + calc.count
            let isNegative = TapeFormatter.parseLocaleAwareDecimal(row.calc).map { $0 < 0 } ?? false
            lines.append(
                TapePrintableLine(
                    text: lineText,
                    isNegative: isNegative,
                    isSeparator: row.isSeparator,
                    calcColumnStart: calcColumnStart,
                    calcColumnEnd: calcColumnEnd,
                    lineNumberLength: lineNumber.count
                )
            )
        }

        return lines
    }

    private func leftPadded(_ value: String, toLength target: Int, with pad: Character = " ") -> String {
        guard value.count < target else { return value }
        return String(repeating: String(pad), count: target - value.count) + value
    }

    private func classifyRowRole(_ row: TapeRow) -> String {
        if row.kind == .note {
            return "note"
        }
        if row.kind == .text || row.operand == "#" {
            return "textRow"
        }
        if row.kind == .total {
            return "totalResult"
        }
        if row.kind == .result {
            return "result"
        }
        if row.operand == Self.totalSeparatorMarker {
            return "separator"
        }
        if row.operand == "C" {
            return "reset"
        }
        if "+-*/D^√".contains(row.operand) {
            return "operator"
        }
        if row.operand == "%" {
            return "percent"
        }
        if row.operand == "=" {
            return "valueForResult"
        }
        if row.operand == "T" {
            return "totalResult"
        }
        if row.operand == "↑" || row.operand == "↓" || row.operand == "~" {
            return "result"
        }
        if row.operand.isEmpty {
            return "result"
        }
        return "other"
    }

    private func rowKindFromStoredData(calc: String, operand: String) -> TapeRowKind {
        switch classifyRowRole(TapeRow(special: "", calc: calc, operand: operand, kind: .committed)) {
        case "note":
            return .note
        case "textRow":
            return .text
        case "separator":
            return .separator
        case "reset":
            return .reset
        case "totalResult":
            return .total
        case "result":
            return .result
        default:
            return .committed
        }
    }

    private func isEditableOperandRow(index: Int) -> Bool {
        guard index >= 0 && index < committedRows.count else { return false }
        let role = classifyRowRole(committedRows[index])
        return role == "operator" || role == "percent" || role == "valueForResult" || role == "textRow"
    }

    private func isSelectableSelectionRow(index: Int, rows: [TapeRow]? = nil) -> Bool {
        if index < 0 {
            return false
        }

        let currentRows = rows ?? displayRows()
        if index >= currentRows.count {
            return false
        }

        if index == draftRowIndex() {
            return true
        }

        let row = currentRows[index]
        if row.kind == .note || row.kind == .text {
            return true
        }
        return TapeFormatter.parseLocaleAwareDecimal(row.calc) != nil
    }

    private func beginEditingCommittedRow(_ index: Int) {
        guard !isEditingModeActive else { return }
        guard isEditableOperandRow(index: index) else { return }

        if classifyRowRole(committedRows[index]) == "textRow" {
            isTextModeActive = true
            textEditingRow = index
            textOriginalText = committedRows[index].calc
            textDraftInput = ""
            reloadTape(moveToDraft: false)
            focusTextEditor()
            return
        }

        editingCommittedRow = index
        isEditingModeActive = true
        tableView.reloadData()
        tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)

        let calcColumn = tableView.column(withIdentifier: NSUserInterfaceItemIdentifier("calc"))
        guard calcColumn >= 0 else { return }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard let cell = self.tableView.view(atColumn: calcColumn, row: index, makeIfNecessary: false) as? NSTableCellView,
                  let field = cell.textField
            else {
                return
            }

            self.window?.makeFirstResponder(field)
            if let editor = field.currentEditor() {
                editor.selectedRange = NSRange(location: 0, length: (field.stringValue as NSString).length)
            }
        }
    }

    private func commitEditingValue() {
        guard let row = editingCommittedRow else { return }
        guard row >= 0 && row < committedRows.count else {
            editingCommittedRow = nil
            isEditingModeActive = false
            return
        }
        let calcColumn = tableView.column(withIdentifier: NSUserInterfaceItemIdentifier("calc"))
        guard calcColumn >= 0 else { return }

        guard let cell = tableView.view(atColumn: calcColumn, row: row, makeIfNecessary: false) as? NSTableCellView,
              let field = cell.textField
        else {
            editingCommittedRow = nil
            isEditingModeActive = false
            return
        }

        let raw = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = TapeFormatter.parseLocaleAwareDecimal(raw) else {
            NSSound.beep()
            field.stringValue = committedRows[row].calc
            return
        }

        let role = classifyRowRole(committedRows[row])
        let allowsNegative = (role == "valueForResult")
        if !allowsNegative && value < 0 {
            NSSound.beep()
            field.stringValue = committedRows[row].calc
            return
        }

        committedRows[row].calc = TapeFormatter.formatDecimalForColumn(value)
        editingCommittedRow = nil
        isEditingModeActive = false
        pendingPercentTrace = nil

        recomputeCommittedRows(editedRowIndex: row)
        reloadTape(moveToDraft: false)

        let target = min(max(0, row), max(0, committedRows.count - 1))
        if committedRows.count > 0 {
            tableView.selectRowIndexes(IndexSet(integer: target), byExtendingSelection: false)
            tableView.scrollRowToVisible(target)
        }
        window?.makeFirstResponder(tableView)
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func cancelEditingValue() {
        guard let row = editingCommittedRow else { return }
        editingCommittedRow = nil
        isEditingModeActive = false

        tableView.reloadData()
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
        window?.makeFirstResponder(tableView)
    }

    private func feedDecimal(_ value: Decimal, to replayEngine: CalculatorEngine) {
        replayEngine.replaceCurrentInput(with: value)
    }

    private func normalizeContributionForEngine(_ editedSignedContribution: Decimal, op: CalculatorOperator?) -> Decimal {
        switch op {
        case .subtract:
            return editedSignedContribution < 0 ? -editedSignedContribution : editedSignedContribution
        default:
            return editedSignedContribution
        }
    }

    private func makeTotalSeparatorRow() -> TapeRow {
        let dashes = separatorLineText(totalWidth: max(8, calcColumnChars - 2))
        return TapeRow(special: "", calc: dashes, operand: Self.totalSeparatorMarker, kind: .separator)
    }

    private func separatorLineText(totalWidth: Int) -> String {
        let width = max(8, totalWidth)
        let dashCount = max(4, (width / 3) + 1)
        return Array(repeating: String(Self.totalSeparatorGlyph), count: dashCount).joined(separator: " ")
    }

    private func recomputeCommittedRows(editedRowIndex: Int?) {
        let originalRows = committedRows
        let preservedFIFO = engine.snapshot().totalizerFIFO
        let replayEngine = CalculatorEngine()
        var rebuiltRows: [TapeRow] = []
        var replayPercentTrace: PercentTrace?
        var pendingPercentRowIndex: Int?

        for (originalIndex, row) in originalRows.enumerated() {
            let role = classifyRowRole(row)
            switch role {
            case "separator":
                var separator = makeTotalSeparatorRow()
                separator.annotation = row.annotation
                rebuiltRows.append(separator)

            case "reset":
                _ = replayEngine.pressDelete()
                rebuiltRows.append(TapeRow(special: Self.resetBaselineRow.special, calc: Self.resetBaselineRow.calc, operand: Self.resetBaselineRow.operand, annotation: row.annotation, kind: .reset))
                replayPercentTrace = nil
                pendingPercentRowIndex = nil

            case "operator":
                guard let value = TapeFormatter.parseLocaleAwareDecimal(row.calc) else { continue }
                let formatted = TapeFormatter.formatDecimalForColumn(value)
                rebuiltRows.append(TapeRow(special: "", calc: formatted, operand: row.operand, annotation: row.annotation, kind: .committed))
                feedDecimal(value, to: replayEngine)
                if let op = row.operand.first {
                    _ = replayEngine.inputCharacter(op)
                }
                replayPercentTrace = nil
                pendingPercentRowIndex = nil

            case "percent":
                guard let value = TapeFormatter.parseLocaleAwareDecimal(row.calc) else { continue }
                let formatted = TapeFormatter.formatDecimalForColumn(value)
                rebuiltRows.append(TapeRow(special: "", calc: formatted, operand: "%", annotation: row.annotation, kind: .committed))
                pendingPercentRowIndex = rebuiltRows.count - 1
                feedDecimal(value, to: replayEngine)
                let snap = replayEngine.snapshot()
                if let converted = replayEngine.applyPercent() {
                    replayPercentTrace = PercentTrace(convertedValue: converted, pendingOperator: snap.pendingOperator, baseValue: snap.register)
                } else {
                    replayPercentTrace = nil
                    pendingPercentRowIndex = nil
                }

            case "valueForResult":
                if let trace = replayPercentTrace {
                    if editedRowIndex == originalIndex {
                        guard let editedSigned = TapeFormatter.parseLocaleAwareDecimal(row.calc) else {
                            continue
                        }

                        let converted = normalizeContributionForEngine(editedSigned, op: trace.pendingOperator)
                        replayEngine.replaceCurrentInput(with: converted)

                        if let percentRowIndex = pendingPercentRowIndex,
                           let base = trace.baseValue,
                           base != 0
                        {
                            var updatedPercent = (converted * 100) / base
                            if trace.pendingOperator == .subtract, updatedPercent < 0 {
                                updatedPercent *= -1
                            }
                            rebuiltRows[percentRowIndex].calc = TapeFormatter.formatDecimalForColumn(updatedPercent)
                        }

                        replayPercentTrace = PercentTrace(
                            convertedValue: converted,
                            pendingOperator: trace.pendingOperator,
                            baseValue: trace.baseValue
                        )
                    }
                    continue
                }

                guard let value = TapeFormatter.parseLocaleAwareDecimal(row.calc) else { continue }
                let formatted = TapeFormatter.formatDecimalForColumn(value)
                rebuiltRows.append(TapeRow(special: "", calc: formatted, operand: "=", annotation: row.annotation, kind: .committed))
                feedDecimal(value, to: replayEngine)

            case "result", "totalResult":
                if let trace = replayPercentTrace {
                    let signed = signedPercentContribution(trace)
                    rebuiltRows.append(
                        TapeRow(
                            special: "",
                            calc: TapeFormatter.formatDecimalForColumn(signed),
                            operand: "=",
                            kind: .committed
                        )
                    )
                    replayPercentTrace = nil
                }

                let key: ResultKey = role == "totalResult" ? .total : .enter
                let result = replayEngine.pressResult(key)
                if result.kind == .ignored {
                    continue
                }

                let op: String
                let kind: TapeRowKind
                if result.kind == .totalRecall {
                    op = "T"
                    kind = .total
                } else if key == .total {
                    op = "T"
                    kind = .total
                } else {
                    op = ""
                    kind = .result
                }

                rebuiltRows.append(
                    TapeRow(
                        special: "",
                        calc: TapeFormatter.formatDecimalForColumn(result.value),
                        operand: {
                            if kind == .result {
                                let marker = TapeFormatter.resultIndicator(for: result.value, settings: activeSettings)
                                return marker.isEmpty ? op : marker
                            }
                            return op
                        }(),
                        annotation: row.annotation,
                        kind: kind
                    )
                )
                pendingPercentRowIndex = nil

            default:
                rebuiltRows.append(row)
            }
        }

        committedRows = Array(rebuiltRows.suffix(AppStateStore.maximumTapeRows))
        replayEngine.replaceTotalizerFIFO(with: preservedFIFO)
        engine = replayEngine
    }

    public func currentPreviewValue() -> Decimal? {
        if !draftInput.isEmpty, let draftValue = TapeFormatter.parseLocaleAwareDecimal(draftInput) {
            return draftValue
        }

        for row in displayRows().reversed() {
            if row.calc.isEmpty { continue }
            if let value = TapeFormatter.parseLocaleAwareDecimal(row.calc) {
                return value
            }
        }

        return nil
    }

    public func setOperandColumnLocked(_ isLocked: Bool) {
        isOperandColumnLocked = isLocked
    }

    public func toggleVisibility() {
        guard let window else { return }
        if window.isVisible {
            if window.isKeyWindow {
                saveCurrentState(isVisible: false)
                window.orderOut(nil)
                hasInputFocus = false
                updateStatusRow()
            } else {
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                focusDraftRow()
                saveCurrentState(isVisible: true)
                updateInputFocusState()
            }
        } else {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            focusDraftRow()
            saveCurrentState(isVisible: true)
            updateInputFocusState()
        }
    }

    public func showWindow() {
        guard let window else { return }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        focusDraftRow()
        saveCurrentState(isVisible: true)
        updateInputFocusState()
    }

    public func applyMinimalBottomRightPlacement() {
        guard let window else { return }
        guard let screen = Self.resolvePreferredScreen(from: activeSettings) ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let frame = WindowPlacement.bottomFrame(on: screen, corner: activeSettings.defaultWindowCorner, size: WindowPlacement.minimumSize)
        window.setFrame(frame, display: true, animate: true)
    }

    public func reconcileScreenPlacementAfterLayoutChange() {
        guard let window else { return }
        guard let screen = Self.resolvePreferredScreen(from: activeSettings)
            ?? NSScreen.main
            ?? NSScreen.screens.first
        else {
            return
        }

        if activeSettings.floatingWindowEnabled {
            let targetFrame = frameOnScreenBottomCorner(screen: screen, currentSize: window.frame.size)
            window.setFrame(targetFrame, display: true, animate: false)
        } else {
            let targetFrame = WindowPlacement.bottomFrame(
                on: screen,
                corner: activeSettings.defaultWindowCorner,
                size: WindowPlacement.minimumSize
            )
            window.setFrame(targetFrame, display: true, animate: false)
        }

        saveCurrentState(isVisible: window.isVisible)
    }

    public func moveWindowToScreen(_ screenIndex: Int, persistPreference: Bool) {
        guard let window else { return }
        let screens = NSScreen.screens
        guard screenIndex >= 0, screenIndex < screens.count else { return }

        let targetFrame = frameOnScreenBottomCorner(screen: screens[screenIndex], currentSize: window.frame.size)
        window.setFrame(targetFrame, display: true, animate: true)

        if persistPreference {
            activeSettings.preferredScreenIndex = screenIndex
            settingsStore.saveFormattingSettings(activeSettings)
        } else {
            saveCurrentState(isVisible: window.isVisible)
        }
    }

    public func persistState() {
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    public func shutDown() {
        multiFunctionPopover.shutDown()
        helpPopover.shutDown()
        fifoMemoryPopover.shutDown()
        speechSynthesizer.stopSpeaking(at: .immediate)
    }

    public func loadPersistedVisibility() {
        let state = stateStore.load()
        let shouldShowAtLaunch: Bool
        switch activeSettings.startupMode {
        case .visible:
            shouldShowAtLaunch = true
        case .hidden:
            shouldShowAtLaunch = false
        case .default:
            shouldShowAtLaunch = state.windowVisible
        }

        if shouldShowAtLaunch {
            window?.makeKeyAndOrderFront(nil)
            focusDraftRow()
            updateInputFocusState()
            saveCurrentState(isVisible: true)
        } else {
            window?.orderOut(nil)
            hasInputFocus = false
            updateStatusRow()
            saveCurrentState(isVisible: false)
        }
    }

    public func resetRollAndPlacement() {
        committedRows = [Self.resetBaselineRow]
        draftInput = ""
        draftCursor = 0
        hasPendingLeadingNegativeSign = false
        isNoteModeActive = false
        noteEditingRow = nil
        noteOriginalText = ""
        noteDraftInput = ""
        isTextModeActive = false
        textEditingRow = nil
        textOriginalText = ""
        textDraftInput = ""
        editingCommittedRow = nil
        isEditingModeActive = false
        pendingPercentTrace = nil
        reloadTape(moveToDraft: true)
        applyMinimalBottomRightPlacement()
        saveCurrentState(isVisible: true)
    }

    private func setupView() {
        guard let contentView = window?.contentView else { return }

        let calcFont = NSFont.monospacedSystemFont(ofSize: 15, weight: .regular)
        let smallFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let operandFont = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        let textColor = NSColor(calibratedRed: 0.12, green: 0.12, blue: 0.10, alpha: 1.0)
        let paperColor = NSColor(calibratedRed: 0.98, green: 0.97, blue: 0.92, alpha: 1.0)

        tableView.headerView = nil
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.rowHeight = defaultRowHeight
        tableView.gridStyleMask = []
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.backgroundColor = paperColor
        tableView.focusRingType = .none
        tableView.selectionHighlightStyle = .none
        tableView.delegate = self
        tableView.dataSource = self
        tableView.target = self
        tableView.doubleAction = #selector(handleTableDoubleClick(_:))

        let calcCharWidth = ("0" as NSString).size(withAttributes: [.font: calcFont]).width
        let smallCharWidth = ("0" as NSString).size(withAttributes: [.font: smallFont]).width
        let specialWidth = max(30, CGFloat(specialColumnChars) * smallCharWidth + 10)
        let noteWidth = max(68, CGFloat(noteColumnChars) * smallCharWidth + 8)
        let operandWidth = max(30, CGFloat(operandColumnChars) * smallCharWidth + 8)

        let specialCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("special"))
        specialCol.width = specialWidth
        specialCol.minWidth = specialWidth
        specialCol.maxWidth = specialWidth

        let operandCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("operand"))
        operandCol.width = operandWidth
        operandCol.minWidth = operandWidth
        operandCol.maxWidth = operandWidth

        let noteCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("note"))
        noteCol.width = noteWidth
        noteCol.minWidth = noteWidth
        noteCol.maxWidth = noteWidth

        let calcCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("calc"))
        calcCol.width = max(220, CGFloat(calcColumnChars) * calcCharWidth + 24)
        calcCol.minWidth = minimumCalcColumnWidth
        calcCol.resizingMask = .autoresizingMask

        tableView.addTableColumn(specialCol)
        tableView.addTableColumn(noteCol)
        tableView.addTableColumn(calcCol)
        tableView.addTableColumn(operandCol)
        tableView.columnAutoresizingStyle = .noColumnAutoresizing
        calcTableColumn = calcCol

        tableView.onKeyEvent = { [weak self] event in
            self?.handleKeyEvent(event) ?? false
        }

        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        // Follow system scroller behavior (Finder-like): hide when not needed,
        // show when content overflows according to the preferred style.
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = paperColor
        scrollView.documentView = tableView
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.onAppearanceChanged = { [weak self] in
            self?.applyThemeColors()
        }

        statusBarView.translatesAutoresizingMaskIntoConstraints = false
        statusBarView.wantsLayer = true
        statusBarView.layer?.backgroundColor = NSColor(calibratedWhite: 1.0, alpha: 0.08).cgColor

        statusLedView.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = .monospacedSystemFont(ofSize: 11, weight: .semibold)
        statusLabel.textColor = NSColor(calibratedRed: 0.22, green: 0.20, blue: 0.16, alpha: 0.98)
        statusLabel.alignment = .right
        statusLabel.lineBreakMode = .byTruncatingHead
        statusLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        statusLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

        fifoCountLabel.translatesAutoresizingMaskIntoConstraints = false
        fifoCountLabel.font = .monospacedSystemFont(ofSize: 11, weight: .semibold)
        fifoCountLabel.textColor = NSColor(calibratedRed: 0.22, green: 0.20, blue: 0.16, alpha: 0.98)
        fifoCountLabel.alignment = .left
        fifoCountLabel.isHidden = true
        fifoCountLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        fifoCountLabel.setContentHuggingPriority(.required, for: .horizontal)

        let countWidthConstraint = fifoCountLabel.widthAnchor.constraint(equalToConstant: 0)
        countWidthConstraint.priority = .required
        fifoCountWidthConstraint = countWidthConstraint

        let statusLeadingConstraint = statusLabel.leadingAnchor.constraint(greaterThanOrEqualTo: fifoCountLabel.trailingAnchor, constant: 8)
        statusLeadingConstraint.priority = .defaultHigh

        contentView.addSubview(scrollView)
        contentView.addSubview(statusBarView)
        statusBarView.addSubview(statusLedView)
        statusBarView.addSubview(fifoCountLabel)
        statusBarView.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: contentView.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: statusBarView.topAnchor),

            statusBarView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            statusBarView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            statusBarView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            statusBarView.heightAnchor.constraint(equalToConstant: statusBarHeight),

            statusLedView.leadingAnchor.constraint(equalTo: statusBarView.leadingAnchor, constant: 8),
            statusLedView.centerYAnchor.constraint(equalTo: statusBarView.centerYAnchor),
            statusLedView.widthAnchor.constraint(equalToConstant: statusLedView.intrinsicContentSize.width),
            statusLedView.heightAnchor.constraint(equalToConstant: 8),

            fifoCountLabel.leadingAnchor.constraint(equalTo: statusLedView.trailingAnchor, constant: 6),
            fifoCountLabel.centerYAnchor.constraint(equalTo: statusBarView.centerYAnchor),
            countWidthConstraint,

            statusLeadingConstraint,
            statusLabel.centerYAnchor.constraint(equalTo: statusBarView.centerYAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: statusBarView.trailingAnchor, constant: -8)
        ])

        // Keep rendering attributes in one place for cell creation.
        calcCellFont = calcFont
        compactCellFont = smallFont
        operandCellFont = operandFont
        cellColor = textColor
        if committedRows.isEmpty {
            committedRows = [Self.resetBaselineRow]
        }
        reloadTape(moveToDraft: true)
        applyThemeColors()
        DispatchQueue.main.async { [weak self] in
            self?.updateCalcColumnWidth()
        }
    }

    private var calcCellFont: NSFont = .monospacedSystemFont(ofSize: 18, weight: .regular)
    private var compactCellFont: NSFont = .monospacedSystemFont(ofSize: 13, weight: .regular)
    private var operandCellFont: NSFont = .monospacedSystemFont(ofSize: 11, weight: .regular)
    private var cellColor: NSColor = .labelColor
    private var calcTableColumn: NSTableColumn?

    private func invalidateDisplayRowsCache() {
        cachedDisplayRows = nil
    }

    private func displayRows() -> [TapeRow] {
        if let cachedDisplayRows {
            return cachedDisplayRows
        }

        var rows = committedRows
        if isTextModeActive, textEditingRow == nil {
            rows.append(TapeRow(special: "", calc: textDraftInput, operand: "#", kind: .text))
            cachedDisplayRows = rows
            return rows
        }
        if isNoteModeActive, noteEditingRow == nil {
            rows.append(TapeRow(special: "", calc: "", operand: "", annotation: noteDraftInput, kind: .note))
            cachedDisplayRows = rows
            return rows
        }
        let draftCalc = draftInput.isEmpty ? "" : (TapeFormatter.parseLocaleAwareDecimal(draftInput).map(TapeFormatter.formatDecimalForColumn) ?? draftInput)
        rows.append(TapeRow(special: "", calc: draftCalc, operand: "", kind: .draft))
        cachedDisplayRows = rows
        return rows
    }

    private func draftRowIndex() -> Int {
        max(0, displayRows().count - 1)
    }

    private func focusDraftRow() {
        let row = draftRowIndex()
        if row >= 0 {
            let previous = markerSelectedRow
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            markerSelectedRow = row
            refreshCursorMarker(previous: previous, current: markerSelectedRow)
            window?.makeFirstResponder(tableView)
            updateInputFocusState()
            DispatchQueue.main.async { [weak self] in
                self?.scrollToBottom()
            }
        }
    }

    private func reloadTape(moveToDraft: Bool) {
        invalidateDisplayRowsCache()
        tableView.reloadData()
        adjustWindowHeight(forDisplayedRows: displayRows().count)
        updateStatusRow()
        if moveToDraft {
            focusDraftRow()
        }
    }

    private func saveCurrentState(isVisible: Bool) {
        let state = currentAppState(isVisible: isVisible)
        stateStore.save(state)
        upsertQuickContextState(currentQuickContextStateSnapshot())
        stateStore.saveQuickContextStore(quickContextStore)
    }

    private func restoreState(_ state: FastCalcAppState) {
        if activeSettings.floatingWindowEnabled, let frame = state.windowFrame {
            window?.setFrame(frame, display: false)
        } else {
            applyMinimalBottomRightPlacement()
        }

        committedRows.removeAll()
        if !state.rollText.isEmpty {
            let lines = state.rollText.split(separator: "\n", omittingEmptySubsequences: false)
            for line in lines {
                let parts = String(line).split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                let special = parts.count > 0 ? parts[0] : ""
                let calc = parts.count > 1 ? parts[1] : ""
                let operand = parts.count > 2 ? parts[2] : ""
                let annotation = parts.count > 3 ? parts[3] : ""
                let kind = parts.count > 4
                    ? TapeRowKind(rawValue: parts[4]) ?? rowKindFromStoredData(calc: calc, operand: operand)
                    : rowKindFromStoredData(calc: calc, operand: operand)
                appendCommittedRow(TapeRow(special: special, calc: calc, operand: operand, annotation: annotation, kind: kind))
            }
        }

        if committedRows.isEmpty {
            committedRows = [Self.resetBaselineRow]
        }

        draftInput = ""
        draftCursor = 0
        hasPendingLeadingNegativeSign = false
        isNoteModeActive = false
        noteEditingRow = nil
        noteOriginalText = ""
        noteDraftInput = ""
        isTextModeActive = false
        textEditingRow = nil
        textOriginalText = ""
        textDraftInput = ""
        editingCommittedRow = nil
        isEditingModeActive = false
        pendingPercentTrace = nil
        engine.replaceTotalizerFIFO(with: state.totalizerFIFO)
        recomputeCommittedRows(editedRowIndex: nil)
        reloadTape(moveToDraft: false)

        let selected = min(max(0, state.selectedLocation), max(0, displayRows().count - 1))
        if displayRows().count > 0 {
            let previous = markerSelectedRow
            tableView.selectRowIndexes(IndexSet(integer: selected), byExtendingSelection: false)
            markerSelectedRow = selected
            refreshCursorMarker(previous: previous, current: markerSelectedRow)
        }

        DispatchQueue.main.async { [weak self] in
            self?.restoreScrollPosition(state.scrollOffsetY)
        }
    }

    public func switchToQuickContext(slot: Int) {
        guard (1...AppStateStore.quickContextSlotCount).contains(slot) else { return }
        guard slot != quickContextStore.activeSlot else { return }

        saveCurrentState(isVisible: window?.isVisible ?? false)
        quickContextStore.activeSlot = slot

        let targetState = quickContextStore.slots.first(where: { $0.slot == slot }) ?? QuickContextSlotState(slot: slot)
        upsertQuickContextState(targetState)
        restoreQuickContextState(targetState)
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    public func duplicateCurrentStateIntoQuickContext(slot: Int) {
        guard (1...AppStateStore.quickContextSlotCount).contains(slot) else { return }

        let duplicatedState = currentQuickContextStateSnapshot(for: slot)
        quickContextStore.activeSlot = slot
        upsertQuickContextState(duplicatedState)
        restoreQuickContextState(duplicatedState)
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    public func clearQuickContext(slot: Int) {
        guard (1...AppStateStore.quickContextSlotCount).contains(slot) else { return }

        let clearedState = QuickContextSlotState(slot: slot)
        upsertQuickContextState(clearedState)

        if slot == quickContextStore.activeSlot {
            restoreQuickContextState(clearedState)
            saveCurrentState(isVisible: window?.isVisible ?? false)
        } else {
            stateStore.saveQuickContextStore(quickContextStore)
        }
    }

    public func activeQuickContextSlot() -> Int {
        quickContextStore.activeSlot
    }

    public func windowDidResize(_ notification: Notification) {
        guard !isAdjustingWindowHeight else { return }
        updateCalcColumnWidth()
        tableView.reloadData()
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    public func windowDidMove(_ notification: Notification) {
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    public func windowDidBecomeKey(_ notification: Notification) {
        ensureInteractiveFirstResponder()
        updateInputFocusState()
    }

    public func windowDidResignKey(_ notification: Notification) {
        hasInputFocus = false
        updateStatusRow()
    }

    private func updateInputFocusState() {
        hasInputFocus = window?.isKeyWindow ?? false
        updateStatusRow()
    }

    private func ensureInteractiveFirstResponder() {
        guard let window, window.isKeyWindow else { return }
        guard !isNoteModeActive && !isTextModeActive && !isEditingModeActive else { return }
        if window.firstResponder !== tableView {
            window.makeFirstResponder(tableView)
        }
    }

    private func updateStatusRow() {
        let snapshot = engine.snapshot()
        let fifoCount = snapshot.totalizerFIFO.count
        let gtText = TapeFormatter.formatDecimalForColumn(snapshot.totalizer, settings: activeSettings)
        let hasQueuedFIFO = fifoCount > 0

        statusLedView.setActiveSlot(activeQuickContextSlot(), isFocused: hasInputFocus)

        if hasQueuedFIFO {
            fifoCountLabel.stringValue = String(fifoCount)
            fifoCountLabel.isHidden = false
            fifoCountWidthConstraint?.constant = max(18, fifoCountLabel.intrinsicContentSize.width)
        } else {
            fifoCountLabel.stringValue = ""
            fifoCountLabel.isHidden = true
            fifoCountWidthConstraint?.constant = 0
        }

        if fifoCount == 0, snapshot.totalizer == 0 {
            statusLabel.stringValue = ""
        } else {
            statusLabel.stringValue = L10n.Roll.statusGrandTotal(gtText)
        }
        window?.alphaValue = hasInputFocus ? activeAlpha : inactiveAlpha
    }

    private func currentAppState(isVisible: Bool) -> FastCalcAppState {
        let snapshot = engine.snapshot()
        let frameToPersist: NSRect? = activeSettings.floatingWindowEnabled ? window?.frame : nil

        return FastCalcAppState(
            rollText: serializedRollText(from: committedRows),
            selectedLocation: tableView.selectedRow,
            scrollOffsetY: scrollView.contentView.bounds.origin.y,
            windowFrame: frameToPersist,
            windowVisible: isVisible,
            totalizerFIFO: snapshot.totalizerFIFO
        )
    }

    private func currentQuickContextState() -> QuickContextSlotState {
        quickContextStore.slots.first(where: { $0.slot == quickContextStore.activeSlot })
            ?? QuickContextSlotState(slot: quickContextStore.activeSlot)
    }

    private func currentQuickContextStateSnapshot(for slot: Int? = nil) -> QuickContextSlotState {
        let snapshot = engine.snapshot()

        return QuickContextSlotState(
            slot: slot ?? quickContextStore.activeSlot,
            rollText: serializedRollText(from: committedRows),
            selectedLocation: tableView.selectedRow,
            scrollOffsetY: scrollView.contentView.bounds.origin.y,
            totalizerFIFO: snapshot.totalizerFIFO,
            draftInput: draftInput,
            draftCursor: draftCursor,
            hasPendingLeadingNegativeSign: hasPendingLeadingNegativeSign,
            isNoteModeActive: isNoteModeActive,
            noteEditingRow: noteEditingRow,
            noteOriginalText: noteOriginalText,
            noteDraftInput: noteDraftInput,
            isTextModeActive: isTextModeActive,
            textEditingRow: textEditingRow,
            textOriginalText: textOriginalText,
            textDraftInput: textDraftInput,
            pendingPercentTrace: pendingPercentTrace.map {
                QuickContextPercentTrace(
                    convertedValue: $0.convertedValue,
                    pendingOperator: $0.pendingOperator,
                    baseValue: $0.baseValue
                )
            }
        )
    }

    private func upsertQuickContextState(_ state: QuickContextSlotState) {
        if let existingIndex = quickContextStore.slots.firstIndex(where: { $0.slot == state.slot }) {
            quickContextStore.slots[existingIndex] = state
        } else {
            quickContextStore.slots.append(state)
            quickContextStore.slots.sort(by: { $0.slot < $1.slot })
        }
    }

    private func restoreQuickContextState(_ state: QuickContextSlotState) {
        var baseState = state.appState
        let persistedState = stateStore.load()
        baseState.windowFrame = persistedState.windowFrame
        baseState.windowVisible = persistedState.windowVisible
        restoreState(baseState)

        draftInput = state.draftInput
        draftCursor = min(max(0, state.draftCursor), draftInput.count)
        hasPendingLeadingNegativeSign = state.hasPendingLeadingNegativeSign
        isNoteModeActive = state.isNoteModeActive
        noteEditingRow = state.noteEditingRow
        noteOriginalText = state.noteOriginalText
        noteDraftInput = state.noteDraftInput
        isTextModeActive = state.isTextModeActive
        textEditingRow = state.textEditingRow
        textOriginalText = state.textOriginalText
        textDraftInput = state.textDraftInput
        pendingPercentTrace = state.pendingPercentTrace.map {
            PercentTrace(
                convertedValue: $0.convertedValue,
                pendingOperator: $0.pendingOperator,
                baseValue: $0.baseValue
            )
        }
        editingCommittedRow = nil
        isEditingModeActive = false

        engine.replaceTotalizerFIFO(with: state.totalizerFIFO)
        recomputeCommittedRows(editedRowIndex: nil)
        replayDraftIntoEngineIfNeeded()
        reloadTape(moveToDraft: false)

        let selected = min(max(0, state.selectedLocation), max(0, displayRows().count - 1))
        if displayRows().count > 0 {
            let previous = markerSelectedRow
            tableView.selectRowIndexes(IndexSet(integer: selected), byExtendingSelection: false)
            markerSelectedRow = selected
            refreshCursorMarker(previous: previous, current: markerSelectedRow)
        }

        DispatchQueue.main.async { [weak self] in
            self?.restoreScrollPosition(state.scrollOffsetY)
        }
    }

    private func serializedRollText(from rows: [TapeRow]) -> String {
        rows
            .suffix(AppStateStore.maximumTapeRows)
            .map { "\($0.special)\t\($0.calc)\t\($0.operand)\t\($0.annotation)\t\($0.kind.rawValue)" }
            .joined(separator: "\n")
    }

    private func trimCommittedRows() {
        guard committedRows.count > AppStateStore.maximumTapeRows else { return }
        committedRows.removeFirst(committedRows.count - AppStateStore.maximumTapeRows)
    }

    private func appendCommittedRow(_ row: TapeRow) {
        committedRows.append(row)
        trimCommittedRows()
    }

    private func appendCommittedRows(_ rows: [TapeRow]) {
        guard !rows.isEmpty else { return }
        committedRows.append(contentsOf: rows)
        trimCommittedRows()
    }

    private func restoreScrollPosition(_ scrollOffsetY: Double) {
        guard let documentView = scrollView.documentView else { return }
        let maxOffset = max(0, documentView.bounds.height - scrollView.contentView.bounds.height)
        let clampedOffset = min(max(0, CGFloat(scrollOffsetY)), maxOffset)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: clampedOffset))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private var isDarkModeEnabled: Bool {
        let appearance = window?.effectiveAppearance ?? scrollView.effectiveAppearance
        return appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private func applyThemeColors() {
        let mainBackground: NSColor
        let paperBackground: NSColor
        let statusTextColor: NSColor
        let rowTextColor: NSColor
        let statusBarBackground: NSColor

        if isDarkModeEnabled {
            let darkMain = NSColor(calibratedRed: 80.0 / 255.0, green: 75.0 / 255.0, blue: 51.0 / 255.0, alpha: 1.0)
            mainBackground = darkMain
            paperBackground = darkMain
            statusTextColor = NSColor(calibratedWhite: 0.93, alpha: 0.98)
            rowTextColor = NSColor(calibratedWhite: 0.92, alpha: 1.0)
            statusBarBackground = NSColor(calibratedWhite: 1.0, alpha: 0.14)
        } else {
            mainBackground = NSColor(calibratedRed: 0.97, green: 0.95, blue: 0.90, alpha: 1.0)
            paperBackground = NSColor(calibratedRed: 0.98, green: 0.97, blue: 0.92, alpha: 1.0)
            statusTextColor = NSColor(calibratedRed: 0.22, green: 0.20, blue: 0.16, alpha: 0.98)
            rowTextColor = NSColor(calibratedRed: 0.12, green: 0.12, blue: 0.10, alpha: 1.0)
            statusBarBackground = NSColor(calibratedWhite: 1.0, alpha: 0.08)
        }

        window?.backgroundColor = mainBackground
        scrollView.backgroundColor = paperBackground
        tableView.backgroundColor = paperBackground
        statusBarView.layer?.backgroundColor = statusBarBackground.cgColor

        statusLabel.textColor = statusTextColor
        fifoCountLabel.textColor = statusTextColor
        cellColor = rowTextColor

        tableView.reloadData()
        updateStatusRow()
    }

    private var separatorRowBaseColor: NSColor {
        if isDarkModeEnabled {
            // Darker than the window base to keep total separators readable in dark mode.
            return NSColor(calibratedRed: 0.23, green: 0.21, blue: 0.15, alpha: 0.56)
        }
        return NSColor(calibratedRed: 0.90, green: 0.86, blue: 0.78, alpha: 0.35)
    }

    private var separatorRowTextColor: NSColor {
        if isDarkModeEnabled {
            return NSColor(calibratedWhite: 0.86, alpha: 0.88)
        }
        return NSColor(calibratedWhite: 0.22, alpha: 0.72)
    }

    private var confirmedRowTextColor: NSColor {
        if isDarkModeEnabled {
            return NSColor(calibratedWhite: 0.90, alpha: 1.0)
        }
        return NSColor(calibratedWhite: 0.22, alpha: 1.0)
    }

    private func updateCalcColumnWidth() {
        guard let col = calcTableColumn else { return }
        let available = scrollView.contentSize.width
        let fixed = tableView.tableColumns.filter { $0 !== col }.reduce(0) { $0 + $1.width }
        let spacing = CGFloat(tableView.tableColumns.count - 1) * tableView.intercellSpacing.width
        let remaining = available - fixed - spacing - operandRightPadding
        let newWidth = max(col.minWidth, remaining)
        if abs(col.width - newWidth) > 0.5 {
            col.width = newWidth
        }
    }

    private func markerHighlightColor(for row: TapeRow, index: Int) -> NSColor {
        let isEditableValue = index == draftRowIndex() || isEditableOperandRow(index: index)
        if isEditableValue {
            if let value = TapeFormatter.parseLocaleAwareDecimal(row.calc), value < 0 {
                return NSColor(calibratedRed: 1.0, green: 0.62, blue: 0.62, alpha: 0.24)
            }
            return NSColor(calibratedRed: 0.68, green: 0.93, blue: 0.68, alpha: 0.26)
        }
        return NSColor(calibratedRed: 0.60, green: 0.82, blue: 1.0, alpha: 0.24)
    }

    private func refreshCursorMarker(previous: Int, current: Int) {
        let allColumns = tableView.tableColumns.indices
        guard !allColumns.isEmpty else {
            tableView.reloadData()
            return
        }

        var rows = IndexSet()
        if previous >= 0 {
            rows.insert(previous)
        }
        if current >= 0 {
            rows.insert(current)
        }

        if rows.isEmpty {
            return
        }

        tableView.reloadData(forRowIndexes: rows, columnIndexes: IndexSet(allColumns))
    }

    private func sanitizeNoteText(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\t", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }

    private func sanitizeTextRowInput(_ raw: String) -> String {
        let linear = raw
            .replacingOccurrences(of: "\t", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
        let scalars = linear.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        return String(String.UnicodeScalarView(scalars))
    }

    private func pasteNumericFromClipboardIfAvailable() -> Bool {
        guard !isNoteModeActive, !isTextModeActive, !isEditingModeActive else { return false }
        guard let raw = NSPasteboard.general.string(forType: .string) else { return false }

        let normalized = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{00A0}", with: "")
            .replacingOccurrences(of: " ", with: "")

        guard normalized.count <= maxNumericInputCharacters,
              let value = TapeFormatter.parseLocaleAwareDecimal(normalized)
        else {
            return false
        }

        engine.replaceCurrentInput(with: value)
        let plain = NSDecimalNumber(decimal: value).stringValue
        draftInput = plain.replacingOccurrences(of: ".", with: ",")
        draftCursor = draftInput.count
        hasPendingLeadingNegativeSign = draftInput == "-"
        pendingPercentTrace = nil

        reloadTape(moveToDraft: true)
        saveCurrentState(isVisible: window?.isVisible ?? false)
        return true
    }

    private func hasActiveCalculation() -> Bool {
        let snapshot = engine.snapshot()
        return !draftInput.isEmpty || snapshot.pendingOperator != nil || pendingPercentTrace != nil
    }

    private func toggleNoteMode() {
        if isTextModeActive {
            NSSound.beep()
            return
        }

        if isNoteModeActive {
            commitAndExitNoteMode()
            return
        }

        let selected = tableView.selectedRow
        if selected >= 0, selected < committedRows.count {
            isNoteModeActive = true
            noteEditingRow = selected
            noteOriginalText = committedRows[selected].annotation
            noteDraftInput = ""
            reloadTape(moveToDraft: false)
            focusNoteEditor()
            saveCurrentState(isVisible: window?.isVisible ?? false)
            return
        }

        guard selected == draftRowIndex(), !hasActiveCalculation() else {
            NSSound.beep()
            return
        }

        isNoteModeActive = true
        noteEditingRow = nil
        noteOriginalText = ""
        noteDraftInput = ""
        reloadTape(moveToDraft: true)
        focusNoteEditor()
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func toggleTextMode() {
        if isNoteModeActive || isEditingModeActive {
            NSSound.beep()
            return
        }

        if isTextModeActive {
            commitAndExitTextMode()
            return
        }

        if TapeFormatter.parseLocaleAwareDecimal(draftInput) != nil {
            NSSound.beep()
            return
        }

        let selected = tableView.selectedRow
        if selected >= 0, selected < committedRows.count, classifyRowRole(committedRows[selected]) == "textRow" {
            isTextModeActive = true
            textEditingRow = selected
            textOriginalText = committedRows[selected].calc
            textDraftInput = ""
            reloadTape(moveToDraft: false)
            focusTextEditor()
            saveCurrentState(isVisible: window?.isVisible ?? false)
            return
        }

        let selectedIsResetRow = selected >= 0
            && selected < committedRows.count
            && classifyRowRole(committedRows[selected]) == "reset"

        guard selected == draftRowIndex() || (selectedIsResetRow && !hasActiveCalculation()) else {
            NSSound.beep()
            return
        }

        isTextModeActive = true
        textEditingRow = nil
        textOriginalText = ""
        textDraftInput = ""
        reloadTape(moveToDraft: true)
        focusTextEditor()
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func syncTextEditorTextToModel() {
        if let row = textEditingRow, row >= 0, row < committedRows.count {
            let calcColumn = tableView.column(withIdentifier: NSUserInterfaceItemIdentifier("calc"))
            if calcColumn >= 0,
               let cell = tableView.view(atColumn: calcColumn, row: row, makeIfNecessary: false) as? NSTableCellView,
               let value = cell.textField?.stringValue
            {
                committedRows[row].calc = String(sanitizeTextRowInput(value).prefix(maxTextRowCharacters))
            }
            return
        }

        let draftRow = draftRowIndex()
        let calcColumn = tableView.column(withIdentifier: NSUserInterfaceItemIdentifier("calc"))
        if calcColumn >= 0,
           draftRow >= 0,
           let cell = tableView.view(atColumn: calcColumn, row: draftRow, makeIfNecessary: false) as? NSTableCellView,
           let value = cell.textField?.stringValue
        {
            textDraftInput = String(sanitizeTextRowInput(value).prefix(maxTextRowCharacters))
        }
    }

    private func focusTextEditor() {
        guard isTextModeActive else { return }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }

            let targetRow: Int
            if let row = self.textEditingRow, row >= 0, row < self.committedRows.count {
                targetRow = row
            } else {
                targetRow = self.draftRowIndex()
            }

            let calcColumn = self.tableView.column(withIdentifier: NSUserInterfaceItemIdentifier("calc"))
            guard calcColumn >= 0,
                  let cell = self.tableView.view(atColumn: calcColumn, row: targetRow, makeIfNecessary: false) as? NSTableCellView,
                  let field = cell.textField
            else {
                return
            }

            self.window?.makeFirstResponder(field)
            if let editor = field.currentEditor() {
                let length = (field.stringValue as NSString).length
                editor.selectedRange = NSRange(location: length, length: 0)
            }
        }
    }

    private func commitAndExitTextMode() {
        guard isTextModeActive else { return }
        let editedRow = textEditingRow

        syncTextEditorTextToModel()

        if let row = textEditingRow, row >= 0, row < committedRows.count {
            let sanitized = sanitizeTextRowInput(committedRows[row].calc)
            committedRows[row].calc = String(sanitized.prefix(maxTextRowCharacters))
            committedRows[row].operand = "#"
            committedRows[row].kind = .text
        } else {
            let sanitized = sanitizeTextRowInput(textDraftInput).trimmingCharacters(in: .whitespacesAndNewlines)
            if !sanitized.isEmpty {
                appendCommittedRow(TapeRow(special: "", calc: String(sanitized.prefix(maxTextRowCharacters)), operand: "#", kind: .text))
            }
        }

        isTextModeActive = false
        textEditingRow = nil
        textOriginalText = ""
        textDraftInput = ""

        if let editedRow, editedRow >= 0, editedRow < committedRows.count {
            reloadTape(moveToDraft: false)
            tableView.selectRowIndexes(IndexSet(integer: editedRow), byExtendingSelection: false)
            tableView.scrollRowToVisible(editedRow)
            window?.makeFirstResponder(tableView)
        } else {
            reloadTape(moveToDraft: true)
        }
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func cancelAndExitTextMode() {
        guard isTextModeActive else { return }
        let editedRow = textEditingRow

        if let row = textEditingRow, row >= 0, row < committedRows.count {
            committedRows[row].calc = textOriginalText
        }

        isTextModeActive = false
        textEditingRow = nil
        textOriginalText = ""
        textDraftInput = ""

        if let editedRow, editedRow >= 0, editedRow < committedRows.count {
            reloadTape(moveToDraft: false)
            tableView.selectRowIndexes(IndexSet(integer: editedRow), byExtendingSelection: false)
            tableView.scrollRowToVisible(editedRow)
            window?.makeFirstResponder(tableView)
        } else {
            reloadTape(moveToDraft: true)
        }
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func handleTextModeKeyEvent(_ event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case 53: // escape
            cancelAndExitTextMode()
            return true
        case 36, 76: // enter
            commitAndExitTextMode()
            return true
        default:
            break
        }
        return false
    }

    private func syncNoteEditorTextToModel() {
        if let row = noteEditingRow, row >= 0, row < committedRows.count {
            let targetColumn = tableView.column(withIdentifier: NSUserInterfaceItemIdentifier("note"))
            if targetColumn >= 0,
               let cell = tableView.view(atColumn: targetColumn, row: row, makeIfNecessary: false) as? NSTableCellView,
               let value = cell.textField?.stringValue
            {
                committedRows[row].annotation = String(sanitizeNoteText(value).prefix(maxInlineNoteCharacters))
            }
            return
        }

        let draftRow = draftRowIndex()
        let noteColumn = tableView.column(withIdentifier: NSUserInterfaceItemIdentifier("note"))
        if noteColumn >= 0,
           draftRow >= 0,
           let cell = tableView.view(atColumn: noteColumn, row: draftRow, makeIfNecessary: false) as? NSTableCellView,
           let value = cell.textField?.stringValue
        {
            noteDraftInput = String(sanitizeNoteText(value).prefix(maxInlineNoteCharacters))
        }
    }

    private func focusNoteEditor() {
        guard isNoteModeActive else { return }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }

            let targetRow: Int
            let targetColumnId: String
            if let row = self.noteEditingRow, row >= 0, row < self.committedRows.count {
                targetRow = row
                targetColumnId = "note"
            } else {
                targetRow = self.draftRowIndex()
                targetColumnId = "note"
            }

            let targetColumn = self.tableView.column(withIdentifier: NSUserInterfaceItemIdentifier(targetColumnId))
            guard targetColumn >= 0,
                  let cell = self.tableView.view(atColumn: targetColumn, row: targetRow, makeIfNecessary: false) as? NSTableCellView,
                  let field = cell.textField
            else {
                return
            }

            self.window?.makeFirstResponder(field)
            if let editor = field.currentEditor() {
                let length = (field.stringValue as NSString).length
                editor.selectedRange = NSRange(location: length, length: 0)
            }
        }
    }

    private func commitAndExitNoteMode() {
        guard isNoteModeActive else { return }
        let editedRow = noteEditingRow

        syncNoteEditorTextToModel()

        if let row = noteEditingRow, row >= 0, row < committedRows.count {
            let sanitized = sanitizeNoteText(committedRows[row].annotation)
            committedRows[row].annotation = String(sanitized.prefix(maxInlineNoteCharacters))
        } else {
            let sanitized = sanitizeNoteText(noteDraftInput).trimmingCharacters(in: .whitespacesAndNewlines)
            if !sanitized.isEmpty {
                appendCommittedRow(TapeRow(special: "", calc: "", operand: "", annotation: String(sanitized.prefix(maxInlineNoteCharacters)), kind: .note))
            }
        }

        isNoteModeActive = false
        noteEditingRow = nil
        noteOriginalText = ""
        noteDraftInput = ""

        if let editedRow, editedRow >= 0, editedRow < committedRows.count {
            reloadTape(moveToDraft: false)
            tableView.selectRowIndexes(IndexSet(integer: editedRow), byExtendingSelection: false)
            tableView.scrollRowToVisible(editedRow)
            window?.makeFirstResponder(tableView)
        } else {
            reloadTape(moveToDraft: true)
        }
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func cancelAndExitNoteMode() {
        guard isNoteModeActive else { return }
        let editedRow = noteEditingRow

        if let row = noteEditingRow, row >= 0, row < committedRows.count {
            committedRows[row].annotation = noteOriginalText
        }

        isNoteModeActive = false
        noteEditingRow = nil
        noteOriginalText = ""
        noteDraftInput = ""

        if let editedRow, editedRow >= 0, editedRow < committedRows.count {
            reloadTape(moveToDraft: false)
            tableView.selectRowIndexes(IndexSet(integer: editedRow), byExtendingSelection: false)
            tableView.scrollRowToVisible(editedRow)
            window?.makeFirstResponder(tableView)
        } else {
            reloadTape(moveToDraft: true)
        }
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func handleNoteModeKeyEvent(_ event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case 53: // escape
            cancelAndExitNoteMode()
            return true
        case 36, 76: // enter
            commitAndExitNoteMode()
            return true
        default:
            break
        }
        return false
    }

    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        if fifoMemoryPopover.isShown {
            if Int(event.keyCode) == 53 {
                fifoMemoryPopover.close()
            }
            return true
        }

        if event.modifierFlags.contains(.command),
           let chars = event.charactersIgnoringModifiers?.lowercased(),
           chars == "z"
        {
            handleUndoAfterFullClear()
            return true
        }

        if event.modifierFlags.contains(.command),
           let chars = event.charactersIgnoringModifiers?.lowercased(),
           chars == "v"
        {
            return pasteNumericFromClipboardIfAvailable()
        }

        if event.modifierFlags.contains(.command),
           let chars = event.charactersIgnoringModifiers,
           chars.count == 1,
           let digit = chars.first?.wholeNumberValue,
           (1...AppStateStore.quickContextSlotCount).contains(digit)
        {
            if event.modifierFlags.contains(.option) {
                duplicateCurrentStateIntoQuickContext(slot: digit)
            } else {
                switchToQuickContext(slot: digit)
            }
            return true
        }

        // Let standard command shortcuts (for example Cmd+S/Cmd+O) propagate to menu handlers.
        if event.modifierFlags.contains(.command) {
            return false
        }

        if multiFunctionPopover.isShown {
            return multiFunctionPopover.handleKeyboardEvent(event)
        }

        if helpPopover.isShown {
            if Int(event.keyCode) == 53 || event.charactersIgnoringModifiers?.lowercased() == MultiFunctionTrigger.h.rawValue {
                helpPopover.close()
                return true
            }
            return true
        }

        if event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
           let triggerChar = event.charactersIgnoringModifiers?.lowercased(),
           triggerChar == MultiFunctionTrigger.h.rawValue
        {
            presentHelpPopover()
            return true
        }

        if event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
           let triggerChar = event.charactersIgnoringModifiers?.lowercased(),
           (triggerChar == MultiFunctionTrigger.p.rawValue || triggerChar == MultiFunctionTrigger.f.rawValue)
        {
            let trigger: MultiFunctionTrigger = triggerChar == MultiFunctionTrigger.f.rawValue ? .f : .p
            presentMultiFunctionPopover(for: trigger)
            return true
        }

        if let rawChars = event.characters, rawChars.contains("%") {
            handlePercent()
            return true
        }

        if let rawChars = event.characters, rawChars.contains("#") {
            toggleTextMode()
            return true
        }

        if event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
           let rawChars = event.charactersIgnoringModifiers?.lowercased(),
           rawChars.contains("s"),
           !isNoteModeActive,
           !isTextModeActive,
           !isEditingModeActive
        {
            speakSelectedNumericValue()
            return true
        }

        if isNoteModeActive {
            if handleNoteModeKeyEvent(event) {
                return true
            }
        }

        if isTextModeActive {
            if handleTextModeKeyEvent(event) {
                return true
            }
        }

        if isEditingModeActive {
            switch Int(event.keyCode) {
            case 36, 76:
                commitEditingValue()
                return true
            case 53: // escape
                cancelEditingValue()
                return true
            default:
                break
            }
        }

        switch Int(event.keyCode) {
        case 126: // up
            moveSelectionVertically(-1)
            return true
        case 125: // down
            moveSelectionVertically(1)
            return true
        case 116: // page up
            moveSelectionByPage(-1)
            return true
        case 121: // page down
            moveSelectionByPage(1)
            return true
        case 123: // left
            moveDraftCursor(-1)
            return true
        case 124: // right
            moveDraftCursor(1)
            return true
        case 115: // home
            moveSelectionToBoundary(first: true)
            return true
        case 119: // end
            moveSelectionToBoundary(first: false)
            return true
        case 51: // backspace
            handleBackspace()
            return true
        case 117: // forward delete
            let forceResetPlacement = event.modifierFlags.contains(.option)
            handleDelete(forceResetPlacement: forceResetPlacement)
            return true
        case 36, 76: // enter
            let snapshot = engine.snapshot()
            let hasActiveCalculation = !draftInput.isEmpty || snapshot.pendingOperator != nil || pendingPercentTrace != nil
            if !hasActiveCalculation,
               let selected = tableView.selectedRow as Int?,
               isEditableOperandRow(index: selected)
            {
                beginEditingCommittedRow(selected)
                return true
            }
            handleResult(.enter)
            return true
        case 53: // escape
            onEscapeFocusReturnRequested?()
            return true
        default:
            break
        }

        guard let chars = event.charactersIgnoringModifiers, !chars.isEmpty else {
            return false
        }

        for ch in chars {
            if ch == "n" || ch == "N" {
                toggleNoteMode()
                continue
            }
            if ch == "=" {
                handleResult(.equals)
                continue
            }
            if ch == "%" {
                handlePercent()
                continue
            }
            if ch == "t" || ch == "T" {
                handleResult(.total)
                continue
            }
            if ch == "m" || ch == "M" {
                handleStoreTotalizerInFIFO()
                continue
            }
            if ch == "r" || ch == "R" {
                let disallowedModifiers: NSEvent.ModifierFlags = [.command, .control]
                if event.modifierFlags.intersection(disallowedModifiers).isEmpty {
                    if event.modifierFlags.contains(.option) {
                        presentFIFOMemoryPopover()
                    } else {
                        handleRecallFromFIFO()
                    }
                }
                continue
            }
            if "+-*/^xXdD".contains(ch) {
                handleOperator(ch)
                continue
            }
            if "0123456789,.".contains(ch) {
                handleDigitLike(ch)
                continue
            }
        }

        return true
    }

    private func presentFIFOMemoryPopover() {
        let values = normalizedFIFOValues()
        fifoMemoryPopover.show(
            values: values,
            formatter: { [weak self] value in
                guard let self else {
                    return NSDecimalNumber(decimal: value).stringValue
                }
                return TapeFormatter.formatDecimalForColumn(value, settings: self.activeSettings)
            },
            relativeTo: fifoMemoryPopoverAnchorRect(),
            of: statusBarView
        )
    }

    private func fifoMemoryPopoverAnchorRect() -> NSRect {
        if !fifoCountLabel.isHidden {
            return fifoCountLabel.frame.insetBy(dx: -4, dy: -2)
        }
        return statusLedView.frame.insetBy(dx: -4, dy: -2)
    }

    private func handleStoreTotalizerInFIFO() {
        if let selectedValue = selectedCommittedNumericValue() {
            _ = engine.enqueueValueInFIFO(selectedValue)
        } else if engine.enqueueTotalizerIfNeeded() == nil {
            return
        }
        pendingPercentTrace = nil
        hasPendingLeadingNegativeSign = false
        updateStatusRow()
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func configureMultiFunctionPopover() {
        multiFunctionPopover.onSelectAction = { [weak self] action in
            self?.applyMultiFunctionActionSelection(action)
        }
        multiFunctionPopover.onDismiss = { [weak self] in
            guard let self else { return }
            self.activeMultiFunctionTrigger = nil
            self.window?.makeFirstResponder(self.tableView)
        }
    }

    private func configureFIFOMemoryPopover() {
        fifoMemoryPopover.onDismiss = { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self.tableView)
        }

        fifoMemoryPopover.onKeyAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case .loadSumIntoDraft:
                self.loadFIFOSumIntoDraft()
            case .expandAsAddition:
                self.expandFIFOAsAdditionCalculation()
            case .loadAverageIntoDraft:
                self.loadFIFOAverageIntoDraft()
            }
        }
    }

    private func normalizedForActiveSettings(_ value: Decimal) -> Decimal {
        TapeFormatter.normalizeForComputation(value, settings: activeSettings)
    }

    private func normalizedFIFOValues() -> [Decimal] {
        engine.snapshot().totalizerFIFO.map(normalizedForActiveSettings)
    }

    private func setDraftFromDecimal(_ value: Decimal) {
        let normalized = normalizedForActiveSettings(value)
        engine.replaceCurrentInput(with: normalized)
        let plain = NSDecimalNumber(decimal: normalized).stringValue
        draftInput = plain.replacingOccurrences(of: ".", with: ",")
        draftCursor = draftInput.count
        hasPendingLeadingNegativeSign = draftInput == "-"
    }

    private func loadDecimalIntoDraftAndRefresh(_ value: Decimal) {
        pendingPercentTrace = nil
        hasPendingLeadingNegativeSign = false
        setDraftFromDecimal(value)
        reloadTape(moveToDraft: true)
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func fifoAggregateSum(_ values: [Decimal]) -> Decimal {
        values.reduce(Decimal(0), +)
    }

    private func fifoAggregateAverage(_ values: [Decimal]) -> Decimal {
        guard !values.isEmpty else { return 0 }
        let sum = fifoAggregateSum(values)
        let lhs = NSDecimalNumber(decimal: sum)
        let rhs = NSDecimalNumber(value: values.count)
        return lhs.dividing(by: rhs).decimalValue
    }

    private func loadFIFOSumIntoDraft() {
        let values = normalizedFIFOValues()
        guard !values.isEmpty else {
            NSSound.beep()
            return
        }
        loadDecimalIntoDraftAndRefresh(fifoAggregateSum(values))
    }

    private func loadFIFOAverageIntoDraft() {
        let values = normalizedFIFOValues()
        guard !values.isEmpty else {
            NSSound.beep()
            return
        }
        loadDecimalIntoDraftAndRefresh(fifoAggregateAverage(values))
    }

    private func expandFIFOAsAdditionCalculation() {
        let fifoValues = engine.snapshot().totalizerFIFO
        guard !fifoValues.isEmpty else {
            NSSound.beep()
            return
        }

        let normalizedValues = fifoValues.map(normalizedForActiveSettings)
        let preservedFIFO = fifoValues

        engine = CalculatorEngine()
        engine.replaceTotalizerFIFO(with: preservedFIFO)

        pendingPercentTrace = nil
        hasPendingLeadingNegativeSign = false
        draftInput = ""
        draftCursor = 0

        if committedRows.last.map(classifyRowRole) != "reset" {
            appendCommittedRow(Self.resetBaselineRow)
        }

        setDraftFromDecimal(normalizedValues[0])

        for value in normalizedValues.dropFirst() {
            if value < 0 {
                handleOperator("-")
                setDraftFromDecimal(-value)
            } else {
                handleOperator("+")
                setDraftFromDecimal(value)
            }
        }

        handleResult(.equals)
    }

    private func canHandleMultiFunctionTrigger() -> Bool {
        canHandleMultiFunctionTrigger(for: .p)
    }

    private func canHandleMultiFunctionTrigger(for trigger: MultiFunctionTrigger) -> Bool {
        guard !isNoteModeActive && !isTextModeActive && !isEditingModeActive else {
            return false
        }

        if trigger == .h {
            return true
        }

        guard !draftInput.isEmpty else { return false }
        return TapeFormatter.parseLocaleAwareDecimal(draftInput) != nil
    }

    private func presentMultiFunctionPopover(for trigger: MultiFunctionTrigger) {
        guard canHandleMultiFunctionTrigger(for: trigger) else {
            NSSound.beep()
            return
        }
        activeMultiFunctionTrigger = trigger

        let actionSet: MultiFunctionActionSet
        switch trigger {
        case .p:
            actionSet = .pMVP
        case .f:
            let configuredFunctions = settingsStore.loadFormattingSettings().userFunctions
            guard !configuredFunctions.isEmpty else {
                NSSound.beep()
                return
            }
            actionSet = .fActions(configuredFunctions)
        case .h:
            return
        }

        let visibleRect = tableView.visibleRect
        let draftRow = draftRowIndex()
        let draftRowRect = tableView.rect(ofRow: draftRow)
        let calcColumn = tableView.column(withIdentifier: NSUserInterfaceItemIdentifier("calc"))

        let anchorX: CGFloat
        if calcColumn >= 0 {
            let calcCellRect = tableView.frameOfCell(atColumn: calcColumn, row: draftRow)
            anchorX = min(max(visibleRect.minX + 8, calcCellRect.maxX - 12), visibleRect.maxX - 8)
        } else {
            anchorX = max(8, visibleRect.maxX - 24)
        }

        let verticalNudgeUp: CGFloat = 7
        let proposedY = (draftRowRect.isEmpty ? visibleRect.midY : draftRowRect.midY) - verticalNudgeUp
        let anchorY = min(max(visibleRect.minY + 12, proposedY), visibleRect.maxY - 12)
        let anchorRect = NSRect(x: anchorX, y: anchorY, width: 1, height: 1)
        multiFunctionPopover.show(actionSet: actionSet, relativeTo: anchorRect, of: tableView)
    }

    private func presentHelpPopover() {
        if helpPopover.isShown {
            helpPopover.close()
            return
        }

        let helpContent = MultiFunctionActionSet.localizedHelpContent()

        let visibleRect = tableView.visibleRect
        let anchorRect = NSRect(
            x: visibleRect.maxX - 2,
            y: visibleRect.midY,
            width: 1,
            height: 1
        )
        helpPopover.show(title: helpContent.title, lines: helpContent.lines, relativeTo: anchorRect, of: tableView)
    }

    private func applyMultiFunctionActionSelection(_ action: String) {
        pendingPercentTrace = nil
        hasPendingLeadingNegativeSign = false

        if let functionID = MultiFunctionActionKey.customFunctionID(from: action) {
            applyUserDefinedFunction(functionID: functionID)
            return
        }

        switch action {
        case MultiFunctionActionKey.square:
            applyImmediatePower(exponent: 2)
        case MultiFunctionActionKey.cube:
            applyImmediatePower(exponent: 3)
        case MultiFunctionActionKey.powerN:
            _ = commitPowerOperator()
        case MultiFunctionActionKey.squareRoot:
            applyImmediateSquareRoot()
        default:
            NSSound.beep()
        }
    }

    private func applyUserDefinedFunction(functionID: String) {
        let settings = settingsStore.loadFormattingSettings()
        guard let function = settings.userFunctions.first(where: { $0.id == functionID }) else {
            NSSound.beep()
            return
        }

        guard let inputValue = TapeFormatter.parseLocaleAwareDecimal(draftInput) else {
            NSSound.beep()
            return
        }

        if function.resultOnly {
            guard let resultValue = evaluateUserFunction(function.expression, input: inputValue) else {
                NSSound.beep()
                return
            }

            engine.replaceCurrentInput(with: resultValue)
            let plain = NSDecimalNumber(decimal: resultValue).stringValue
            draftInput = plain.replacingOccurrences(of: ".", with: ",")
            draftCursor = draftInput.count
            reloadTape(moveToDraft: true)
            saveCurrentState(isVisible: window?.isVisible ?? false)
            return
        }

        guard replayUserFunction(function.expression, input: inputValue) else {
            NSSound.beep()
            return
        }

        if !function.note.isEmpty,
           let lastIndex = committedRows.indices.last
        {
            let role = classifyRowRole(committedRows[lastIndex])
            if role == "result" || role == "totalResult" {
                committedRows[lastIndex].annotation = String(function.note.prefix(maxInlineNoteCharacters))
            }
        }

        reloadTape(moveToDraft: true)
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func replayUserFunction(_ expression: String, input: Decimal) -> Bool {
        let inputLiteral = NSDecimalNumber(decimal: input).stringValue.replacingOccurrences(of: ".", with: ",")
        guard let replayExpression = makeReplayExpression(from: expression, inputLiteral: inputLiteral) else {
            return false
        }

        draftInput = ""
        draftCursor = 0
        hasPendingLeadingNegativeSign = false
        pendingPercentTrace = nil
        engine.clearCurrentInput()

        for token in replayExpression {
            guard applyUserFunctionReplayToken(token) else {
                return false
            }
        }

        handleResult(.equals)
        return true
    }

    private func makeReplayExpression(from expression: String, inputLiteral: String) -> String? {
        let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.count <= UserFunctionExpressionEvaluator.maximumExpressionLength,
              trimmed.utf8.count <= UserFunctionExpressionEvaluator.maximumExpressionLength
        else {
            return nil
        }

        var replay = trimmed.replacingOccurrences(of: "{x}", with: inputLiteral)
        replay = substituteStandaloneX(in: replay, with: inputLiteral)
        guard let normalizedReplay = normalizeUserFunctionNumericLiterals(in: replay, decimalSeparator: ",") else {
            return nil
        }
        replay = normalizedReplay
        replay = replay.replacingOccurrences(of: " ", with: "")

        guard !replay.isEmpty else { return nil }
        guard !replay.contains("(") && !replay.contains(")") else { return nil }
        guard replay.unicodeScalars.allSatisfy({ Self.allowedUserFunctionScalars.contains($0) }) else { return nil }

        if let first = replay.first,
           "+-*/^%√Dd".contains(first)
        {
            replay = inputLiteral + replay
        }

        return replay
    }

    private func substituteStandaloneX(in expression: String, with inputLiteral: String) -> String {
        let pattern = "(?<![A-Za-z0-9_])x(?![A-Za-z0-9_])"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return expression
        }
        let nsRange = NSRange(expression.startIndex..<expression.endIndex, in: expression)
        return regex.stringByReplacingMatches(in: expression, options: [], range: nsRange, withTemplate: inputLiteral)
    }

    private func normalizeUserFunctionNumericLiterals(in expression: String, decimalSeparator: Character) -> String? {
        var output = ""
        var currentNumber = ""

        func flushNumber() -> Bool {
            guard !currentNumber.isEmpty else { return true }
            guard let normalized = TapeFormatter.normalizedDecimalString(from: currentNumber) else {
                return false
            }
            output.append(normalized.replacingOccurrences(of: ".", with: String(decimalSeparator)))
            currentNumber = ""
            return true
        }

        for char in expression {
            if char.isNumber || char == "." || char == "," || char == "'" {
                currentNumber.append(char)
            } else {
                guard flushNumber() else { return nil }
                output.append(char)
            }
        }

        guard flushNumber() else { return nil }
        return output
    }

    private func applyUserFunctionReplayToken(_ token: Character) -> Bool {
        if "0123456789,.".contains(token) {
            handleDigitLike(token)
            return true
        }

        switch token {
        case "+", "-", "*", "/", "^":
            handleOperator(token)
            return true
        case "D", "d":
            handleOperator("D")
            return true
        case "%":
            handlePercent()
            return true
        case "√":
            handleOperator("√")
            return true
        default:
            return false
        }
    }

    private static let allowedUserFunctionScalars = CharacterSet(charactersIn: "0123456789xX{}.,+-*/^%√Dd")

    private func evaluateUserFunction(_ expression: String, input: Decimal) -> Decimal? {
        try? UserFunctionExpressionEvaluator().evaluate(expression, x: input)
    }

    @discardableResult
    private func commitPowerOperator() -> Bool {
        guard let value = TapeFormatter.parseLocaleAwareDecimal(draftInput) else {
            NSSound.beep()
            return false
        }

        appendCommittedRow(
            TapeRow(
                special: "",
                calc: TapeFormatter.formatDecimalForColumn(value),
                operand: "^",
                kind: .committed
            )
        )

        _ = engine.inputCharacter("^")
        draftInput = ""
        draftCursor = 0

        reloadTape(moveToDraft: true)
        saveCurrentState(isVisible: window?.isVisible ?? false)
        return true
    }

    private func applyImmediatePower(exponent: Int) {
        guard commitPowerOperator() else { return }

        for ch in String(exponent) {
            handleDigitLike(ch)
        }
        handleResult(.equals)
    }

    private func applyImmediateSquareRoot() {
        guard let value = TapeFormatter.parseLocaleAwareDecimal(draftInput), value >= 0 else {
            NSSound.beep()
            return
        }

        handleOperator("√")
        handleResult(.equals)
    }

    private func integerExponentFromDraft() -> Int? {
        guard let value = TapeFormatter.parseLocaleAwareDecimal(draftInput) else { return nil }
        var rounded = Decimal()
        var mutableValue = value
        NSDecimalRound(&rounded, &mutableValue, 0, .plain)
        guard rounded == value else { return nil }

        let roundedNumber = NSDecimalNumber(decimal: rounded)
        let int64Value = roundedNumber.int64Value
        let int64AsDecimal = NSDecimalNumber(value: int64Value).decimalValue
        guard int64AsDecimal == rounded else { return nil }
        return Int(exactly: int64Value)
    }

    private func handleRecallFromFIFO() {
        pendingPercentTrace = nil
        hasPendingLeadingNegativeSign = false
        guard let value = engine.recallNextEnqueuedTotalizer() else { return }
        let plain = NSDecimalNumber(decimal: value).stringValue
        draftInput = plain.replacingOccurrences(of: ".", with: ",")
        draftCursor = draftInput.count

        reloadTape(moveToDraft: true)
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    @objc
    private func handleTableDoubleClick(_ sender: Any?) {
        let row = tableView.clickedRow
        guard row >= 0 else { return }
        beginEditingCommittedRow(row)
    }

    @objc
    private func commitEditingFromField(_ sender: NSTextField) {
        if isTextModeActive {
            commitAndExitTextMode()
            return
        }

        if isNoteModeActive {
            commitAndExitNoteMode()
            return
        }

        if isEditingModeActive {
            commitEditingValue()
        }
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard isNoteModeActive || isTextModeActive else { return false }

        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            if isTextModeActive {
                cancelAndExitTextMode()
            } else {
                cancelAndExitNoteMode()
            }
            return true
        }

        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            if isTextModeActive {
                commitAndExitTextMode()
            } else {
                commitAndExitNoteMode()
            }
            return true
        }

        return false
    }

    public func controlTextDidChange(_ notification: Notification) {
        guard (isNoteModeActive || isTextModeActive),
              let field = notification.object as? NSTextField
        else {
            return
        }

        let row = tableView.row(for: field)
        let col = tableView.column(for: field)
        guard row >= 0, col >= 0,
              col < tableView.tableColumns.count
        else {
            return
        }

        let colId = tableView.tableColumns[col].identifier.rawValue
        let maxChars = isTextModeActive ? maxTextRowCharacters : maxInlineNoteCharacters
        let sanitized = isTextModeActive ? sanitizeTextRowInput(field.stringValue) : sanitizeNoteText(field.stringValue)

        if sanitized.count > maxChars {
            field.stringValue = String(sanitized.prefix(maxChars))
            NSSound.beep()
        } else if sanitized != field.stringValue {
            field.stringValue = sanitized
        }

        if isTextModeActive, colId == "calc", row >= 0, row < committedRows.count {
            committedRows[row].calc = field.stringValue
        } else if isTextModeActive, colId == "calc" {
            textDraftInput = field.stringValue
        } else if colId == "note", row >= 0, row < committedRows.count {
            committedRows[row].annotation = field.stringValue
        } else if colId == "note" {
            noteDraftInput = field.stringValue
        }

        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func handlePercent() {
        let snapshot = engine.snapshot()
        let originalValue = TapeFormatter.parseLocaleAwareDecimal(draftInput)
        guard let value = engine.applyPercent() else { return }
        hasPendingLeadingNegativeSign = false

        if let originalValue {
            appendCommittedRow(
                TapeRow(
                    special: "",
                    calc: TapeFormatter.formatDecimalForColumn(originalValue),
                    operand: "%",
                    kind: .committed
                )
            )
        }

        pendingPercentTrace = PercentTrace(
            convertedValue: value,
            pendingOperator: snapshot.pendingOperator,
            baseValue: snapshot.register
        )

        let plain = NSDecimalNumber(decimal: value).stringValue
        draftInput = plain.replacingOccurrences(of: ".", with: ",")
        draftCursor = draftInput.count

        reloadTape(moveToDraft: true)
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func signedPercentContribution(_ trace: PercentTrace) -> Decimal {
        switch trace.pendingOperator {
        case .subtract:
            return -trace.convertedValue
        default:
            return trace.convertedValue
        }
    }

    private func handleDigitLike(_ ch: Character) {
        pendingPercentTrace = nil

        if hasPendingLeadingNegativeSign {
            _ = engine.inputCharacter("-")
            hasPendingLeadingNegativeSign = false
        }

        let isDecimalSeparator = (ch == "," || ch == ".")
        if isDecimalSeparator,
           draftInput.contains(where: { $0 == "," || $0 == "." })
        {
            // Ignore additional decimal separators after the first one.
            return
        }

        guard draftInput.count < maxNumericInputCharacters else {
            NSSound.beep()
            return
        }

        _ = engine.inputCharacter(ch)

        let index = min(max(0, draftCursor), draftInput.count)
        if isDecimalSeparator, draftInput.isEmpty {
            draftInput = "0,"
            draftCursor = draftInput.count
        } else if isDecimalSeparator, draftInput == "-" {
            draftInput = "-0,"
            draftCursor = draftInput.count
        } else {
            let strIndex = draftInput.index(draftInput.startIndex, offsetBy: index)
            let insertedCharacter: Character = isDecimalSeparator ? "," : ch
            draftInput.insert(insertedCharacter, at: strIndex)
            draftCursor = index + 1
        }

        reloadTape(moveToDraft: true)
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func handleOperator(_ ch: Character) {
        pendingPercentTrace = nil
        let snapshot = engine.snapshot()

        if ch == "-", shouldStartLeadingNegativeDraft(snapshot: snapshot) {
            draftInput = "-"
            draftCursor = 1
            hasPendingLeadingNegativeSign = true

            reloadTape(moveToDraft: true)
            saveCurrentState(isVisible: window?.isVisible ?? false)
            return
        }

        if ch == "-", shouldInterpretMinusAsSignChange(snapshot: snapshot) {
            _ = engine.inputCharacter(ch)
            toggleDraftSign()

            reloadTape(moveToDraft: true)
            saveCurrentState(isVisible: window?.isVisible ?? false)
            return
        }

        let op: String
        if ch == "x" || ch == "X" {
            op = "*"
        } else if ch == "d" || ch == "D" {
            op = "D"
        } else {
            op = String(ch)
        }

        if let value = TapeFormatter.parseLocaleAwareDecimal(draftInput) {
            let visualValue = visualValueForOperatorCommit(from: value, snapshot: snapshot)
            appendCommittedRow(TapeRow(special: "", calc: TapeFormatter.formatDecimalForColumn(visualValue), operand: op, kind: .committed))
        } else if snapshot.pendingOperator == nil, let register = snapshot.register {
            // Keep the lhs explicit when continuing from a recalled total/register value.
            let continuationValue: Decimal
            if activeSettings.decimalMode == .fixed {
                continuationValue = TapeFormatter.normalizeForComputation(register, settings: activeSettings)
                engine.replaceCurrentInput(with: continuationValue)
            } else {
                continuationValue = register
            }
            appendCommittedRow(TapeRow(special: "", calc: TapeFormatter.formatDecimalForColumn(continuationValue), operand: op, kind: .committed))
        }

        _ = engine.inputCharacter(ch)
        draftInput = ""
        draftCursor = 0
        hasPendingLeadingNegativeSign = false

        reloadTape(moveToDraft: true)
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func shouldStartLeadingNegativeDraft(snapshot: CalculatorSnapshot) -> Bool {
        guard draftInput.isEmpty else { return false }
        guard snapshot.pendingOperator == nil else { return false }
        return snapshot.register == nil
    }

    private func makeFullClearUndoSnapshot() -> FullClearUndoSnapshot {
        let snapshot = engine.snapshot()
        return FullClearUndoSnapshot(
            committedRows: committedRows,
            totalizerFIFO: snapshot.totalizerFIFO,
            draftInput: draftInput,
            draftCursor: draftCursor,
            hasPendingLeadingNegativeSign: hasPendingLeadingNegativeSign,
            isNoteModeActive: isNoteModeActive,
            noteEditingRow: noteEditingRow,
            noteOriginalText: noteOriginalText,
            noteDraftInput: noteDraftInput,
            isTextModeActive: isTextModeActive,
            textEditingRow: textEditingRow,
            textOriginalText: textOriginalText,
            textDraftInput: textDraftInput,
            pendingPercentTrace: pendingPercentTrace,
            selectedRow: tableView.selectedRow
        )
    }

    private func isMeaningfulFullClearUndoSnapshot(_ snapshot: FullClearUndoSnapshot) -> Bool {
        if !snapshot.draftInput.isEmpty || !snapshot.noteDraftInput.isEmpty || !snapshot.textDraftInput.isEmpty {
            return true
        }

        if !snapshot.totalizerFIFO.isEmpty {
            return true
        }

        return snapshot.committedRows.contains { classifyRowRole($0) != "reset" }
    }

    private func restoreFromFullClearUndoSnapshot(_ snapshot: FullClearUndoSnapshot) {
        committedRows = Array(snapshot.committedRows.suffix(AppStateStore.maximumTapeRows))
        draftInput = snapshot.draftInput
        draftCursor = min(max(0, snapshot.draftCursor), draftInput.count)
        hasPendingLeadingNegativeSign = snapshot.hasPendingLeadingNegativeSign
        isNoteModeActive = snapshot.isNoteModeActive
        noteEditingRow = snapshot.noteEditingRow
        noteOriginalText = snapshot.noteOriginalText
        noteDraftInput = snapshot.noteDraftInput
        isTextModeActive = snapshot.isTextModeActive
        textEditingRow = snapshot.textEditingRow
        textOriginalText = snapshot.textOriginalText
        textDraftInput = snapshot.textDraftInput
        pendingPercentTrace = snapshot.pendingPercentTrace
        editingCommittedRow = nil
        isEditingModeActive = false

        engine.replaceTotalizerFIFO(with: snapshot.totalizerFIFO)
        recomputeCommittedRows(editedRowIndex: nil)
        replayDraftIntoEngineIfNeeded()

        reloadTape(moveToDraft: false)

        let rows = displayRows()
        guard !rows.isEmpty else { return }
        let target = min(max(0, snapshot.selectedRow), rows.count - 1)
        let previous = markerSelectedRow
        tableView.selectRowIndexes(IndexSet(integer: target), byExtendingSelection: false)
        markerSelectedRow = target
        refreshCursorMarker(previous: previous, current: markerSelectedRow)
        tableView.scrollRowToVisible(target)

        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func replayDraftIntoEngineIfNeeded() {
        guard !draftInput.isEmpty else { return }
        if hasPendingLeadingNegativeSign, draftInput == "-" {
            return
        }

        let normalized = draftInput.replacingOccurrences(of: ",", with: ".")
        for ch in normalized {
            _ = engine.inputCharacter(ch)
        }
        hasPendingLeadingNegativeSign = false
    }

    private func isDeletableCommittedRow(at index: Int) -> Bool {
        guard index >= 0, index < committedRows.count else { return false }

        let role = classifyRowRole(committedRows[index])
        if role == "reset" {
            // Keep at least one baseline reset row to avoid an empty invalid tape state.
            return committedRows.count > 1
        }

        return true
    }

    private func lastDeletableCommittedRowIndex() -> Int? {
        committedRows.indices.reversed().first { isDeletableCommittedRow(at: $0) }
    }

    private func deleteCommittedRow(at index: Int) {
        guard isDeletableCommittedRow(at: index) else {
            NSSound.beep()
            return
        }

        committedRows.remove(at: index)
        if committedRows.isEmpty {
            committedRows = [Self.resetBaselineRow]
        }

        pendingPercentTrace = nil
        hasPendingLeadingNegativeSign = false
        draftInput = ""
        draftCursor = 0

        recomputeCommittedRows(editedRowIndex: nil)
        reloadTape(moveToDraft: false)

        let rows = displayRows()
        guard !rows.isEmpty else { return }
        let draftIndex = draftRowIndex()
        let target = min(max(0, index), max(0, draftIndex))
        let previous = markerSelectedRow
        tableView.selectRowIndexes(IndexSet(integer: target), byExtendingSelection: false)
        markerSelectedRow = target
        refreshCursorMarker(previous: previous, current: markerSelectedRow)
        tableView.scrollRowToVisible(target)

        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func handleUndoAfterFullClear() {
        guard let snapshot = lastFullClearSnapshot else {
            NSSound.beep()
            return
        }

        lastFullClearSnapshot = nil
        restoreFromFullClearUndoSnapshot(snapshot)
    }

    private func visualValueForOperatorCommit(from value: Decimal, snapshot: CalculatorSnapshot) -> Decimal {
        let lastRole = committedRows.last.map(classifyRowRole)
        let shouldRenderAsLeadingNegative = snapshot.pendingOperator == .subtract
            && snapshot.register == 0
            && lastRole != "operator"

        guard shouldRenderAsLeadingNegative else { return value }
        return value < 0 ? value : -value
    }

    private func shouldInterpretMinusAsSignChange(snapshot: CalculatorSnapshot) -> Bool {
        guard snapshot.pendingOperator != nil else { return false }
        return draftInput.isEmpty || draftInput == "-"
    }

    private func toggleDraftSign() {
        if draftInput.hasPrefix("-") {
            draftInput.removeFirst()
            draftCursor = max(0, draftCursor - 1)
            return
        }

        draftInput.insert("-", at: draftInput.startIndex)
        draftCursor += 1
    }

    private func handleResult(_ key: ResultKey) {
        let preResultSnapshot = engine.snapshot()
        let parsedDraftValue = TapeFormatter.parseLocaleAwareDecimal(draftInput)

        if preResultSnapshot.pendingOperator == .power {
            guard draftInput.isEmpty || integerExponentFromDraft() != nil else {
                NSSound.beep()
                return
            }

            if let register = preResultSnapshot.register,
               register == 0,
               let exponent = integerExponentFromDraft(),
               exponent < 0
            {
                NSSound.beep()
                return
            }
        }

        if preResultSnapshot.pendingOperator == .squareRoot,
           let register = preResultSnapshot.register,
           register < 0
        {
            NSSound.beep()
            return
        }

        let result = engine.pressResult(key)
        if result.kind == .ignored {
            return
        }

        var pendingCommittedRows: [TapeRow] = []
        if let repeatedOperation = result.repeatedOperation,
           preResultSnapshot.pendingOperator == nil,
           pendingPercentTrace == nil,
           key != .total,
           let lhsValue = parsedDraftValue
        {
            let lhsLiteral = normalizedLiteralForRoll(draftInput, fallback: lhsValue)
            let rhsLiteral = normalizedLiteralForRoll(repeatedOperation.rhsExpression, fallback: repeatedOperation.rhs)

            pendingCommittedRows.append(
                TapeRow(
                    special: "",
                    calc: lhsLiteral,
                    operand: repeatedOperation.op.rawValue,
                    kind: .committed
                )
            )
            pendingCommittedRows.append(
                TapeRow(
                    special: "",
                    calc: rhsLiteral,
                    operand: "=",
                    kind: .committed
                )
            )
        } else if let trace = pendingPercentTrace {
            // For multiplication-percent flow (e.g. 25 * 25 % =), the result row itself
            // is the standalone percentage value. Do not duplicate it as an intermediate "=" row.
            if trace.pendingOperator != .multiply {
                let signedValue = signedPercentContribution(trace)
                pendingCommittedRows.append(
                    TapeRow(
                        special: "",
                        calc: TapeFormatter.formatDecimalForColumn(signedValue),
                        operand: "=",
                        kind: .committed
                    )
                )
            }
        } else if let value = parsedDraftValue {
            pendingCommittedRows.append(TapeRow(special: "", calc: TapeFormatter.formatDecimalForColumn(value), operand: "=", kind: .committed))
        }

        appendCommittedRows(pendingCommittedRows)

        if result.kind == .totalRecall {
            appendCommittedRow(makeTotalSeparatorRow())
        }

        let op: String
        let kind: TapeRowKind
        if result.kind == .totalRecall {
            op = "T"
            kind = .total
        } else {
            switch key {
            case .total:
                op = "T"
                kind = .total
            case .enter, .equals:
                op = preResultSnapshot.pendingOperator == .deltaPercent ? "%" : ""
                kind = .result
            }
        }

        let resultMarker = kind == .result ? TapeFormatter.resultIndicator(for: result.value, settings: activeSettings) : ""
        let resultOperand = resultMarker.isEmpty ? op : resultMarker
        appendCommittedRow(TapeRow(special: "", calc: TapeFormatter.formatDecimalForColumn(result.value), operand: resultOperand, kind: kind))

        if result.kind == .totalRecall {
            appendCommittedRow(makeTotalSeparatorRow())
        }

        draftInput = ""
        draftCursor = 0
        pendingPercentTrace = nil
        hasPendingLeadingNegativeSign = false

        reloadTape(moveToDraft: true)
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func normalizedLiteralForRoll(_ raw: String, fallback: Decimal) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return TapeFormatter.formatDecimalForColumn(fallback)
        }
        return trimmed.replacingOccurrences(of: ".", with: ",")
    }

    private func handleBackspace() {
        pendingPercentTrace = nil
        if draftInput.isEmpty {
            if tableView.selectedRow >= 0,
               tableView.selectedRow < committedRows.count,
               isDeletableCommittedRow(at: tableView.selectedRow)
            {
                deleteCommittedRow(at: tableView.selectedRow)
                return
            }

            if let fallbackIndex = lastDeletableCommittedRowIndex() {
                deleteCommittedRow(at: fallbackIndex)
                return
            }

            NSSound.beep()
            return
        }

        let index = min(max(0, draftCursor), draftInput.count)
        var removedCharacter: Character?
        if index > 0 {
            let removeIndex = draftInput.index(draftInput.startIndex, offsetBy: index - 1)
            removedCharacter = draftInput[removeIndex]
        }

        if !(hasPendingLeadingNegativeSign && removedCharacter == "-") {
            engine.backspace()
        }

        if index > 0 {
            let removeIndex = draftInput.index(draftInput.startIndex, offsetBy: index - 1)
            draftInput.remove(at: removeIndex)
            draftCursor = max(0, index - 1)
        }

        if draftInput.isEmpty {
            hasPendingLeadingNegativeSign = false
        }

        reloadTape(moveToDraft: true)
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func handleDelete(forceResetPlacement: Bool = false) {
        pendingPercentTrace = nil
        hasPendingLeadingNegativeSign = false
        let snapshotBeforeDelete = makeFullClearUndoSnapshot()
        let canCaptureSnapshot = isMeaningfulFullClearUndoSnapshot(snapshotBeforeDelete)
        isNoteModeActive = false
        noteEditingRow = nil
        noteOriginalText = ""
        noteDraftInput = ""
        isTextModeActive = false
        textEditingRow = nil
        textOriginalText = ""
        textDraftInput = ""
        let outcome = engine.pressDelete()
        if outcome == .fullClear {
            if canCaptureSnapshot {
                lastFullClearSnapshot = snapshotBeforeDelete
            }
            committedRows = [Self.resetBaselineRow]
            draftInput = ""
            draftCursor = 0
            let shouldResetPlacement = forceResetPlacement || !activeSettings.floatingWindowEnabled
            if shouldResetPlacement {
                applyMinimalBottomRightPlacement()
            }
        } else {
            draftInput = ""
            draftCursor = 0
            appendCommittedRow(Self.resetBaselineRow)
        }

        reloadTape(moveToDraft: true)
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func moveDraftCursor(_ delta: Int) {
        let selected = tableView.selectedRow
        guard selected == draftRowIndex() else { return }
        let next = min(max(0, draftCursor + delta), draftInput.count)
        draftCursor = next
    }

    private func moveSelectionVertically(_ delta: Int) {
        let rows = displayRows()
        guard !rows.isEmpty else { return }

        let current = tableView.selectedRow >= 0 ? tableView.selectedRow : draftRowIndex()
        var target = current

        if !isSelectableSelectionRow(index: target, rows: rows) {
            target = draftRowIndex()
        }

        while true {
            let candidate = target + delta
            if candidate < 0 || candidate >= rows.count {
                break
            }
            target = candidate
            if isSelectableSelectionRow(index: target, rows: rows) {
                break
            }
        }

        if !isSelectableSelectionRow(index: target, rows: rows) {
            target = current
        }

        tableView.selectRowIndexes(IndexSet(integer: target), byExtendingSelection: false)
        tableView.scrollRowToVisible(target)
        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func moveSelectionToBoundary(first: Bool) {
        let rows = displayRows()
        guard !rows.isEmpty else { return }

        if first {
            for i in rows.indices where isSelectableSelectionRow(index: i, rows: rows) {
                tableView.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false)
                tableView.scrollRowToVisible(i)
                break
            }
        } else {
            for i in rows.indices.reversed() where isSelectableSelectionRow(index: i, rows: rows) {
                tableView.selectRowIndexes(IndexSet(integer: i), byExtendingSelection: false)
                tableView.scrollRowToVisible(i)
                break
            }
        }

        saveCurrentState(isVisible: window?.isVisible ?? false)
    }

    private func moveSelectionByPage(_ direction: Int) {
        let rows = displayRows()
        guard !rows.isEmpty else { return }

        let current = tableView.selectedRow >= 0 ? tableView.selectedRow : draftRowIndex()
        let visibleRows = max(1, Int(floor(scrollView.contentView.bounds.height / max(1, tableView.rowHeight))) - 1)
        let rawTarget = current + (direction * visibleRows)
        var target = min(max(0, rawTarget), rows.count - 1)

        if isSelectableSelectionRow(index: target, rows: rows) {
            tableView.selectRowIndexes(IndexSet(integer: target), byExtendingSelection: false)
            tableView.scrollRowToVisible(target)
            saveCurrentState(isVisible: window?.isVisible ?? false)
            return
        }

        let step = direction < 0 ? -1 : 1
        while target >= 0 && target < rows.count {
            target += step
            if target < 0 || target >= rows.count {
                break
            }
            if isSelectableSelectionRow(index: target, rows: rows) {
                tableView.selectRowIndexes(IndexSet(integer: target), byExtendingSelection: false)
                tableView.scrollRowToVisible(target)
                saveCurrentState(isVisible: window?.isVisible ?? false)
                return
            }
        }
    }

    private func adjustWindowHeight(forDisplayedRows count: Int) {
        guard let window else { return }
        guard let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }

        let requiredRowsHeight = totalHeightForDisplayRows(max(count, 1))
        let requiredContentHeight = max(WindowPlacement.minimumSize.height, requiredRowsHeight + 20 + statusBarHeight)

        let currentFrame = window.frame
        let maxHeight = max(
            WindowPlacement.minimumSize.height,
            min(
                screen.visibleFrame.height * maxWindowHeightFraction,
                (screen.visibleFrame.maxY - currentFrame.minY) - WindowPlacement.margin
            )
        )
        let targetHeight = min(maxHeight, requiredContentHeight)

        if abs(currentFrame.height - targetHeight) < 0.5 {
            return
        }

        isAdjustingWindowHeight = true
        let targetX: CGFloat
        switch activeSettings.defaultWindowCorner {
        case .bottomLeft:
            targetX = screen.visibleFrame.minX + WindowPlacement.margin
        case .bottomRight:
            targetX = screen.visibleFrame.maxX - currentFrame.width - WindowPlacement.margin
        }
        let newFrame = NSRect(
            x: targetX,
            y: currentFrame.minY,
            width: currentFrame.width,
            height: targetHeight
        )
        window.setFrame(newFrame, display: true, animate: false)
        isAdjustingWindowHeight = false
        updateCalcColumnWidth()
    }

    private func totalHeightForDisplayRows(_ count: Int) -> CGFloat {
        let rows = displayRows()
        guard !rows.isEmpty else { return defaultRowHeight }

        let upperBound = min(max(count, 1), rows.count)
        var total: CGFloat = 0
        for index in 0..<upperBound {
            total += rowHeight(for: rows[index])
        }
        return total
    }

    private func rowHeight(for row: TapeRow) -> CGFloat {
        row.kind == .separator ? separatorRowHeight : defaultRowHeight
    }

    public func numberOfRows(in tableView: NSTableView) -> Int {
        displayRows().count
    }

    public func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        let rows = displayRows()
        guard row >= 0 && row < rows.count else { return defaultRowHeight }
        return rowHeight(for: rows[row])
    }

    public func tableViewSelectionDidChange(_ notification: Notification) {
        let previous = markerSelectedRow
        markerSelectedRow = tableView.selectedRow
        refreshCursorMarker(previous: previous, current: markerSelectedRow)
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let rows = displayRows()
        guard row >= 0 && row < rows.count else { return nil }
        let data = rows[row]
        let columnId = tableColumn?.identifier.rawValue ?? "calc"

        if data.kind == .separator, columnId == "calc" {
            return makeSeparatorGraphicCell(in: tableView, highlightColor: isSelectableSelectionRow(index: row, rows: rows) && markerSelectedRow == row
                ? markerHighlightColor(for: data, index: row)
                : separatorRowBaseColor)
        }

        let isCursorRow = markerSelectedRow == row && isSelectableSelectionRow(index: row, rows: rows)
        let baseRowColor: NSColor = data.kind == .separator
            ? separatorRowBaseColor
            : .clear
        let highlightColor = isCursorRow ? markerHighlightColor(for: data, index: row) : baseRowColor

        let text: String
        let alignment: NSTextAlignment

        switch tableColumn?.identifier.rawValue {
        case "special":
            let cursorMark = isCursorRow ? ">" : ""
            if data.kind == .separator {
                text = cursorMark
            } else if data.kind != .draft {
                let count = rows[0...row].filter { $0.kind != .draft && $0.kind != .separator }.count
                text = cursorMark + String(count)
            } else {
                text = cursorMark
            }
            alignment = .left
        case "operand":
            text = data.kind == .separator ? "" : data.operand
            alignment = .right
        case "note":
            text = data.annotation
            alignment = .right
        default:
            text = data.kind == .separator ? separatorLineText(totalWidth: max(8, calcColumnChars - 2)) : data.calc
            alignment = (data.kind == .note || data.kind == .text) ? .left : .right
        }

        let id = NSUserInterfaceItemIdentifier("cell-\(tableColumn?.identifier.rawValue ?? "calc")")
        let cell: NSTableCellView

        if let reused = tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView,
           let label = reused.textField {
            label.stringValue = text
            label.alignment = alignment
            let colId = tableColumn?.identifier.rawValue
            let isEditingCalcCell = (colId == "calc") && (editingCommittedRow == row)
            let isEditingExistingNoteRow = isNoteModeActive
                && noteEditingRow == row
                && row >= 0
                && row < committedRows.count
            let isExistingNoteEditingCell = isEditingExistingNoteRow
                && colId == "note"
            let isDraftNoteEditingCell = isNoteModeActive && noteEditingRow == nil && row == draftRowIndex() && colId == "note"
            let isEditingExistingTextRow = isTextModeActive
                && textEditingRow == row
                && row >= 0
                && row < committedRows.count
            let isExistingTextEditingCell = isEditingExistingTextRow && colId == "calc"
            let isDraftTextEditingCell = isTextModeActive && textEditingRow == nil && row == draftRowIndex() && colId == "calc"
            let isEditingTextCell = isEditingCalcCell || isExistingNoteEditingCell || isDraftNoteEditingCell || isExistingTextEditingCell || isDraftTextEditingCell
            label.isEditable = isEditingTextCell
            label.isSelectable = isEditingTextCell
            label.isBordered = false
            label.focusRingType = .none
            label.delegate = self
            label.target = self
            label.action = #selector(commitEditingFromField(_:))
            if colId == "calc" {
                label.font = (data.kind == .separator || data.kind == .note || data.kind == .text) ? compactCellFont : calcCellFont
            } else if colId == "note" {
                label.font = compactCellFont
            } else if colId == "operand" {
                label.font = operandCellFont
            } else {
                label.font = compactCellFont
            }
            if tableColumn?.identifier.rawValue == "special" {
                label.textColor = .secondaryLabelColor
            } else if data.kind == .separator {
                label.textColor = separatorRowTextColor
            } else if tableColumn?.identifier.rawValue == "note" || data.kind == .note || data.kind == .text {
                label.textColor = confirmedRowTextColor
            } else if colId == "calc", let parsed = TapeFormatter.parseLocaleAwareDecimal(data.calc), parsed < 0 {
                label.textColor = NSColor.systemRed
            } else {
                label.textColor = cellColor
            }
            if isEditingTextCell {
                label.drawsBackground = true
                label.backgroundColor = NSColor.textBackgroundColor
                label.textColor = .labelColor
            } else {
                label.drawsBackground = false
                label.backgroundColor = .clear
            }
            reused.wantsLayer = true
            reused.layer?.backgroundColor = highlightColor.cgColor
            cell = reused
        } else {
            let label = NSTextField(string: text)
            let colId = tableColumn?.identifier.rawValue
            let isEditingCalcCell = (colId == "calc") && (editingCommittedRow == row)
            let isEditingExistingNoteRow = isNoteModeActive
                && noteEditingRow == row
                && row >= 0
                && row < committedRows.count
            let isExistingNoteEditingCell = isEditingExistingNoteRow
                && colId == "note"
            let isDraftNoteEditingCell = isNoteModeActive && noteEditingRow == nil && row == draftRowIndex() && colId == "note"
            let isEditingExistingTextRow = isTextModeActive
                && textEditingRow == row
                && row >= 0
                && row < committedRows.count
            let isExistingTextEditingCell = isEditingExistingTextRow && colId == "calc"
            let isDraftTextEditingCell = isTextModeActive && textEditingRow == nil && row == draftRowIndex() && colId == "calc"
            let isEditingTextCell = isEditingCalcCell || isExistingNoteEditingCell || isDraftNoteEditingCell || isExistingTextEditingCell || isDraftTextEditingCell
            label.isEditable = isEditingTextCell
            label.isSelectable = isEditingTextCell
            label.isBordered = false
            label.focusRingType = .none
            label.delegate = self
            label.target = self
            label.action = #selector(commitEditingFromField(_:))
            if colId == "calc" {
                label.font = (data.kind == .separator || data.kind == .note || data.kind == .text) ? compactCellFont : calcCellFont
            } else if colId == "note" {
                label.font = compactCellFont
            } else if colId == "operand" {
                label.font = operandCellFont
            } else {
                label.font = compactCellFont
            }
            if colId == "special" {
                label.textColor = .secondaryLabelColor
            } else if data.kind == .separator {
                label.textColor = separatorRowTextColor
            } else if colId == "note" || data.kind == .note || data.kind == .text {
                label.textColor = confirmedRowTextColor
            } else if colId == "calc", let parsed = TapeFormatter.parseLocaleAwareDecimal(data.calc), parsed < 0 {
                label.textColor = NSColor.systemRed
            } else {
                label.textColor = cellColor
            }
            if isEditingTextCell {
                label.drawsBackground = true
                label.backgroundColor = NSColor.textBackgroundColor
                label.textColor = .labelColor
            } else {
                label.drawsBackground = false
                label.backgroundColor = .clear
            }
            label.alignment = alignment
            label.translatesAutoresizingMaskIntoConstraints = false
            label.lineBreakMode = .byClipping

            let created = NSTableCellView()
            created.identifier = id
            created.textField = label
            created.wantsLayer = true
            created.layer?.backgroundColor = highlightColor.cgColor
            created.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: created.leadingAnchor, constant: 6),
                label.trailingAnchor.constraint(equalTo: created.trailingAnchor, constant: -6),
                label.topAnchor.constraint(equalTo: created.topAnchor, constant: 1),
                label.bottomAnchor.constraint(equalTo: created.bottomAnchor, constant: -1)
            ])
            cell = created
        }

        return cell
    }

    private func scrollToBottom() {
        guard let documentView = scrollView.documentView else { return }
        let clipView = scrollView.contentView
        let visibleHeight = clipView.bounds.height
        let documentHeight = documentView.bounds.height
        let bottomY = max(0, documentHeight - visibleHeight)
        clipView.scroll(to: NSPoint(x: 0, y: bottomY))
        scrollView.reflectScrolledClipView(clipView)
    }

    private func makeSeparatorGraphicCell(in tableView: NSTableView, highlightColor: NSColor) -> NSTableCellView {
        let id = NSUserInterfaceItemIdentifier("separator-calc-cell")
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView) ?? {
            let created = NSTableCellView()
            created.identifier = id

            let line = TapeSeparatorGraphicView(frame: .zero)
            line.translatesAutoresizingMaskIntoConstraints = false
            line.wantsLayer = true
            line.layer?.backgroundColor = .clear
            created.addSubview(line)

            NSLayoutConstraint.activate([
                line.leadingAnchor.constraint(equalTo: created.leadingAnchor),
                line.trailingAnchor.constraint(equalTo: created.trailingAnchor),
                line.topAnchor.constraint(equalTo: created.topAnchor),
                line.bottomAnchor.constraint(equalTo: created.bottomAnchor)
            ])
            return created
        }()

        cell.wantsLayer = true
        cell.layer?.backgroundColor = highlightColor.cgColor
        return cell
    }
}
