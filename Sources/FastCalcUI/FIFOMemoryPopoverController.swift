import AppKit

enum FIFOMemoryPopoverKeyAction {
    case loadSumIntoDraft
    case expandAsAddition
    case loadAverageIntoDraft
}

@MainActor
final class FIFOMemoryPopoverController: NSObject, NSPopoverDelegate {
    private let popover = NSPopover()
    private let contentController = FIFOMemoryPopoverContentController()
    private var localKeyMonitor: Any?

    var onDismiss: (() -> Void)?
    var onKeyAction: ((FIFOMemoryPopoverKeyAction) -> Void)?

    override init() {
        super.init()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = contentController
    }

    var isShown: Bool {
        popover.isShown
    }

    func show(
        values: [Decimal],
        formatter: (Decimal) -> String,
        relativeTo anchorRect: NSRect,
        of view: NSView
    ) {
        contentController.configure(values: values, formatter: formatter)
        if popover.isShown {
            popover.performClose(nil)
        }
        installLocalKeyMonitor()
        popover.show(relativeTo: anchorRect, of: view, preferredEdge: .minY)
    }

    func close() {
        guard popover.isShown else { return }
        popover.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        removeLocalKeyMonitor()
        onDismiss?()
    }

    private func installLocalKeyMonitor() {
        removeLocalKeyMonitor()
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self else { return event }
            guard self.popover.isShown else { return event }

            if let action = self.keyAction(for: event) {
                self.onKeyAction?(action)
            }

            // Close on any key and swallow to avoid beeps in underlying responders.
            self.close()
            return nil
        }
    }

    private func keyAction(for event: NSEvent) -> FIFOMemoryPopoverKeyAction? {
        switch Int(event.keyCode) {
        case 36, 76: // enter
            return .loadSumIntoDraft
        case 53: // escape
            return nil
        default:
            break
        }

        if let chars = event.characters, chars.contains("+") {
            return .expandAsAddition
        }

        if let chars = event.characters, chars.contains("*") {
            return .loadAverageIntoDraft
        }

        if let chars = event.characters, chars.contains("=") {
            return .loadSumIntoDraft
        }

        if let chars = event.charactersIgnoringModifiers?.lowercased(), chars.contains("t") {
            return .loadSumIntoDraft
        }

        return nil
    }

    private func removeLocalKeyMonitor() {
        guard let localKeyMonitor else { return }
        NSEvent.removeMonitor(localKeyMonitor)
        self.localKeyMonitor = nil
    }
}

private final class FIFOMemoryPopoverContentController: NSViewController {
    private let titleLabel = NSTextField(labelWithString: "")
    private let textView = NSTextView(frame: .zero)
    private let sumLabel = NSTextField(labelWithString: "")
    private let averageLabel = NSTextField(labelWithString: "")

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 308, height: 284))
        root.translatesAutoresizingMaskIntoConstraints = false
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(calibratedRed: 0.99, green: 0.98, blue: 0.94, alpha: 1.0).cgColor

        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = NSColor(calibratedRed: 0.25, green: 0.24, blue: 0.20, alpha: 1.0)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let scrollView = NSScrollView(frame: .zero)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.borderType = .noBorder

        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textColor = NSColor(calibratedRed: 0.27, green: 0.25, blue: 0.19, alpha: 1.0)
        textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.textContainerInset = NSSize(width: 4, height: 6)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true

        scrollView.documentView = textView

        sumLabel.font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
        sumLabel.textColor = NSColor(calibratedRed: 0.33, green: 0.31, blue: 0.25, alpha: 1.0)
        sumLabel.translatesAutoresizingMaskIntoConstraints = false

        averageLabel.font = .monospacedSystemFont(ofSize: 12, weight: .semibold)
        averageLabel.textColor = NSColor(calibratedRed: 0.33, green: 0.31, blue: 0.25, alpha: 1.0)
        averageLabel.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(titleLabel)
        root.addSubview(scrollView)
        root.addSubview(sumLabel)
        root.addSubview(averageLabel)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            titleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -14),

            scrollView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            scrollView.bottomAnchor.constraint(equalTo: sumLabel.topAnchor, constant: -10),

            sumLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            sumLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            averageLabel.topAnchor.constraint(equalTo: sumLabel.bottomAnchor, constant: 4),
            averageLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            averageLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            averageLabel.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12)
        ])

        view = root
    }

    func configure(values: [Decimal], formatter: (Decimal) -> String) {
        titleLabel.stringValue = L10n.Roll.fifoPopoverTitle

        if values.isEmpty {
            textView.string = L10n.Roll.fifoPopoverEmpty
            sumLabel.stringValue = L10n.Roll.fifoPopoverSum(formatter(0))
            averageLabel.stringValue = L10n.Roll.fifoPopoverAverage(formatter(0))
            textView.scrollToBeginningOfDocument(nil)
            return
        }

        let lines = values.enumerated().map { offset, value in
            "\(offset + 1). \(formatter(value))"
        }
        textView.string = lines.joined(separator: "\n")

        let sum = values.reduce(Decimal(0), +)
        let average: Decimal = {
            let lhs = NSDecimalNumber(decimal: sum)
            let rhs = NSDecimalNumber(value: values.count)
            return lhs.dividing(by: rhs).decimalValue
        }()

        sumLabel.stringValue = L10n.Roll.fifoPopoverSum(formatter(sum))
        averageLabel.stringValue = L10n.Roll.fifoPopoverAverage(formatter(average))
        textView.scrollToBeginningOfDocument(nil)
    }
}
