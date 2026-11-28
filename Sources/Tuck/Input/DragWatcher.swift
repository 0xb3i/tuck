import AppKit

/// 监听系统内任意位置开始拖拽文件，用于在拖拽开始时弹出暂存夹。
///
/// 原理：拖拽开始时系统会写入拖拽剪贴板（changeCount 变化）。全局鼠标事件监听不需要额外权限；
/// 拖拽结束统一以“左键已松开”为准，因为拖拽会话期间全局 mouseUp 不一定送达。
@MainActor
final class DragWatcher {
    var onFileDragBegan: (() -> Void)?

    private var monitors: [Any] = []
    private var changeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
    private var reportedThisPress = false

    func start() {
        if let down = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseDown() }
        }) {
            monitors.append(down)
        }
        if let dragged = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseDragged() }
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
    }

    private func mouseDragged() {
        guard !reportedThisPress else { return }
        let pasteboard = NSPasteboard(name: .drag)
        guard pasteboard.changeCount != changeCountAtMouseDown,
              pasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) else { return }
        reportedThisPress = true
        onFileDragBegan?()
    }
}
