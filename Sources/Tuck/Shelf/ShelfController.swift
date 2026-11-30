import AppKit

/// 暂存夹的显示状态机。
///
/// 显示：系统内开始拖拽文件、按唤出快捷键、鼠标在边缘把手上停留够久。
/// 收起：没有拖拽进行时，鼠标离开暂存夹超过设置的时长即自动收起；有内容时只在屏幕边缘留下细把手。
@MainActor
final class ShelfController: NSObject {
    enum ShowReason {
        case fileDrag
        case hotKey
        case edgeHover
    }

    /// 用快捷键唤出、鼠标尚未移入时，保留多久再收起（期间可按数字打开）。
    private let hotKeyLinger: TimeInterval = 4

    private let width: CGFloat = ShelfItemView.size.width + 16
    private let headerHeight: CGFloat = 30
    private let itemSpacing: CGFloat = 2
    private let edgeInset: CGFloat = 8
    private var handleSize: NSSize { preferences.triggerSize.handleSize }

    private let store: ShelfStore
    private let preferences: Preferences
    let panel: FloatingPanel
    let handlePanel: FloatingPanel
    private let backdrop = ShelfBackdropView()
    private let stack = NSStackView()
    private let scrollView = NSScrollView()
    private let countLabel = NSTextField(labelWithString: "")
    private let clearButton = NSButton()
    private let settingsButton = NSButton()
    private let emptyLabel = NSTextField(labelWithString: "把文件拖到这里")

    private(set) var isShown = false
    /// 鼠标停在暂存夹上，或刚用 ⌥Q 唤出时，数字键 1…9 直接打开对应项。
    private(set) var acceptsNumberKeys = false {
        didSet {
            guard acceptsNumberKeys != oldValue else { return }
            updateNumberVisibility()
            onAcceptsNumberKeysChange?(acceptsNumberKeys)
        }
    }
    var onAcceptsNumberKeysChange: ((Bool) -> Void)?
    var onOpenSettings: (() -> Void)?

    private var pollTimer: Timer?
    private var lastPointerInside = Date()
    private var keepUntil = Date()
    private var isWatchingFileDrag = false
    private var isDraggingOut = false
    private var currentScreen: NSScreen?
    private var pendingReveal: DispatchWorkItem?

