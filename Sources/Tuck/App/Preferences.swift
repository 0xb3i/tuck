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

/// ⌥ + 数字键打开暂存项的生效范围。
enum OptionDigitMode: String, CaseIterable {
    case always
    case hover
    case off

    var title: String {
        switch self {
        case .always: return "随时"
        case .hover: return "仅悬停时"
        case .off: return "关闭"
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
        static let legacyNumberKeyMode = "numberKeyMode"
        static let plainDigitsOnHover = "plainDigitsOnHover"
        static let optionDigitMode = "optionDigitMode"
        static let showOnFileDrag = "showOnFileDrag"
        static let triggerSize = "triggerSize"
        static let revealDelay = "revealDelay"
        static let hideDelay = "hideDelay"
        static let showMenuBarIcon = "showMenuBarIcon"
    }

    init() {
        defaults.register(defaults: [
            Key.edge: ShelfEdge.right.rawValue,
            Key.removeAfterDragOut: true,
            Key.plainDigitsOnHover: true,
            Key.optionDigitMode: OptionDigitMode.always.rawValue,
            Key.showOnFileDrag: true,
            Key.triggerSize: TriggerSize.standard.rawValue,
            Key.revealDelay: 0.0,
            Key.hideDelay: 0.5,
            Key.showMenuBarIcon: true,
        ])
        migrateLegacyNumberKeyMode()
    }

    /// 旧版只有一个“数字键按法”选项，且都只在悬停时生效；拆成两项后按原意迁移，“两种都可以”升级为 ⌥ 随时可用。
    private func migrateLegacyNumberKeyMode() {
        guard let legacy = defaults.string(forKey: Key.legacyNumberKeyMode) else { return }
        let mapping: [String: (Bool, OptionDigitMode)] = [
            "plain": (true, .off),
            "option": (false, .hover),
            "both": (true, .always),
            "off": (false, .off),
        ]
        if let (plain, option) = mapping[legacy] {
            defaults.set(plain, forKey: Key.plainDigitsOnHover)
            defaults.set(option.rawValue, forKey: Key.optionDigitMode)
        }
        defaults.removeObject(forKey: Key.legacyNumberKeyMode)
    }

    private func changed() {
        objectWillChange.send()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.didChange, object: self)
        }
    }

    /// 是否在菜单栏显示图标；隐藏后用快捷键或再次打开应用唤出暂存夹，再点上面的齿轮进入设置。
    var showMenuBarIcon: Bool {
        get { defaults.bool(forKey: Key.showMenuBarIcon) }
        set { changed(); defaults.set(newValue, forKey: Key.showMenuBarIcon) }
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

    /// 鼠标停在暂存夹上（或刚用快捷键唤出）时，直接按 1…9 打开对应项。
    var plainDigitsOnHover: Bool {
        get { defaults.bool(forKey: Key.plainDigitsOnHover) }
        set { changed(); defaults.set(newValue, forKey: Key.plainDigitsOnHover) }
    }

    /// ⌥1…⌥9 打开对应项：随时（全局占用）、仅悬停时或关闭。
    var optionDigitMode: OptionDigitMode {
        get { OptionDigitMode(rawValue: defaults.string(forKey: Key.optionDigitMode) ?? "") ?? .always }
        set { changed(); defaults.set(newValue.rawValue, forKey: Key.optionDigitMode) }
    }

    /// 悬停期间需要额外注册的数字键修饰键组合；⌥ 随时可用时已全局注册，不再重复。
    var hoverDigitModifierSets: [Int] {
        var sets: [Int] = []
        if plainDigitsOnHover { sets.append(0) }
        if optionDigitMode == .hover { sets.append(optionKey) }
        return sets
    }

    /// 悬停时是否有任何数字键可用，决定是否显示序号。
    var digitsWorkOnHover: Bool {
        plainDigitsOnHover || optionDigitMode != .off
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
