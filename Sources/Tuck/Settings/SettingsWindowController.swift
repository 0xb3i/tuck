import AppKit
import SwiftUI

/// 设置窗口：单例复用，打开时把应用切到前台，否则无 Dock 图标的应用的窗口会落在其他窗口后面。
@MainActor
final class SettingsWindowController {
    private let preferences: Preferences
    private let hotKey: ToggleHotKey
    private var window: NSWindow?

    init(preferences: Preferences, hotKey: ToggleHotKey) {
        self.preferences = preferences
        self.hotKey = hotKey
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: SettingsView(preferences: preferences, hotKey: hotKey))
        hosting.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: hosting)
        window.title = "设置"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}