    init(store: ShelfStore, preferences: Preferences) {
        self.store = store
        self.preferences = preferences
        panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 140, height: 200))
        handlePanel = FloatingPanel(contentRect: NSRect(origin: .zero, size: preferences.triggerSize.handleSize))
        super.init()
        panel.hasShadow = true
        buildContent()
        buildHandle()
        store.onChange = { [weak self] in self?.reload() }
        reload()
    }

    // MARK: - 构建界面

    private func buildContent() {
        panel.contentView = backdrop
        backdrop.onDropFiles = { [weak self] urls in self?.store.add(urls) }
        backdrop.onDragHover = { [weak self] in self?.lastPointerInside = Date() }

        countLabel.font = .systemFont(ofSize: 11, weight: .medium)
        countLabel.textColor = .secondaryLabelColor

        configureHeaderButton(clearButton, symbol: "trash", title: "清空暂存夹", action: #selector(clearAll))
        configureHeaderButton(settingsButton, symbol: "gearshape", title: "设置", action: #selector(openSettings))
        let headerButtons = NSStackView(views: [clearButton, settingsButton])
        headerButtons.orientation = .horizontal
        headerButtons.spacing = 8

        emptyLabel.font = .systemFont(ofSize: 12)
        emptyLabel.textColor = .tertiaryLabelColor
        emptyLabel.alignment = .center

        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = itemSpacing
        stack.translatesAutoresizingMaskIntoConstraints = false

        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        scrollView.documentView = document
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.automaticallyAdjustsContentInsets = false

        for view in [countLabel, headerButtons, emptyLabel, scrollView] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            backdrop.addSubview(view)
        }
        NSLayoutConstraint.activate([
            countLabel.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor, constant: 14),
            countLabel.centerYAnchor.constraint(equalTo: backdrop.topAnchor, constant: headerHeight / 2 + 2),
            headerButtons.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor, constant: -10),
            headerButtons.centerYAnchor.constraint(equalTo: countLabel.centerYAnchor),

            scrollView.topAnchor.constraint(equalTo: backdrop.topAnchor, constant: headerHeight),
            scrollView.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor, constant: -edgeInset),

            document.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
            stack.topAnchor.constraint(equalTo: document.topAnchor),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: backdrop.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
        ])
    }

    private func configureHeaderButton(_ button: NSButton, symbol: String, title: String, action: Selector) {
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = title
        button.target = self
        button.action = action
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 18),
            button.heightAnchor.constraint(equalToConstant: 18),
        ])
    }

    private func buildHandle() {
        let handle = EdgeHandleView(frame: NSRect(origin: .zero, size: handleSize))
        handle.toolTip = "Tuck 暂存夹"
        handle.onHoverChange = { [weak self] inside in self?.handleHoverChanged(inside) }
        handle.onReveal = { [weak self] in self?.show(reason: .edgeHover) }
        handlePanel.contentView = handle
        handlePanel.hasShadow = false
    }

    /// 鼠标在把手上停留满设置的时长才展开，避免路过屏幕边缘时误触发。
    private func handleHoverChanged(_ inside: Bool) {
        pendingReveal?.cancel()
        pendingReveal = nil
        guard inside else { return }
        let delay = preferences.revealDelay
        guard delay > 0 else {
            show(reason: .edgeHover)
            return
        }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.show(reason: .edgeHover) }
        }
        pendingReveal = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: - 数据

    private func reload() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, item) in store.items.enumerated() {
            let view = ShelfItemView(item: item, index: index)
            view.delegate = self
            stack.addArrangedSubview(view)
        }
        updateNumberVisibility()
        let count = store.items.count
        countLabel.stringValue = count == 0 ? "暂存夹" : "\(count) 项"
        clearButton.isHidden = count == 0
        emptyLabel.isHidden = count > 0
        scrollView.isHidden = count == 0
        if isShown {
            panel.setFrame(shelfFrame(on: currentScreen ?? screenUnderPointer()), display: true, animate: true)
        }
        updateHandle()
    }

    /// 序号只在按数字能打开时显示；数字键关闭时始终隐藏。
    private func updateNumberVisibility() {
        let visible = acceptsNumberKeys && preferences.digitsWorkOnHover
        for case let view as ShelfItemView in stack.arrangedSubviews {
            view.showsNumber = visible
        }
    }

    @objc private func clearAll() {
        store.removeAll()
    }

    @objc private func openSettings() {
        onOpenSettings?()
    }

    // MARK: - 显示与收起

    func toggleFromHotKey() {
        isShown ? hide() : show(reason: .hotKey)
    }

    func show(reason: ShowReason) {
        let now = Date()
        switch reason {
        case .fileDrag:
            isWatchingFileDrag = true
        case .hotKey:
            keepUntil = now.addingTimeInterval(hotKeyLinger)
        case .edgeHover:
            break
        }
        lastPointerInside = now
        pendingReveal?.cancel()
        pendingReveal = nil
        guard !isShown else {
            updateNumberKeys(now: now)
            return
        }

        store.refresh()
        let screen = screenUnderPointer()
        currentScreen = screen
        let target = shelfFrame(on: screen)
        let offset: CGFloat = preferences.edge == .right ? 24 : -24
        panel.setFrame(target.offsetBy(dx: offset, dy: 0), display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(target, display: true)
            panel.animator().alphaValue = 1
        }
        isShown = true
        handlePanel.orderOut(nil)
        startPolling()
        updateNumberKeys(now: now)
    }

    func hide() {
        guard isShown else { return }
        isShown = false
        isWatchingFileDrag = false
        stopPolling()
        let offset: CGFloat = preferences.edge == .right ? 24 : -24
        let target = panel.frame.offsetBy(dx: offset, dy: 0)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.14
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(target, display: true)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isShown else { return }
                self.panel.orderOut(nil)
            }
        })
        acceptsNumberKeys = false
        updateHandle()
    }

    /// 偏好（停靠边、触发区域）变化后重新摆放。
    func relayout() {
        if isShown {
            panel.setFrame(shelfFrame(on: currentScreen ?? screenUnderPointer()), display: true)
        }
        updateHandle()
        updateNumberVisibility()
    }

    private func updateHandle() {
        guard !isShown, !store.isEmpty else {
            handlePanel.orderOut(nil)
            return
        }
        let screen = currentScreen ?? screenUnderPointer()
        let visible = screen.frame
        let x = preferences.edge == .right ? visible.maxX - handleSize.width : visible.minX
        let y = screen.visibleFrame.midY - handleSize.height / 2
        handlePanel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: handleSize), display: true)
        handlePanel.orderFrontRegardless()
    }

    private func shelfFrame(on screen: NSScreen) -> NSRect {
        let visible = screen.visibleFrame
        let count = CGFloat(store.items.count)
        let contentHeight = count == 0
            ? 90
            : count * ShelfItemView.size.height + max(0, count - 1) * itemSpacing
        let height = min(headerHeight + contentHeight + edgeInset, visible.height * 0.85)
        let x = preferences.edge == .right ? visible.maxX - width - edgeInset : visible.minX + edgeInset
        let y = visible.midY - height / 2
        return NSRect(x: x, y: y, width: width, height: height).integral
    }

    private func screenUnderPointer() -> NSScreen {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    // MARK: - 自动收起

    private func startPolling() {
        pollTimer?.invalidate()
        // 仅在默认 run loop 模式下运行：右键菜单展开或正在从暂存夹拖出文件时暂停判断，避免中途收起。
        let timer = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .default)
        pollTimer = timer
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    /// 暂存夹本身加上它与屏幕边缘之间的空隙：鼠标推到屏幕边上也算停在暂存夹上。
    private var hoverRegion: NSRect {
        let frame = panel.frame.insetBy(dx: -4, dy: -4)
        guard let screen = currentScreen else { return frame }
        return preferences.edge == .right
            ? frame.union(NSRect(x: frame.maxX, y: frame.minY, width: screen.frame.maxX - frame.maxX, height: frame.height))
            : frame.union(NSRect(x: screen.frame.minX, y: frame.minY, width: frame.minX - screen.frame.minX, height: frame.height))
    }

    private var isPointerOverShelf: Bool {
        hoverRegion.contains(NSEvent.mouseLocation)
    }

    private func updateNumberKeys(now: Date) {
        acceptsNumberKeys = isShown && (isPointerOverShelf || now <= keepUntil)
    }

    private func tick() {
        let now = Date()
        updateNumberKeys(now: now)
        if isWatchingFileDrag {
            if DragWatcher.isLeftButtonDown {
                lastPointerInside = now
                return
            }
            // 拖拽刚结束：给放下动作留出处理时间。
            isWatchingFileDrag = false
            lastPointerInside = now
        }
        if isDraggingOut { lastPointerInside = now; return }

        if isPointerOverShelf {
            lastPointerInside = now
            keepUntil = .distantPast
            return
        }
        let delay = store.isEmpty ? 0.25 : preferences.hideDelay
        if now > keepUntil, now.timeIntervalSince(lastPointerInside) > delay {
            hide()
        }
    }

    // MARK: - 打开

    /// 由数字键 1…9 或 ⌥1…⌥9 触发（⌥ 随时可用时暂存夹收起也会触发）；index 从 0 开始。
    func openItem(at index: Int) {
        // 收起期间文件可能被移动，先跟到新位置再打开。
        if !isShown { store.refresh() }
        guard store.items.indices.contains(index) else {
            NSSound.beep()
            return
        }
        open(store.items[index])
        hide()
    }

    private func open(_ item: ShelfItem) {
        // 对文件夹调用 open 会在访达中进入该文件夹本身，而不是显示其父目录。
        if !NSWorkspace.shared.open(item.url) {
            NSSound.beep()
        }
    }
}

extension ShelfController: ShelfItemViewDelegate {
    func itemViewOpen(_ view: ShelfItemView) {
        open(view.item)
    }

    func itemViewReveal(_ view: ShelfItemView) {
        NSWorkspace.shared.activateFileViewerSelecting([view.item.url])
    }

    func itemViewRemove(_ view: ShelfItemView) {
        store.remove(id: view.item.id)
    }

    func itemViewDragBegan(_ view: ShelfItemView) {
        isDraggingOut = true
    }

    func itemView(_ view: ShelfItemView, dragEndedWith operation: NSDragOperation) {
        isDraggingOut = false
        lastPointerInside = Date()
        if !operation.isEmpty, preferences.removeAfterDragOut {
            store.remove(id: view.item.id)
        }
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
