//
// Builds and maintains the status-item and Dock context menus.
//

import AppKit

@MainActor
public final class MenuBarController: NSObject, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let settingsStore: AppSettingsStore
    private let onToggle: @MainActor () -> Void
    private let onOpenAbout: @MainActor () -> Void
    private let onCopyTapeText: @MainActor () -> Void
    private let onCopyVisiblePNG: @MainActor () -> Void
    private let onOpenState: @MainActor () -> Void
    private let onSaveState: @MainActor () -> Void
    private let onPrint: @MainActor () -> Void
    private let onExportPDF: @MainActor () -> Void
    private let onOpenSettings: @MainActor () -> Void
    private let onMoveToScreen: @MainActor (Int) -> Void
    private let onSwitchQuickContext: @MainActor (Int) -> Void
    private let onDuplicateIntoQuickContext: @MainActor (Int) -> Void
    private let onClearQuickContext: @MainActor (Int) -> Void
    private let activeQuickContextSlotProvider: @MainActor () -> Int

    public init(
        onToggle: @escaping @MainActor () -> Void,
        onOpenAbout: @escaping @MainActor () -> Void,
        onCopyTapeText: @escaping @MainActor () -> Void,
        onCopyVisiblePNG: @escaping @MainActor () -> Void,
        onOpenState: @escaping @MainActor () -> Void,
        onSaveState: @escaping @MainActor () -> Void,
        onPrint: @escaping @MainActor () -> Void,
        onExportPDF: @escaping @MainActor () -> Void,
        onOpenSettings: @escaping @MainActor () -> Void,
        onMoveToScreen: @escaping @MainActor (Int) -> Void,
        onSwitchQuickContext: @escaping @MainActor (Int) -> Void,
        onDuplicateIntoQuickContext: @escaping @MainActor (Int) -> Void,
        onClearQuickContext: @escaping @MainActor (Int) -> Void,
        activeQuickContextSlotProvider: @escaping @MainActor () -> Int,
        settingsStore: AppSettingsStore = .shared
    ) {
        self.settingsStore = settingsStore
        self.onToggle = onToggle
        self.onOpenAbout = onOpenAbout
        self.onCopyTapeText = onCopyTapeText
        self.onCopyVisiblePNG = onCopyVisiblePNG
        self.onOpenState = onOpenState
        self.onSaveState = onSaveState
        self.onPrint = onPrint
        self.onExportPDF = onExportPDF
        self.onOpenSettings = onOpenSettings
        self.onMoveToScreen = onMoveToScreen
        self.onSwitchQuickContext = onSwitchQuickContext
        self.onDuplicateIntoQuickContext = onDuplicateIntoQuickContext
        self.onClearQuickContext = onClearQuickContext
        self.activeQuickContextSlotProvider = activeQuickContextSlotProvider
        super.init()
    }

    public func install() {
        updateVisibility(isVisible: settingsStore.loadFormattingSettings().menuBarIconEnabled)
    }

    public func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        rebuildMenu(menu)
        return menu
    }

    public func updateVisibility(isVisible: Bool) {
        if isVisible {
            installStatusItemIfNeeded()
        } else {
            removeStatusItem()
        }
    }

    private func installStatusItemIfNeeded() {
        guard statusItem == nil else {
            if let menu = statusItem?.menu {
                rebuildMenu(menu)
            }
            return
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.title = L10n.Menu.statusIconTitle
        item.menu = makeMenu()

        statusItem = item
    }

    private func removeStatusItem() {
        guard let statusItem else { return }
        NSStatusBar.system.removeStatusItem(statusItem)
        self.statusItem = nil
    }

    public func menuWillOpen(_ menu: NSMenu) {
        rebuildMenu(menu)
    }

    private func rebuildMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        let hotKeyName = settingsStore.loadFormattingSettings().globalHotKey.displayName

        let toggleItem = NSMenuItem(title: L10n.Menu.toggleWithHotKey(hotKeyName), action: #selector(toggle), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let aboutItem = NSMenuItem(title: L10n.Menu.about, action: #selector(openAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        menu.addItem(.separator())

        let copyItem = NSMenuItem(title: L10n.Menu.copyText, action: #selector(copyTapeText), keyEquivalent: "C")
        copyItem.keyEquivalentModifierMask = [.command, .shift]
        copyItem.target = self
        menu.addItem(copyItem)

        let copyPNGItem = NSMenuItem(title: L10n.Menu.copyImage, action: #selector(copyVisiblePNG), keyEquivalent: "C")
        copyPNGItem.keyEquivalentModifierMask = [.command, .option, .shift]
        copyPNGItem.target = self
        menu.addItem(copyPNGItem)

        let openStateItem = NSMenuItem(title: L10n.Menu.openState, action: #selector(openState), keyEquivalent: "o")
        openStateItem.keyEquivalentModifierMask = [.command]
        openStateItem.target = self
        menu.addItem(openStateItem)

        let saveStateItem = NSMenuItem(title: L10n.Menu.saveState, action: #selector(saveState), keyEquivalent: "s")
        saveStateItem.keyEquivalentModifierMask = [.command]
        saveStateItem.target = self
        menu.addItem(saveStateItem)

        let quickContextsRoot = NSMenuItem(title: L10n.Menu.quickContexts, action: nil, keyEquivalent: "")
        let quickContextsMenu = NSMenu(title: L10n.Menu.quickContexts)
        rebuildQuickContextsMenu(quickContextsMenu)
        quickContextsRoot.submenu = quickContextsMenu
        menu.addItem(quickContextsRoot)

        let printItem = NSMenuItem(title: L10n.Menu.print, action: #selector(printTape), keyEquivalent: "p")
        printItem.keyEquivalentModifierMask = [.command]
        printItem.target = self
        menu.addItem(printItem)

        let exportItem = NSMenuItem(title: L10n.Menu.exportPdf, action: #selector(exportPDF), keyEquivalent: "P")
        exportItem.keyEquivalentModifierMask = [.command, .shift]
        exportItem.target = self
        menu.addItem(exportItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: L10n.Menu.settings, action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.keyEquivalentModifierMask = [.command]
        settingsItem.target = self
        menu.addItem(settingsItem)

        let screens = NSScreen.screens
        if screens.count > 1 {
            let moveRoot = NSMenuItem(title: L10n.Menu.moveToScreen, action: nil, keyEquivalent: "")
            let moveMenu = NSMenu()
            let selectedIndex = settingsStore.loadFormattingSettings().preferredScreenIndex

            for index in screens.indices {
                let item = NSMenuItem(title: L10n.Menu.screen(index + 1), action: #selector(moveToScreen(_:)), keyEquivalent: "")
                item.tag = index
                item.state = selectedIndex == index ? .on : .off
                item.target = self
                moveMenu.addItem(item)
            }

            moveRoot.submenu = moveMenu
            menu.addItem(moveRoot)
        }

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: L10n.Menu.quit, action: #selector(quit), keyEquivalent: "q")
        quitItem.keyEquivalentModifierMask = [.command]
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc
    private func toggle() {
        onToggle()
    }

    @objc
    private func openSettings() {
        onOpenSettings()
    }

    @objc
    private func openAbout() {
        onOpenAbout()
    }

    @objc
    private func copyTapeText() {
        onCopyTapeText()
    }

    @objc
    private func copyVisiblePNG() {
        onCopyVisiblePNG()
    }

    @objc
    private func openState() {
        onOpenState()
    }

    @objc
    private func saveState() {
        onSaveState()
    }

    @objc
    private func printTape() {
        onPrint()
    }

    @objc
    private func exportPDF() {
        onExportPDF()
    }

    @objc
    private func moveToScreen(_ sender: NSMenuItem) {
        onMoveToScreen(sender.tag)
    }

    @objc
    private func switchQuickContext(_ sender: NSMenuItem) {
        onSwitchQuickContext(sender.tag)
    }

    @objc
    private func duplicateIntoQuickContext(_ sender: NSMenuItem) {
        onDuplicateIntoQuickContext(sender.tag)
    }

    @objc
    private func clearQuickContext(_ sender: NSMenuItem) {
        onClearQuickContext(sender.tag)
    }

    @objc
    private func quit() {
        NSApplication.shared.terminate(nil)
    }

    private func rebuildQuickContextsMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        let activeSlot = activeQuickContextSlotProvider()

        for slot in 1...AppStateStore.quickContextSlotCount {
            let switchItem = NSMenuItem(title: L10n.Menu.quickContext(slot), action: #selector(switchQuickContext(_:)), keyEquivalent: String(slot))
            switchItem.keyEquivalentModifierMask = [.command]
            switchItem.target = self
            switchItem.tag = slot
            switchItem.state = activeSlot == slot ? .on : .off
            menu.addItem(switchItem)

            let duplicateItem = NSMenuItem(title: L10n.Menu.duplicateIntoQuickContext(slot), action: #selector(duplicateIntoQuickContext(_:)), keyEquivalent: String(slot))
            duplicateItem.keyEquivalentModifierMask = [.command, .option]
            duplicateItem.target = self
            duplicateItem.tag = slot
            menu.addItem(duplicateItem)

            let clearItem = NSMenuItem(title: L10n.Menu.clearQuickContext(slot), action: #selector(clearQuickContext(_:)), keyEquivalent: "")
            clearItem.target = self
            clearItem.tag = slot
            menu.addItem(clearItem)

            if slot < AppStateStore.quickContextSlotCount {
                menu.addItem(.separator())
            }
        }
    }
}
