import AppKit
import Carbon.HIToolbox

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = Preferences.shared
    private let store = ShelfStore()
    private let dragWatcher = DragWatcher()
    private lazy var shelf = ShelfController(store: store, preferences: preferences)
    private lazy var toggleHotKey = ToggleHotKey(preferences: preferences) { [weak self] in
        self?.shelf.toggleFromHotKey()
    }
    private lazy var settings = SettingsWindowController(preferences: preferences, hotKey: toggleHotKey)

    private var statusItem: NSStatusItem?
    private var numberHotKeys: [HotKeyCenter.Token] = []
    private var globalOptionDigitHotKeys: [HotKeyCenter.Token] = []

    /// 数字键 1…9 的虚拟键码（ANSI 布局）。
    private let digitKeyCodes = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]

    func applicationDidFinishLaunching(_ notification: Notification) {
        toggleHotKey.activate()
        if !toggleHotKey.isActive {
            NSLog("Tuck: \(preferences.toggleShortcut.displayString) 注册失败，可能已被其他应用占用")
        }

        refreshGlobalOptionDigitHotKeys()
        shelf.onAcceptsNumberKeysChange = { [weak self] accepts in
            self?.setNumberHotKeysEnabled(accepts)
        }
        shelf.onOpenSettings = { [weak self] in self?.openSettings() }
        dragWatcher.onFileDragBegan = { [weak self] in
            guard let self, self.preferences.showOnFileDrag else { return }
            self.shelf.show(reason: .fileDrag)
        }
        dragWatcher.start()

        NotificationCenter.default.addObserver(forName: Preferences.didChange, object: preferences, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.preferencesDidChange() }
        }

        NSApp.mainMenu = buildMainMenu()
        updateStatusItem()

        // 没有 Dock 图标和主窗口，手动打开时弹出暂存夹作为反馈；登录时自动启动则保持安静。
        if !Self.launchedAsLoginItem(notification) {
            shelf.show(reason: .hotKey)
        }
    }

    /// 已在运行时再次打开应用（点击图标、Spotlight、`open`）。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        shelf.show(reason: .hotKey)
        return false
    }

    private static func launchedAsLoginItem(_ notification: Notification) -> Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        if event?.eventID == kAEOpenApplication,
           event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem {
            return true
        }
        return (notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool) == false
    }

    private func preferencesDidChange() {
        updateStatusItem()
        shelf.relayout()
        refreshGlobalOptionDigitHotKeys()
        if shelf.acceptsNumberKeys {
            setNumberHotKeysEnabled(true)
        }
    }

    /// 悬停期间的数字键只在暂存夹响应数字键时（鼠标停在上面或刚用快捷键唤出）占用，之后立即归还；按法由设置决定。
    private func setNumberHotKeysEnabled(_ enabled: Bool) {
        numberHotKeys.forEach(HotKeyCenter.shared.unregister)
        numberHotKeys = enabled ? registerDigitHotKeys(modifierSets: preferences.hoverDigitModifierSets) : []
    }

    /// ⌥ + 数字设为“随时”时常驻注册，暂存夹收起也能直接打开第几项。
    private func refreshGlobalOptionDigitHotKeys() {
        let wanted = preferences.optionDigitMode == .always
        guard wanted != !globalOptionDigitHotKeys.isEmpty else { return }
        globalOptionDigitHotKeys.forEach(HotKeyCenter.shared.unregister)
        globalOptionDigitHotKeys = wanted ? registerDigitHotKeys(modifierSets: [optionKey]) : []
        if wanted, globalOptionDigitHotKeys.count < digitKeyCodes.count {
            NSLog("Tuck: 部分 ⌥ + 数字已被其他应用占用，仅注册了 \(globalOptionDigitHotKeys.count) 个")
        }
    }

    private func registerDigitHotKeys(modifierSets: [Int]) -> [HotKeyCenter.Token] {
        var tokens: [HotKeyCenter.Token] = []
        for (index, keyCode) in digitKeyCodes.enumerated() {
            for modifiers in modifierSets {
                if let token = HotKeyCenter.shared.register(keyCode: keyCode, modifiers: modifiers, handler: { [weak self] in
                    self?.shelf.openItem(at: index)
                }) {
                    tokens.append(token)
                }
            }
        }
        return tokens
    }

    @objc private func openSettings() {
        settings.show()
    }

    @objc private func toggleShelf() { shelf.toggleFromHotKey() }
    @objc private func clearShelf() { store.removeAll() }

    // MARK: - 菜单

    /// 应用切到前台（设置窗口）时提供 ⌘W、⌘Q 等标准快捷键。
    private func buildMainMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: ",").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(withTitle: "退出 Tuck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)
        return main
    }

    /// 按设置创建或移除菜单栏图标；移除后系统会回收它在菜单栏中的位置。
    private func updateStatusItem() {
        guard preferences.showMenuBarIcon != (statusItem != nil) else { return }
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
            return
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "tray.full", accessibilityDescription: "Tuck")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    private func rebuildStatusMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        let toggle = NSMenuItem(title: shelf.isShown ? "隐藏暂存夹" : "显示暂存夹", action: #selector(toggleShelf), keyEquivalent: "")
        if let equivalent = preferences.toggleShortcut.menuKeyEquivalent {
            toggle.keyEquivalent = equivalent.key
            toggle.keyEquivalentModifierMask = equivalent.mask
        }
        toggle.target = self
        menu.addItem(toggle)
        if !toggleHotKey.isActive {
            let warning = NSMenuItem(title: "\(preferences.toggleShortcut.displayString) 已被其他应用占用", action: nil, keyEquivalent: "")
            warning.isEnabled = false
            menu.addItem(warning)
        }

        let clear = NSMenuItem(title: "清空暂存夹", action: store.isEmpty ? nil : #selector(clearShelf), keyEquivalent: "")
        clear.target = self
        menu.addItem(clear)
        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 Tuck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildStatusMenu(menu)
    }
}
