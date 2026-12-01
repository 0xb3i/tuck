import AppKit

/// 监听系统内任意位置开始拖拽文件，用于在拖拽开始时弹出暂存夹。
///
/// 原理：拖拽开始时系统会写入拖拽剪贴板（changeCount 变化）。全局鼠标事件监听不需要额外权限，
/// 但拖拽会话由系统接管后，全局 leftMouseDragged / mouseUp 不一定送达，只靠拖动事件会漏掉触发。
/// 因此按下左键后改为定时轮询拖拽剪贴板，直到松开左键；拖动事件仍作为更及时的补充检查。
@MainActor
final class DragWatcher {
    var onFileDragBegan: (() -> Void)?

    private let pollInterval: TimeInterval = 0.05

    private var monitors: [Any] = []
    private var pollTimer: Timer?
    private var changeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
    private var reportedThisPress = false

    func start() {
        if let down = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseDown() }
        }) {
            monitors.append(down)
        }
        if let dragged = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.checkForFileDrag() }
        }) {
            monitors.append(dragged)
        }
    }

    static var isLeftButtonDown: Bool {
        NSEvent.pressedMouseButtons & 1 != 0
    }

    private func mouseDown() {
        changeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
        reportedThisPress = false
        startPolling()
    }

    private func startPolling() {
        pollTimer?.invalidate()
        // 加到 common 模式：其他应用的拖拽进行中，本应用的 run loop 也可能处于事件跟踪模式。
        let timer = Timer(timeInterval: pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func poll() {
        checkForFileDrag()
        if reportedThisPress || !Self.isLeftButtonDown {
            stopPolling()
        }
    }

    private func checkForFileDrag() {
        guard !reportedThisPress else { return }
        let pasteboard = NSPasteboard(name: .drag)
        guard pasteboard.changeCount != changeCountAtMouseDown,
              pasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) else { return }
        reportedThisPress = true
        onFileDragBegan?()
    }
}
