import AppKit
import QuickLookThumbnailing

@MainActor
protocol ShelfItemViewDelegate: AnyObject {
    func itemViewOpen(_ view: ShelfItemView)
    func itemViewReveal(_ view: ShelfItemView)
    func itemViewRemove(_ view: ShelfItemView)
    func itemViewDragBegan(_ view: ShelfItemView)
    func itemView(_ view: ShelfItemView, dragEndedWith operation: NSDragOperation)
}

/// 暂存夹中的单个文件：缩略图 + 文件名 + 序号角标，可拖出、双击打开、右键操作。
final class ShelfItemView: NSView, NSDraggingSource {
    static let size = NSSize(width: 124, height: 88)
    private static let iconSide: CGFloat = 52

    let item: ShelfItem
    weak var delegate: ShelfItemViewDelegate?

    private let iconView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let numberLabel = NSTextField(labelWithString: "")
    private let removeButton = NSButton()
    private var mouseDownEvent: NSEvent?
    private var isHovered = false { didSet { updateAppearance() } }

    init(item: ShelfItem, index: Int) {
        self.item = item
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        wantsLayer = true
        layer?.cornerRadius = 10
        toolTip = item.url.path

        iconView.image = NSWorkspace.shared.icon(forFile: item.url.path)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.unregisterDraggedTypes()

        nameLabel.stringValue = FileManager.default.displayName(atPath: item.url.path)
        nameLabel.font = .systemFont(ofSize: 11)
        nameLabel.textColor = .labelColor
        nameLabel.alignment = .center
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.maximumNumberOfLines = 1

        // 序号平时隐藏，只在按数字能打开时出现（见 showsNumber）。
        numberLabel.stringValue = index < 9 ? "\(index + 1)" : ""
        numberLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        numberLabel.textColor = .tertiaryLabelColor
        numberLabel.alphaValue = 0

        removeButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "从暂存夹移除")
        removeButton.isBordered = false
        removeButton.contentTintColor = .secondaryLabelColor
        removeButton.imageScaling = .scaleProportionallyUpOrDown
        removeButton.target = self
        removeButton.action = #selector(removeClicked)
        removeButton.toolTip = "从暂存夹移除"
        removeButton.isHidden = true

        for view in [iconView, nameLabel, numberLabel, removeButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.size.width),
            heightAnchor.constraint(equalToConstant: Self.size.height),

            iconView.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.widthAnchor.constraint(equalToConstant: Self.iconSide),
            iconView.heightAnchor.constraint(equalToConstant: Self.iconSide),

            nameLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 4),
            nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            nameLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),

            numberLabel.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            numberLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),

            removeButton.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            removeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            removeButton.widthAnchor.constraint(equalToConstant: 16),
            removeButton.heightAnchor.constraint(equalToConstant: 16),
        ])

        loadThumbnail()
        updateAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - 外观

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    /// 是否显示序号；随暂存夹“可按数字打开”的状态淡入淡出。
    var showsNumber = false {
        didSet {
            guard showsNumber != oldValue else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                numberLabel.animator().alphaValue = showsNumber ? 1 : 0
            }
        }
    }

    private func updateAppearance() {
        layer?.backgroundColor = isHovered ? NSColor.white.withAlphaComponent(0.12).cgColor : NSColor.clear.cgColor
        removeButton.isHidden = !isHovered
    }

    /// 文件夹与应用包用系统图标；普通文件用 Quick Look 的图标模式缩略图，
    /// 即访达图标视图里的样式（文档带折角纸张、图片带白边和阴影）。
    private func loadThumbnail() {
        guard !item.isDirectory else { return }
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(
            fileAt: item.url,
            size: CGSize(width: Self.iconSide, height: Self.iconSide),
            scale: scale,
            representationTypes: .thumbnail
        )
        request.iconMode = true
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] representation, _ in
            guard let image = representation?.nsImage else { return }
            DispatchQueue.main.async { self?.iconView.image = image }
        }
    }

    // MARK: - 鼠标

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownEvent else { return }
        let dx = event.locationInWindow.x - start.locationInWindow.x
        let dy = event.locationInWindow.y - start.locationInWindow.y
        guard dx * dx + dy * dy > 9 else { return }
        mouseDownEvent = nil

        let draggingItem = NSDraggingItem(pasteboardWriter: item.url as NSURL)
        let image = iconView.image ?? NSWorkspace.shared.icon(forFile: item.url.path)
        let iconFrame = convert(iconView.frame, from: iconView.superview)
        draggingItem.setDraggingFrame(iconFrame, contents: image)
        delegate?.itemViewDragBegan(self)
        beginDraggingSession(with: [draggingItem], event: start, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownEvent = nil
        if event.clickCount == 2 {
            delegate?.itemViewOpen(self)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: item.isDirectory && !item.isPackage ? "打开文件夹" : "打开", action: #selector(openClicked), keyEquivalent: "").target = self
        menu.addItem(withTitle: "在访达中显示", action: #selector(revealClicked), keyEquivalent: "").target = self
        menu.addItem(withTitle: "拷贝路径", action: #selector(copyPathClicked), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "从暂存夹移除", action: #selector(removeClicked), keyEquivalent: "").target = self
        return menu
    }

    @objc private func openClicked() { delegate?.itemViewOpen(self) }
    @objc private func revealClicked() { delegate?.itemViewReveal(self) }
    @objc private func removeClicked() { delegate?.itemViewRemove(self) }

    @objc private func copyPathClicked() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.url.path, forType: .string)
    }

    // MARK: - NSDraggingSource

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .move, .link, .generic] : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        delegate?.itemView(self, dragEndedWith: operation)
    }
}
