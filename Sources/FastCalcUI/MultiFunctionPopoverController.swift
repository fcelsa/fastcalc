//
// Displays selectable calculation actions and handles popover keyboard navigation.
//

import AppKit

@MainActor
final class MultiFunctionPopoverController: NSObject, NSPopoverDelegate {
    private let popover = NSPopover()
    private let contentController = MultiFunctionPopoverContentController()
    private var localKeyMonitor: Any?

    var onSelectAction: ((String) -> Void)?
    var onDismiss: (() -> Void)?

    override init() {
        super.init()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = contentController

        contentController.onSelectAction = { [weak self] action in
            self?.onSelectAction?(action)
            self?.close()
        }
    }

    var isShown: Bool {
        popover.isShown
    }

    func show(actionSet: MultiFunctionActionSet, relativeTo anchorRect: NSRect, of view: NSView) {
        contentController.configure(with: actionSet)
        if popover.isShown {
            popover.performClose(nil)
        }
        popover.show(relativeTo: anchorRect, of: view, preferredEdge: .minY)
        installLocalKeyMonitorIfNeeded()
    }

    @discardableResult
    func handleKeyboardEvent(_ event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case 53: // escape
            close()
            return true
        case 126: // up
            contentController.moveSelection(delta: -1)
            return true
        case 125: // down
            contentController.moveSelection(delta: 1)
            return true
        case 36, 76: // enter
            if let action = contentController.selectedActionID() {
                onSelectAction?(action)
                close()
            }
            return true
        default:
            break
        }

        guard let chars = event.charactersIgnoringModifiers?.lowercased(), !chars.isEmpty else {
            return false
        }

        for ch in chars {
            if let value = ch.wholeNumberValue,
               value >= 1,
               let action = contentController.actionID(atShortcutIndex: value - 1)
            {
                onSelectAction?(action)
                close()
                return true
            }
        }

        return false
    }

    func close() {
        guard popover.isShown else { return }
        popover.performClose(nil)
    }

    func shutDown() {
        removeLocalKeyMonitor()
        onSelectAction = nil
        onDismiss = nil
        if popover.isShown {
            popover.performClose(nil)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        removeLocalKeyMonitor()
        onDismiss?()
    }

    private func installLocalKeyMonitorIfNeeded() {
        guard localKeyMonitor == nil else { return }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            guard self.popover.isShown else { return event }

            _ = self.handleKeyboardEvent(event)
            // While the popover is open, swallow all keyDown events to avoid beeps
            // from responders that do not handle the key.
            return nil
        }
    }

    private func removeLocalKeyMonitor() {
        guard let localKeyMonitor else { return }
        NSEvent.removeMonitor(localKeyMonitor)
        self.localKeyMonitor = nil
    }
}

private final class MultiFunctionPopoverContentController: NSViewController {
    var onSelectAction: ((String) -> Void)?

    private let titleLabel = NSTextField(labelWithString: "")
    private let stackView = NSStackView()
    private var actionButtons: [NSButton] = []
    private var currentActionSet: MultiFunctionActionSet?
    private var selectedIndex = 0
    private var palette: PopoverThemePalette?

    override func loadView() {
        let root = AppearanceAwarePopoverView(frame: NSRect(x: 0, y: 0, width: 288, height: 168))
        root.translatesAutoresizingMaskIntoConstraints = false
        root.onAppearanceChanged = { [weak self] in
            self?.applyThemeColors()
        }

        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        stackView.orientation = .vertical
        stackView.spacing = 10
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false

        root.addSubview(titleLabel)
        root.addSubview(stackView)

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            titleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -14),

            stackView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 12),
            stackView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            stackView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14),
            stackView.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14)
        ])

        view = root
        applyThemeColors()
    }

    func configure(with actionSet: MultiFunctionActionSet) {
        currentActionSet = actionSet
        titleLabel.stringValue = actionSet.title
        rebuildActionButtons(for: actionSet)
        selectedIndex = 0
        updateSelectionAppearance()
    }

    func moveSelection(delta: Int) {
        guard !actionButtons.isEmpty else { return }
        selectedIndex = max(0, min(actionButtons.count - 1, selectedIndex + delta))
        updateSelectionAppearance()
    }

    func selectedActionID() -> String? {
        guard let actionSet = currentActionSet,
              selectedIndex >= 0,
              selectedIndex < actionSet.actions.count
        else {
            return nil
        }
        return actionSet.actions[selectedIndex].id
    }

    func actionID(atShortcutIndex index: Int) -> String? {
        guard let actionSet = currentActionSet,
              index >= 0,
              index < actionSet.actions.count
        else {
            return nil
        }
        return actionSet.actions[index].id
    }

    private func rebuildActionButtons(for actionSet: MultiFunctionActionSet) {
        for arranged in stackView.arrangedSubviews {
            stackView.removeArrangedSubview(arranged)
            arranged.removeFromSuperview()
        }
        actionButtons = []

        for (index, action) in actionSet.actions.enumerated() {
            let button = NSButton(title: "  \(index + 1). \(action.title)   \(action.detail)  ", target: self, action: #selector(actionButtonPressed(_:)))
            button.bezelStyle = .rounded
            button.setButtonType(.momentaryPushIn)
            button.isBordered = false
            button.alignment = .left
            button.font = .systemFont(ofSize: 14, weight: .regular)
            button.translatesAutoresizingMaskIntoConstraints = false
            button.identifier = NSUserInterfaceItemIdentifier(action.id)
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 248).isActive = true
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 34).isActive = true
            button.wantsLayer = true
            button.layer?.cornerRadius = 6
            button.layer?.masksToBounds = true
            button.focusRingType = .none
            stackView.addArrangedSubview(button)
            actionButtons.append(button)
        }
    }

    private func updateSelectionAppearance() {
        let activePalette = palette ?? PopoverTheme.palette(for: view.effectiveAppearance, kind: .functions)
        for (index, button) in actionButtons.enumerated() {
            let isSelected = index == selectedIndex
            button.layer?.backgroundColor = isSelected ? activePalette.selectionFill.cgColor : activePalette.buttonFill.cgColor
            button.layer?.borderWidth = isSelected ? 0.85 : 0.6
            button.layer?.borderColor = isSelected ? activePalette.selectionBorder.cgColor : activePalette.buttonBorder.cgColor
            button.contentTintColor = isSelected ? activePalette.selectionText : activePalette.buttonText
        }
    }

    private func applyThemeColors() {
        palette = PopoverTheme.applyCommonColors(
            kind: .functions,
            rootView: view,
            titleLabel: titleLabel
        )
        updateSelectionAppearance()
    }

    @objc
    private func actionButtonPressed(_ sender: NSButton) {
        guard let action = sender.identifier?.rawValue
        else {
            return
        }

        if let idx = actionButtons.firstIndex(of: sender) {
            selectedIndex = idx
            updateSelectionAppearance()
        }

        onSelectAction?(action)
    }
}
