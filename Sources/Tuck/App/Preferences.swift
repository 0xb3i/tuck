import Carbon.HIToolbox
import Combine
import Foundation

enum ShelfEdge: String, CaseIterable {
    case left
    case right

    var title: String {
        switch self {
        case .left: return "左侧"
        case .right: return "右侧"
        }
    }
}

/// 数字键打开暂存项的按法。
enum NumberKeyMode: String, CaseIterable {
    case plain
    case option
    case both
    case off

    var title: String {
        switch self {
        case .plain: return "直接按数字"
        case .option: return "⌥ + 数字"
        case .both: return "两种都可以"
        case .off: return "关闭"
        }
    }

    /// 需要注册的 Carbon 修饰键组合。
    var modifierSets: [Int] {
        switch self {
        case .plain: return [0]
        case .option: return [optionKey]
        case .both: return [0, optionKey]
        case .off: return []
        }
    }
}

/// 屏幕边缘把手的大小，决定鼠标多容易碰到它。
enum TriggerSize: String, CaseIterable {
    case small
    case standard
    case large

    var title: String {
        switch self {
        case .small: return "小"
        case .standard: return "中"
        case .large: return "大"
        }
    }

    var handleSize: NSSize {
        switch self {
        case .small: return NSSize(width: 6, height: 64)
        case .standard: return NSSize(width: 9, height: 96)
        case .large: return NSSize(width: 14, height: 180)
        }
    }
}

/// 用户偏好的唯一来源，存放在 UserDefaults；设置界面直接绑定，变化时通知应用其余部分。
@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()
    static let didChange = Notification.Name("TuckPreferencesDidChange")

    static let revealDelayRange: ClosedRange<Double> = 0...0.8
    static let hideDelayRange: ClosedRange<Double> = 0.2...2

    private let defaults = UserDefaults.standard

    private enum Key {
        static let edge = "shelfEdge"
        static let removeAfterDragOut = "removeAfterDragOut"
        static let toggleShortcut = "toggleShortcut"
        static let numberKeyMode = "numberKeyMode"
        static let showOnFileDrag = "showOnFileDrag"
        static let triggerSize = "triggerSize"
        static let revealDelay = "revealDelay"
        static let hideDelay = "hideDelay"
    }

    init() {
        defaults.register(defaults: [
            Key.edge: ShelfEdge.right.rawValue,
            Key.removeAfterDragOut: true,
            Key.numberKeyMode: NumberKeyMode.both.rawValue,
            Key.showOnFileDrag: true,
            Key.triggerSize: TriggerSize.standard.rawValue,
            Key.revealDelay: 0.0,
            Key.hideDelay: 0.5,
        ])
    }

    private func changed() {
        objectWillChange.send()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.didChange, object: self)
        }
    }

    var edge: ShelfEdge {
        get { ShelfEdge(rawValue: defaults.string(forKey: Key.edge) ?? "") ?? .right }
        set { changed(); defaults.set(newValue.rawValue, forKey: Key.edge) }
    }

    /// 与 Yoink 一致：把文件从暂存夹拖到别处成功放下后，自动移出暂存夹。
    var removeAfterDragOut: Bool {
        get { defaults.bool(forKey: Key.removeAfterDragOut) }
        set { changed(); defaults.set(newValue, forKey: Key.removeAfterDragOut) }
    }

    var toggleShortcut: Shortcut {
        get {
            guard let data = defaults.data(forKey: Key.toggleShortcut),
                  let shortcut = try? JSONDecoder().decode(Shortcut.self, from: data) else { return .defaultToggle }
            return shortcut
        }
        set { changed(); defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.toggleShortcut) }
    }

    var numberKeyMode: NumberKeyMode {
        get { NumberKeyMode(rawValue: defaults.string(forKey: Key.numberKeyMode) ?? "") ?? .both }
        set { changed(); defaults.set(newValue.rawValue, forKey: Key.numberKeyMode) }
    }

    var showOnFileDrag: Bool {
        get { defaults.bool(forKey: Key.showOnFileDrag) }
        set { changed(); defaults.set(newValue, forKey: Key.showOnFileDrag) }
    }

    var triggerSize: TriggerSize {
        get { TriggerSize(rawValue: defaults.string(forKey: Key.triggerSize) ?? "") ?? .standard }
        set { changed(); defaults.set(newValue.rawValue, forKey: Key.triggerSize) }
    }

    /// 鼠标停在边缘把手上多久才展开暂存夹，0 表示立即。
    var revealDelay: Double {
        get { defaults.double(forKey: Key.revealDelay).clamped(to: Self.revealDelayRange) }
        set { changed(); defaults.set(newValue.clamped(to: Self.revealDelayRange), forKey: Key.revealDelay) }
    }

    /// 鼠标离开暂存夹多久后收起。
    var hideDelay: Double {
        get { defaults.double(forKey: Key.hideDelay).clamped(to: Self.hideDelayRange) }
        set { changed(); defaults.set(newValue.clamped(to: Self.hideDelayRange), forKey: Key.hideDelay) }
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
