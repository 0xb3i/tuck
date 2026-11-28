import AppKit

/// 不抢焦点的浮动面板：显示在所有桌面与全屏应用之上，点击它不会让当前应用失去前台。
final class FloatingPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// 灰色半透明的毛玻璃底板，同时作为文件拖入的目标区域。
final class ShelfBackdropView: NSVisualEffectView {
    var onDropFiles: (([URL]) -> Void)?
    var onDragHover: (() -> Void)?

    private static let cornerRadius: CGFloat = 14
    private let dropHighlight = CALayer()
    private var isDropTargeted = false { didSet { dropHighlight.isHidden = !isDropTargeted } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        appearance = NSAppearance(named: .darkAqua)
        // 毛玻璃材质只能用 maskImage 裁圆角；图层圆角裁不住“透出窗口背后”的材质，边角会露出浅色直角。
        maskImage = Self.roundedMask(radius: Self.cornerRadius)
        wantsLayer = true
        dropHighlight.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor
        dropHighlight.cornerRadius = Self.cornerRadius
        dropHighlight.isHidden = true
        layer?.addSublayer(dropHighlight)
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        dropHighlight.frame = bounds
        // 阴影按窗口内容的透明度计算，尺寸变化后需要按圆角轮廓重算，否则仍是直角阴影。
        window?.invalidateShadow()
    }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    private func fileURLs(from info: NSDraggingInfo) -> [URL] {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        return urls ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDragHover?()
        // 从暂存夹自身拖出的项不再落回暂存夹。
        guard sender.draggingSource as? ShelfItemView == nil, !fileURLs(from: sender).isEmpty else { return [] }
        isDropTargeted = true
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        onDragHover?()
        return isDropTargeted ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isDropTargeted = false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isDropTargeted = false
        let urls = fileURLs(from: sender)
        guard !urls.isEmpty else { return false }
        onDropFiles?(urls)
        return true
    }
}

/// 暂存夹收起后留在屏幕边缘的细把手：鼠标停留（按设置的延迟）、点击或拖着文件经过时展开暂存夹。
final class EdgeHandleView: NSView {
    /// 鼠标进入或离开把手。
    var onHoverChange: ((Bool) -> Void)?
    /// 需要立即展开（点击、拖着文件经过）。
    var onReveal: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let pill = bounds.insetBy(dx: (bounds.width - 5) / 2, dy: 0)
        NSColor(white: 0.45, alpha: 0.75).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 2.5, yRadius: 2.5).fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    override func mouseEntered(with event: NSEvent) { onHoverChange?(true) }
    override func mouseExited(with event: NSEvent) { onHoverChange?(false) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onReveal?() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        onReveal?()
        return []
    }
}
