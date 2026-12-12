//
// Coordinates application startup, menus, global hotkeys, and auxiliary windows.
//

import AppKit
import FastCalcCore

@MainActor
public final class FastCalcAppController: NSObject, NSApplicationDelegate {
    private let stateStore = AppStateStore()
    private let engine = CalculatorEngine()
    private let settingsStore = AppSettingsStore.shared
    private var windowController: RollWindowController?
    private var aboutWindowController: AboutWindowController?
    private var settingsWindowController: SettingsWindowController?
    private var menuBarController: MenuBarController?
    private var hotKeyMonitor: HotKeyMonitor?
    private var lastFocusedAppPID: pid_t?
    private var screenReconcileWorkItem: DispatchWorkItem?
    private var isWaitingForWakeLayout = false

    public func applicationDidFinishLaunching(_ notification: Notification) {
        applyActivationPolicyFromSettings()
        installMainMenu()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(settingsDidChange),
            name: .fastCalcSettingsDidChange,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenLayoutDidChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(systemDidWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(screensDidWake),
            name: NSWorkspace.screensDidWakeNotification,
            object: nil
        )

        let windowController = RollWindowController(stateStore: stateStore)
        windowController.onEscapeFocusReturnRequested = { [weak self] in
            self?.returnFocusToPreviousAppWithoutHiding()
        }
        self.windowController = windowController

        let menuBar = MenuBarController(
            onToggle: { [weak self] in
                self?.toggleWindow()
            },
            onOpenAbout: { [weak self] in
                self?.openAbout()
            },
            onCopyTapeText: { [weak self] in
                self?.copyTapeTextToClipboard()
            },
            onCopyVisiblePNG: { [weak self] in
                self?.copyVisiblePNGToClipboard()
            },
            onOpenState: { [weak self] in
                self?.openStateFile()
            },
            onSaveState: { [weak self] in
                self?.saveStateFile()
            },
            onPrint: { [weak self] in
                self?.printTape()
            },
            onExportPDF: { [weak self] in
                self?.exportTapePDF()
            },
            onOpenSettings: { [weak self] in
                self?.openSettings()
            },
            onMoveToScreen: { [weak self] screenIndex in
                self?.moveWindowToScreen(screenIndex)
            },
            onSwitchQuickContext: { [weak self] slot in
                self?.switchToQuickContext(slot)
            },
            onDuplicateIntoQuickContext: { [weak self] slot in
                self?.duplicateCurrentStateIntoQuickContext(slot)
            },
            onClearQuickContext: { [weak self] slot in
                self?.clearQuickContext(slot)
            },
            activeQuickContextSlotProvider: { [weak self] in
                self?.windowController?.activeQuickContextSlot() ?? 1
            }
        )
        menuBar.install()
        self.menuBarController = menuBar

        let hotKey = HotKeyMonitor()
        let hotKeyBound = registerConfiguredHotKey(using: hotKey)
        if !hotKeyBound {
            print("[fastcalc] Warning: impossibile registrare la hotkey configurata")
        }
        self.hotKeyMonitor = hotKey

        windowController.loadPersistedVisibility()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        screenReconcileWorkItem?.cancel()
        windowController?.persistState()
        windowController?.shutDown()
        settingsWindowController?.shutDown()
        hotKeyMonitor?.unregister()
        NotificationCenter.default.removeObserver(self, name: .fastCalcSettingsDidChange, object: nil)
        NotificationCenter.default.removeObserver(self, name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc
    private func settingsDidChange() {
        applyActivationPolicyFromSettings()
        let settings = settingsStore.loadFormattingSettings()
        menuBarController?.updateVisibility(isVisible: settings.menuBarIconEnabled)
        if let hotKeyMonitor {
            _ = registerConfiguredHotKey(using: hotKeyMonitor)
        }
        installMainMenu()
    }

    @objc
    private func screenLayoutDidChange(_ notification: Notification) {
        scheduleScreenReconciliation(delay: isWaitingForWakeLayout ? 2.0 : 0.35)
    }

    @objc
    private func systemDidWake(_ notification: Notification) {
        isWaitingForWakeLayout = true
        scheduleScreenReconciliation(delay: 2.0)
    }

    @objc
    private func screensDidWake(_ notification: Notification) {
        isWaitingForWakeLayout = true
        scheduleScreenReconciliation(delay: 2.0)
    }

    private func scheduleScreenReconciliation(delay: TimeInterval) {
        screenReconcileWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.isWaitingForWakeLayout = false
            self.screenReconcileWorkItem = nil
            self.windowController?.reconcileScreenPlacementAfterLayoutChange()
        }
        screenReconcileWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
            return true
        }

        windowController?.showWindow()
        return true
    }

