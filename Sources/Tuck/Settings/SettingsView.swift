import ServiceManagement
import SwiftUI

/// 设置窗口的分页；顺序即工具栏顺序。
enum SettingsTab: CaseIterable {
    case general
    case display
    case shortcuts

    var title: String {
        switch self {
        case .general: return "通用"
        case .display: return "显示与收起"
        case .shortcuts: return "快捷键"
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .display: return "sidebar.right"
        case .shortcuts: return "command"
        }
    }
}

// MARK: - 通用

struct GeneralSettingsView: View {
    @ObservedObject var preferences: Preferences

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        SettingsPage {
            Section("应用") {
                Toggle(isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin)) {
                    SettingLabel("登录时启动", error: loginError)
                }
                Toggle(isOn: $preferences.showMenuBarIcon) {
                    SettingLabel("在菜单栏显示图标", info: "隐藏后，用快捷键或再次打开 Tuck 唤出暂存夹，点右上角的齿轮即可回到设置。")
                }
            }

            Section("暂存夹") {
                Picker(selection: $preferences.edge) {
                    ForEach(ShelfEdge.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    SettingLabel("停靠位置")
                }
                Toggle(isOn: $preferences.removeAfterDragOut) {
                    SettingLabel("拖出后从暂存夹移除", info: "把文件从暂存夹拖到别处后，自动删掉这一项。关闭后，拖出的文件仍会留在暂存夹里。")
                }
            }

            Section {
                LabeledContent("版本", value: Self.versionText)
            } header: {
                Text("关于")
            } footer: {
                Link(destination: URL(string: "https://github.com/0xb3i/tuck/issues")!) {
                    Label("反馈与支持", systemImage: "exclamationmark.bubble")
                }
                .padding(.top, 6)
            }
        }
    }

    private static var versionText: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "开发版"
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = "无法更改：\(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

// MARK: - 显示与收起

struct DisplaySettingsView: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        SettingsPage {
            Section("弹出") {
                Toggle(isOn: $preferences.showOnFileDrag) {
                    SettingLabel("拖拽文件时自动弹出", info: "开始拖拽文件时，暂存夹从屏幕边缘弹出，方便直接放进来。")
                }
            }

            Section("边缘把手") {
                Picker(selection: $preferences.triggerSize) {
                    ForEach(TriggerSize.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    SettingLabel("边缘触发区域", subtitle: "暂存夹收起后，屏幕边缘把手的大小。")
                }
                DelaySlider(
                    title: "边缘悬停多久后展开",
                    value: $preferences.revealDelay,
                    range: Preferences.revealDelayRange,
                    zeroLabel: "立即"
                )
                DelaySlider(
                    title: "鼠标离开多久后收起",
                    value: $preferences.hideDelay,
                    range: Preferences.hideDelayRange,
                    zeroLabel: nil
                )
            }
        }
    }
}

// MARK: - 快捷键

struct ShortcutSettingsView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var hotKey: ToggleHotKey

    var body: some View {
        SettingsPage {
            Section("暂存夹") {
                LabeledContent {
                    ShortcutRecorder(hotKey: hotKey, shortcut: preferences.toggleShortcut)
                } label: {
                    SettingLabel("显示或隐藏暂存夹")
                }
            }

            Section("按数字打开") {
                Toggle(isOn: $preferences.plainDigitsOnHover) {
                    SettingLabel("悬停时按 1–9 打开第几项", info: "鼠标停在暂存夹上，或用快捷键唤出后的 4 秒内有效。")
                }
                Picker(selection: $preferences.optionDigitMode) {
                    ForEach(OptionDigitMode.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    SettingLabel("⌥ + 1–9 打开第几项", subtitle: optionDigitSubtitle)
                }
            }
        }
    }

    private var optionDigitSubtitle: String {
        switch preferences.optionDigitMode {
        case .always: return "暂存夹收起时也能用，会一直占用 ⌥1–⌥9。"
        case .hover: return "只在悬停或快捷键唤出后的 4 秒内有效。"
        case .off: return "不响应 ⌥ + 数字。"
        }
    }
}

// MARK: - 共用组件

/// 统一的分组表单页：固定宽度、高度随内容，菜单式选择器、开关式 Toggle。
private struct SettingsPage<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Form { content }
            .formStyle(.grouped)
            .pickerStyle(.menu)
            .toggleStyle(.switch)
            .scrollDisabled(true)
            .frame(width: 520)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// 设置项标题：可带 ⓘ 说明气泡、常驻副标题或红色错误提示。
private struct SettingLabel: View {
    let title: String
    var info: String?
    var subtitle: String?
    var error: String?

    init(_ title: String, info: String? = nil, subtitle: String? = nil, error: String? = nil) {
        self.title = title
        self.info = info
        self.subtitle = subtitle
        self.error = error
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(title)
                if let info { InfoButton(text: info) }
            }
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error {
                Text(error)
                    .font(.subheadline)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// 标题旁的 ⓘ：点击弹出说明，悬停显示同样的提示。
private struct InfoButton: View {
    let text: String
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help(text)
        .accessibilityLabel("说明")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            Text(text)
                .font(.callout)
                .frame(width: 240, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
        }
    }
}

/// 按 0.1 秒取整的时长滑块，右侧显示当前值；不用 step 参数，避免系统画出一排刻度点。
private struct DelaySlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let zeroLabel: String?

    var body: some View {
        LabeledContent {
            HStack(spacing: 10) {
                Slider(value: Binding(get: { value }, set: { value = ($0 * 10).rounded() / 10 }), in: range)
                    .controlSize(.small)
                    .frame(width: 160)
                Text(valueText)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
        } label: {
            SettingLabel(title)
        }
    }

    private var valueText: String {
        if value < 0.05, let zeroLabel { return zeroLabel }
        return String(format: "%.1f 秒", value)
    }
}
