import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var hotKey: ToggleHotKey

    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("快捷键") {
                LabeledContent("显示或隐藏暂存夹") {
                    ShortcutRecorder(hotKey: hotKey, shortcut: preferences.toggleShortcut)
                }
                Picker(selection: $preferences.numberKeyMode) {
                    ForEach(NumberKeyMode.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    Text("按数字打开第几项")
                    Text("鼠标停在暂存夹上，或用快捷键唤出后的 4 秒内有效")
                }
            }

            Section("显示与收起") {
                Toggle("拖拽文件时自动弹出", isOn: $preferences.showOnFileDrag)
                Picker(selection: $preferences.triggerSize) {
                    ForEach(TriggerSize.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    Text("边缘触发区域")
                    Text("暂存夹收起后，屏幕边缘把手的大小")
                }
                .pickerStyle(.segmented)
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

            Section("通用") {
                Picker("停靠位置", selection: $preferences.edge) {
                    ForEach(ShelfEdge.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("拖出后从暂存夹移除", isOn: $preferences.removeAfterDragOut)
                Toggle(isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin)) {
                    Text("登录时启动")
                    if let loginError {
                        Text(loginError).foregroundStyle(.red)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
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

/// 按 0.1 秒取整的时长滑块，右侧显示当前值；不用 step 参数，避免系统画出一排刻度点。
private struct DelaySlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let zeroLabel: String?

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                Slider(value: Binding(get: { value }, set: { value = ($0 * 10).rounded() / 10 }), in: range)
                    .frame(width: 168)
                Text(valueText)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
        }
    }

    private var valueText: String {
        if value < 0.05, let zeroLabel { return zeroLabel }
        return String(format: "%.1f 秒", value)
    }
}
