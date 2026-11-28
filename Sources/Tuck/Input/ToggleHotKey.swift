import Combine
import Foundation

/// 负责“显示或隐藏暂存夹”快捷键的注册与更换；注册失败时保留原快捷键。
@MainActor
final class ToggleHotKey: ObservableObject {
    /// 当前快捷键是否已成功注册（可能被其他应用占用）。
    @Published private(set) var isActive = false

    private let preferences: Preferences
    private let action: () -> Void
    private var token: HotKeyCenter.Token?

    init(preferences: Preferences, action: @escaping () -> Void) {
        self.preferences = preferences
        self.action = action
    }

    func activate() {
        unregister()
        isActive = register(preferences.toggleShortcut)
    }

    /// 录制新快捷键期间暂停，否则按下原组合键会被全局热键截走。
    func suspend() {
        unregister()
    }

    /// 尝试换成新快捷键；被占用时恢复原快捷键并返回 false。
    @discardableResult
    func apply(_ shortcut: Shortcut) -> Bool {
        unregister()
        if register(shortcut) {
            preferences.toggleShortcut = shortcut
            isActive = true
            return true
        }
        isActive = register(preferences.toggleShortcut)
        return false
    }

    private func register(_ shortcut: Shortcut) -> Bool {
        token = HotKeyCenter.shared.register(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in
            self?.action()
        }
        return token != nil
    }

    private func unregister() {
        if let token { HotKeyCenter.shared.unregister(token) }
        token = nil
    }
}