    public func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        menuBarController?.makeMenu()
    }

    private func registerConfiguredHotKey(using monitor: HotKeyMonitor) -> Bool {
        let configured = settingsStore.loadFormattingSettings().globalHotKey
        let bound = monitor.register(configured) { [weak self] in
            self?.toggleWindow()
        }

        if !bound {
            return monitor.register(.f16) { [weak self] in
                self?.toggleWindow()
            }
        }

        return true
    }

    private func applyActivationPolicyFromSettings() {
        let settings = settingsStore.loadFormattingSettings()
        let targetPolicy: NSApplication.ActivationPolicy = settings.dockIconEnabled ? .regular : .accessory
        if NSApp.activationPolicy() != targetPolicy {
            let switched = NSApp.setActivationPolicy(targetPolicy)
            if !switched {
                print("[fastcalc] Warning: impossibile cambiare activation policy a \(targetPolicy)")
            }
        }

        if targetPolicy == .regular {
            // Ensure main menu becomes visible after switching from accessory mode.
            installMainMenu()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func toggleWindow() {
        guard let windowController, let window = windowController.window else {
            windowController?.toggleVisibility()
            return
        }

        let shouldCapturePreviousFocus = !window.isVisible || !window.isKeyWindow
        if shouldCapturePreviousFocus {
            captureCurrentFrontmostApplication()
        }

        let wasVisibleAndKey = window.isVisible && window.isKeyWindow
        windowController.toggleVisibility()

        if wasVisibleAndKey {
            restorePreviousFocusOrFallback(clearTrackedPreviousApp: true)
        }
    }

    private func showMainWindow() {
        captureCurrentFrontmostApplication()
        windowController?.showWindow()
    }

    private func returnFocusToPreviousAppWithoutHiding() {
        restorePreviousFocusOrFallback(clearTrackedPreviousApp: false)
    }

    private func captureCurrentFrontmostApplication() {
        let currentPID = NSRunningApplication.current.processIdentifier
        guard let frontmostApp = NSWorkspace.shared.frontmostApplication,
              frontmostApp.processIdentifier != currentPID else {
            return
        }

        lastFocusedAppPID = frontmostApp.processIdentifier
    }

    private func restorePreviousFocusOrFallback(clearTrackedPreviousApp: Bool) {
        if let pid = lastFocusedAppPID,
           let app = NSRunningApplication(processIdentifier: pid),
           app.processIdentifier != NSRunningApplication.current.processIdentifier,
           app.activate(options: [.activateIgnoringOtherApps]) {
            if clearTrackedPreviousApp {
                lastFocusedAppPID = nil
            }
            return
        }

        let finderBundleIdentifier = "com.apple.finder"
        if let finder = NSRunningApplication.runningApplications(withBundleIdentifier: finderBundleIdentifier).first {
            _ = finder.activate(options: [.activateIgnoringOtherApps])
        }

        if clearTrackedPreviousApp {
            lastFocusedAppPID = nil
        }
    }

    private func openSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(settingsStore: settingsStore)
        }
        settingsWindowController?.setPreviewSourceValue(windowController?.currentPreviewValue())
        settingsWindowController?.present(on: screenForCurrentInvocation())
    }

    private func openAbout() {
        if aboutWindowController == nil {
            aboutWindowController = AboutWindowController()
        }
        aboutWindowController?.present(on: screenForCurrentInvocation())
    }

    private func screenForCurrentInvocation() -> NSScreen? {
        WindowPlacement.screenContainingMouse()
            ?? windowController?.window?.screen
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func printTape() {
        windowController?.printTape()
    }

    private func copyTapeTextToClipboard() {
        windowController?.copyTapeTextToClipboard()
    }

    private func copyPreferredNumericToClipboard() {
        windowController?.copyPreferredNumericToClipboard()
    }

    private func copyVisiblePNGToClipboard() {
        windowController?.copyVisibleWindowPNGToClipboard()
    }

    private func exportTapePDF() {
        windowController?.exportTapePDF()
    }

    private func saveStateFile() {
        windowController?.saveStateToExternalFile()
    }

    private func openStateFile() {
        windowController?.openStateFromExternalFile()
    }

    private func switchToQuickContext(_ slot: Int) {
        windowController?.switchToQuickContext(slot: slot)
    }

    private func duplicateCurrentStateIntoQuickContext(_ slot: Int) {
        windowController?.duplicateCurrentStateIntoQuickContext(slot: slot)
    }

    private func clearQuickContext(_ slot: Int) {
        windowController?.clearQuickContext(slot: slot)
    }

    private func moveWindowToScreen(_ screenIndex: Int) {
        windowController?.moveWindowToScreen(screenIndex, persistPreference: true)
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()
        let hotKeyName = settingsStore.loadFormattingSettings().globalHotKey.displayName

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)

        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu

        let aboutItem = NSMenuItem(title: L10n.Menu.about, action: #selector(openAboutFromMenu(_:)), keyEquivalent: "")
        aboutItem.target = self
        appMenu.addItem(aboutItem)

        appMenu.addItem(.separator())

        let settingsItem = NSMenuItem(title: L10n.Menu.settings, action: #selector(openSettingsFromMenu(_:)), keyEquivalent: ",")
        settingsItem.keyEquivalentModifierMask = [.command]
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())

        let appName = ProcessInfo.processInfo.processName
        let quitItem = NSMenuItem(title: L10n.Menu.quitWithAppName(appName), action: #selector(quitFromMenu(_:)), keyEquivalent: "q")
        quitItem.keyEquivalentModifierMask = [.command]
        quitItem.target = self
        appMenu.addItem(quitItem)

        let fileMenuItem = NSMenuItem(title: L10n.Menu.fileSection, action: nil, keyEquivalent: "")
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: L10n.Menu.fileSection)
        fileMenuItem.submenu = fileMenu

        let openStateItem = NSMenuItem(title: L10n.Menu.openState, action: #selector(openStateFromMenu(_:)), keyEquivalent: "o")
        openStateItem.keyEquivalentModifierMask = [.command]
        openStateItem.target = self
        fileMenu.addItem(openStateItem)

        let saveStateItem = NSMenuItem(title: L10n.Menu.saveState, action: #selector(saveStateFromMenu(_:)), keyEquivalent: "s")
        saveStateItem.keyEquivalentModifierMask = [.command]
        saveStateItem.target = self
        fileMenu.addItem(saveStateItem)

        fileMenu.addItem(.separator())

        let quickContextsRoot = NSMenuItem(title: L10n.Menu.quickContexts, action: nil, keyEquivalent: "")
        let quickContextsMenu = NSMenu(title: L10n.Menu.quickContexts)
        buildQuickContextsMenu(quickContextsMenu)
        quickContextsRoot.submenu = quickContextsMenu
        fileMenu.addItem(quickContextsRoot)

        fileMenu.addItem(.separator())

        let printItem = NSMenuItem(title: L10n.Menu.print, action: #selector(printFromMenu(_:)), keyEquivalent: "p")
        printItem.keyEquivalentModifierMask = [.command]
        printItem.target = self
        fileMenu.addItem(printItem)

        let exportPDFItem = NSMenuItem(title: L10n.Menu.exportPdf, action: #selector(exportPDFFromMenu(_:)), keyEquivalent: "P")
        exportPDFItem.keyEquivalentModifierMask = [.command, .shift]
        exportPDFItem.target = self
        fileMenu.addItem(exportPDFItem)

        let editMenuItem = NSMenuItem(title: L10n.Menu.editSection, action: nil, keyEquivalent: "")
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: L10n.Menu.editSection)
        editMenuItem.submenu = editMenu

        let undoItem = NSMenuItem(title: L10n.Menu.undo, action: Selector(("undo:")), keyEquivalent: "z")
        undoItem.keyEquivalentModifierMask = [.command]
        editMenu.addItem(undoItem)

        let redoItem = NSMenuItem(title: L10n.Menu.redo, action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)

        editMenu.addItem(.separator())

        let cutItem = NSMenuItem(title: L10n.Menu.cut, action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        cutItem.keyEquivalentModifierMask = [.command]
        editMenu.addItem(cutItem)

        let copyItem = NSMenuItem(title: L10n.Menu.copy, action: #selector(copyPreferredNumericFromMenu(_:)), keyEquivalent: "c")
        copyItem.keyEquivalentModifierMask = [.command]
        copyItem.target = self
        editMenu.addItem(copyItem)

        let pasteItem = NSMenuItem(title: L10n.Menu.paste, action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        pasteItem.keyEquivalentModifierMask = [.command]
        editMenu.addItem(pasteItem)

        editMenu.addItem(.separator())

        let copyTapeItem = NSMenuItem(title: L10n.Menu.copyText, action: #selector(copyTapeFromMenu(_:)), keyEquivalent: "C")
        copyTapeItem.keyEquivalentModifierMask = [.command, .shift]
        copyTapeItem.target = self
        editMenu.addItem(copyTapeItem)

        let copyPNGItem = NSMenuItem(title: L10n.Menu.copyImage, action: #selector(copyVisiblePNGFromMenu(_:)), keyEquivalent: "C")
        copyPNGItem.keyEquivalentModifierMask = [.command, .option, .shift]
        copyPNGItem.target = self
        editMenu.addItem(copyPNGItem)

        let viewMenuItem = NSMenuItem(title: L10n.Menu.viewSection, action: nil, keyEquivalent: "")
        mainMenu.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: L10n.Menu.viewSection)
        viewMenuItem.submenu = viewMenu

        let toggleItem = NSMenuItem(title: L10n.Menu.toggleWithHotKey(hotKeyName), action: #selector(toggleFromMenu(_:)), keyEquivalent: "")
        toggleItem.target = self
        viewMenu.addItem(toggleItem)

        let screens = NSScreen.screens
        if screens.count > 1 {
            let moveRoot = NSMenuItem(title: L10n.Menu.moveToScreen, action: nil, keyEquivalent: "")
            let moveMenu = NSMenu(title: L10n.Menu.moveToScreen)
            let selectedIndex = settingsStore.loadFormattingSettings().preferredScreenIndex

            for index in screens.indices {
                let item = NSMenuItem(title: L10n.Menu.screen(index + 1), action: #selector(moveToScreenFromMenu(_:)), keyEquivalent: "")
                item.tag = index
                item.state = selectedIndex == index ? .on : .off
                item.target = self
                moveMenu.addItem(item)
            }

            moveRoot.submenu = moveMenu
            viewMenu.addItem(moveRoot)
        } else {
            let moveRoot = NSMenuItem(title: L10n.Menu.moveToScreen, action: nil, keyEquivalent: "")
            moveRoot.isEnabled = false
            viewMenu.addItem(moveRoot)
        }

        NSApp.mainMenu = mainMenu
    }

    @objc
    private func openSettingsFromMenu(_ sender: Any?) {
        openSettings()
    }

    @objc
    private func openAboutFromMenu(_ sender: Any?) {
        openAbout()
    }

    @objc
    private func printFromMenu(_ sender: Any?) {
        printTape()
    }

    @objc
    private func openStateFromMenu(_ sender: Any?) {
        openStateFile()
    }

    @objc
    private func saveStateFromMenu(_ sender: Any?) {
        saveStateFile()
    }

    @objc
    private func switchQuickContextFromMenu(_ sender: NSMenuItem) {
        switchToQuickContext(sender.tag)
    }

    @objc
    private func duplicateIntoQuickContextFromMenu(_ sender: NSMenuItem) {
        duplicateCurrentStateIntoQuickContext(sender.tag)
    }

    @objc
    private func clearQuickContextFromMenu(_ sender: NSMenuItem) {
        clearQuickContext(sender.tag)
    }

    @objc
    private func copyPreferredNumericFromMenu(_ sender: Any?) {
        copyPreferredNumericToClipboard()
    }

    @objc
    private func toggleFromMenu(_ sender: Any?) {
        toggleWindow()
    }

    @objc
    private func copyTapeFromMenu(_ sender: Any?) {
        copyTapeTextToClipboard()
    }

    @objc
    private func copyVisiblePNGFromMenu(_ sender: Any?) {
        copyVisiblePNGToClipboard()
    }

    @objc
    private func exportPDFFromMenu(_ sender: Any?) {
        exportTapePDF()
    }

    @objc
    private func moveToScreenFromMenu(_ sender: NSMenuItem) {
        moveWindowToScreen(sender.tag)
    }

    @objc
    private func quitFromMenu(_ sender: Any?) {
        NSApplication.shared.terminate(nil)
    }

    private func buildQuickContextsMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        let activeSlot = windowController?.activeQuickContextSlot() ?? 1

        for slot in 1...AppStateStore.quickContextSlotCount {
            let switchItem = NSMenuItem(title: L10n.Menu.quickContext(slot), action: #selector(switchQuickContextFromMenu(_:)), keyEquivalent: String(slot))
            switchItem.keyEquivalentModifierMask = [.command]
            switchItem.target = self
            switchItem.tag = slot
            switchItem.state = activeSlot == slot ? .on : .off
            menu.addItem(switchItem)

            let duplicateItem = NSMenuItem(title: L10n.Menu.duplicateIntoQuickContext(slot), action: #selector(duplicateIntoQuickContextFromMenu(_:)), keyEquivalent: String(slot))
            duplicateItem.keyEquivalentModifierMask = [.command, .option]
            duplicateItem.target = self
            duplicateItem.tag = slot
            menu.addItem(duplicateItem)

            let clearItem = NSMenuItem(title: L10n.Menu.clearQuickContext(slot), action: #selector(clearQuickContextFromMenu(_:)), keyEquivalent: "")
            clearItem.target = self
            clearItem.tag = slot
            menu.addItem(clearItem)

            if slot < AppStateStore.quickContextSlotCount {
                menu.addItem(.separator())
            }
        }
    }

    // Exposed for double-delete reset wiring at the application boundary.
    public func resetEverythingFromDoubleDelete() {
        _ = engine.pressDelete()
        _ = engine.pressDelete()
        windowController?.resetRollAndPlacement()
        stateStore.clearAll()
    }
}
