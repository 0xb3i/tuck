import AppKit
import Carbon.HIToolbox
import XCTest
@testable import Tuck

@MainActor
final class ShelfControllerTests: XCTestCase {
    private var sandbox: URL!
    private var store: ShelfStore!
    private var controller: ShelfController!

    override func setUp() async throws {
        _ = NSApplication.shared
        sandbox = FileManager.default.temporaryDirectory.appendingPathComponent("TuckTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
        store = ShelfStore(fileURL: sandbox.appendingPathComponent("shelf.json"))
        Preferences.shared.edge = .right
        controller = ShelfController(store: store, preferences: .shared)
    }

    override func tearDown() async throws {
        controller.hide()
        controller.handlePanel.orderOut(nil)
        try? FileManager.default.removeItem(at: sandbox)
    }

    private func addFiles(_ count: Int) throws {
        let urls = try (0..<count).map { index -> URL in
            let url = sandbox.appendingPathComponent("file\(index).txt")
            try Data("x".utf8).write(to: url)
            return url
        }
        store.add(urls)
    }

    private func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private func pointerIsOver(_ frame: NSRect) -> Bool {
        frame.insetBy(dx: -8, dy: -8).contains(NSEvent.mouseLocation)
    }

    func testHotKeyShowsShelfDockedAtRightEdgeAndTogglesOff() throws {
        try addFiles(3)
        controller.toggleFromHotKey()
        spin(0.3)
        XCTAssertTrue(controller.isShown)
        XCTAssertTrue(controller.panel.isVisible)
        XCTAssertFalse(controller.handlePanel.isVisible, "展开时不显示边缘把手")

        let screen = NSScreen.screens.first { $0.frame.intersects(controller.panel.frame) }!
        XCTAssertEqual(controller.panel.frame.maxX, screen.visibleFrame.maxX - 8, accuracy: 1)
        let expectedHeight: CGFloat = 30 + 3 * ShelfItemView.size.height + 2 * 2 + 8
        XCTAssertEqual(controller.panel.frame.height, expectedHeight, accuracy: 1)

        controller.toggleFromHotKey()
        spin(0.3)
        XCTAssertFalse(controller.isShown)
        XCTAssertFalse(controller.panel.isVisible)
        XCTAssertTrue(controller.handlePanel.isVisible, "有内容时收起后留下边缘把手")
        XCTAssertEqual(controller.handlePanel.frame.maxX, screen.frame.maxX, accuracy: 1)
    }

    func testAutoHidesAfterPointerLeaves() throws {
        try addFiles(2)
        controller.show(reason: .edgeHover)
        spin(0.2)
        try XCTSkipIf(pointerIsOver(controller.panel.frame), "测试期间鼠标正停在暂存夹上")
        XCTAssertTrue(controller.isShown)
        spin(1.0)
        XCTAssertFalse(controller.isShown, "鼠标不在暂存夹上时应自动收起")
        XCTAssertTrue(controller.handlePanel.isVisible)
    }

    func testHotKeyShowLingersBeforeAutoHide() throws {
        try addFiles(1)
        controller.show(reason: .hotKey)
        spin(0.2)
        try XCTSkipIf(pointerIsOver(controller.panel.frame), "测试期间鼠标正停在暂存夹上")
        spin(1.5)
        XCTAssertTrue(controller.isShown, "快捷键唤出后留出时间按 ⌥数字")
        spin(3.2)
        XCTAssertFalse(controller.isShown)
    }

    func testNumberKeysFollowHotKeySummonAndHide() throws {
        try addFiles(2)
        var changes: [Bool] = []
        controller.onAcceptsNumberKeysChange = { changes.append($0) }
        controller.show(reason: .hotKey)
        XCTAssertTrue(controller.acceptsNumberKeys, "⌥Q 唤出后无需移动鼠标即可按数字")
        controller.hide()
        XCTAssertFalse(controller.acceptsNumberKeys)
        XCTAssertEqual(changes, [true, false])
    }

    func testNumberKeysStayOffWhenPointerIsAway() throws {
        try addFiles(2)
        controller.show(reason: .edgeHover)
        spin(0.3)
        try XCTSkipIf(controller.panel.frame.insetBy(dx: -40, dy: -8).contains(NSEvent.mouseLocation), "测试期间鼠标正停在暂存夹附近")
        XCTAssertFalse(controller.acceptsNumberKeys, "鼠标不在暂存夹上时不占用数字键")
    }

    func testEmptyShelfLeavesNoHandle() {
        controller.show(reason: .hotKey)
        spin(0.2)
        controller.hide()
        spin(0.3)
        XCTAssertFalse(controller.handlePanel.isVisible)
    }

    func testMissingIndexWhileHiddenStaysHidden() throws {
        try addFiles(1)
        XCTAssertFalse(controller.isShown)
        controller.openItem(at: 4)
        XCTAssertFalse(controller.isShown, "收起时按不存在的序号不会弹出暂存夹")
    }

    func testOpeningMissingIndexKeepsShelfOpen() throws {
        try addFiles(1)
        controller.show(reason: .hotKey)
        controller.openItem(at: 4)
        XCTAssertTrue(controller.isShown)
    }

    func testClearingWhileShownShrinksToEmptyState() throws {
        try addFiles(4)
        controller.show(reason: .hotKey)
        spin(0.3)
        store.removeAll()
        spin(0.4)
        XCTAssertEqual(controller.panel.frame.height, 30 + 90 + 8, accuracy: 1)
    }
}

@MainActor
final class HotKeyCenterTests: XCTestCase {
    func testPlainDigitCanBeRegistered() {
        let token = HotKeyCenter.shared.register(keyCode: kVK_ANSI_9, modifiers: 0) {}
        XCTAssertNotNil(token, "不带修饰键的数字也能注册为全局热键")
        token.map(HotKeyCenter.shared.unregister)
    }

    func testDigitHotKeysCanBeReRegisteredAfterRelease() {
        let center = HotKeyCenter.shared
        let first = center.register(keyCode: kVK_ANSI_9, modifiers: optionKey | controlKey | shiftKey) {}
        XCTAssertNotNil(first)
        center.unregister(first!)
        let second = center.register(keyCode: kVK_ANSI_9, modifiers: optionKey | controlKey | shiftKey) {}
        XCTAssertNotNil(second, "收起时释放的组合键下次显示可再次注册")
        center.unregister(second!)
    }
}

@MainActor
final class PreferenceDrivenShelfTests: XCTestCase {
    private var sandbox: URL!
    private var store: ShelfStore!
    private var controller: ShelfController!
    private let preferences = Preferences.shared

    override func setUp() async throws {
        _ = NSApplication.shared
        sandbox = FileManager.default.temporaryDirectory.appendingPathComponent("TuckTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
        let file = sandbox.appendingPathComponent("a.txt")
        try Data("x".utf8).write(to: file)
        store = ShelfStore(fileURL: sandbox.appendingPathComponent("shelf.json"))
        store.add([file])
        preferences.edge = .right
        controller = ShelfController(store: store, preferences: preferences)
    }

    override func tearDown() async throws {
        controller.hide()
        controller.handlePanel.orderOut(nil)
        preferences.revealDelay = 0
        preferences.triggerSize = .standard
        preferences.hideDelay = 0.5
        try? FileManager.default.removeItem(at: sandbox)
    }

    private func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    func testRevealDelayWaitsBeforeShowingAndCancelsOnExit() {
        let handle = controller.handlePanel.contentView as! EdgeHandleView
        preferences.revealDelay = 0.3

        handle.onHoverChange?(true)
        spin(0.15)
        XCTAssertFalse(controller.isShown, "未停留满设置时长不展开")
        handle.onHoverChange?(false)
        spin(0.3)
        XCTAssertFalse(controller.isShown, "中途离开把手取消展开")

        handle.onHoverChange?(true)
        spin(0.45)
        XCTAssertTrue(controller.isShown)
    }

    func testZeroRevealDelayShowsImmediately() {
        let handle = controller.handlePanel.contentView as! EdgeHandleView
        preferences.revealDelay = 0
        handle.onHoverChange?(true)
        XCTAssertTrue(controller.isShown)
    }

    func testTriggerSizeResizesEdgeHandle() {
        controller.hide()
        preferences.triggerSize = .large
        controller.relayout()
        XCTAssertEqual(controller.handlePanel.frame.size, TriggerSize.large.handleSize)
        preferences.triggerSize = .small
        controller.relayout()
        XCTAssertEqual(controller.handlePanel.frame.size, TriggerSize.small.handleSize)
    }

    func testDelaysAreClampedToSupportedRange() {
        preferences.hideDelay = 9
        XCTAssertEqual(preferences.hideDelay, Preferences.hideDelayRange.upperBound)
        preferences.revealDelay = -1
        XCTAssertEqual(preferences.revealDelay, 0)
    }
}

final class ShortcutTests: XCTestCase {
    func testDisplayStringOrdersModifiersLikeMacOS() {
        let shortcut = Shortcut(keyCode: kVK_ANSI_K, modifiers: cmdKey | shiftKey | optionKey | controlKey, key: "K")
        XCTAssertEqual(shortcut.displayString, "⌃⌥⇧⌘K")
        XCTAssertEqual(Shortcut.defaultToggle.displayString, "⌥Q")
    }

    func testRecordingRequiresCommandOptionOrControl() {
        func event(_ code: Int, _ chars: String, _ flags: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                             context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: UInt16(code))!
        }
        XCTAssertNil(Shortcut(event: event(kVK_ANSI_Q, "q", [])), "裸字母键不能作为全局快捷键")
        XCTAssertNil(Shortcut(event: event(kVK_ANSI_Q, "Q", [.shift])), "只带 ⇧ 也不行")
        let recorded = Shortcut(event: event(kVK_ANSI_S, "s", [.control, .option]))
        XCTAssertEqual(recorded?.modifiers, controlKey | optionKey)
        XCTAssertEqual(recorded?.keyCode, kVK_ANSI_S)
        XCTAssertEqual(recorded?.displayString, "⌃⌥S")
        XCTAssertEqual(Shortcut(event: event(kVK_F5, "", []))?.displayString, "F5", "功能键可以不带修饰键")
    }
}

@MainActor
final class DigitPreferenceTests: XCTestCase {
    func testHoverModifierSetsSkipGloballyRegisteredOption() {
        let preferences = Preferences.shared
        let saved = (preferences.plainDigitsOnHover, preferences.optionDigitMode)
        defer { (preferences.plainDigitsOnHover, preferences.optionDigitMode) = saved }

        preferences.plainDigitsOnHover = true
        preferences.optionDigitMode = .always
        XCTAssertEqual(preferences.hoverDigitModifierSets, [0], "⌥ 已常驻注册，悬停时只补直接按数字")
        preferences.optionDigitMode = .hover
        XCTAssertEqual(preferences.hoverDigitModifierSets, [0, optionKey])
        preferences.plainDigitsOnHover = false
        preferences.optionDigitMode = .off
        XCTAssertEqual(preferences.hoverDigitModifierSets, [])
        XCTAssertFalse(preferences.digitsWorkOnHover)
    }
}

@MainActor
final class NumberVisibilityTests: XCTestCase {
    func testNumbersShowOnlyWhileNumberKeysWork() throws {
        _ = NSApplication.shared
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("TuckTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("a.txt")
        try Data("x".utf8).write(to: file)
        let store = ShelfStore(fileURL: dir.appendingPathComponent("s.json"))
        store.add([file])
        let preferences = Preferences.shared
        let saved = (preferences.plainDigitsOnHover, preferences.optionDigitMode)
        preferences.plainDigitsOnHover = true
        let controller = ShelfController(store: store, preferences: preferences)
        defer {
            controller.hide(); controller.handlePanel.orderOut(nil)
            (preferences.plainDigitsOnHover, preferences.optionDigitMode) = saved
        }

        let items = { controller.panel.contentView!.descendants(of: ShelfItemView.self) }
        XCTAssertFalse(items().first!.showsNumber)
        controller.show(reason: .hotKey)
        XCTAssertTrue(items().first!.showsNumber, "可按数字打开时显示序号")
        preferences.plainDigitsOnHover = false
        preferences.optionDigitMode = .off
        controller.relayout()
        XCTAssertFalse(items().first!.showsNumber, "数字键关闭时不显示序号")
        preferences.optionDigitMode = .always
        controller.relayout()
        XCTAssertTrue(items().first!.showsNumber, "只开 ⌥ + 数字时悬停也显示序号")
        controller.hide()
        XCTAssertFalse(items().first!.showsNumber)
    }
}

private extension NSView {
    func descendants<T: NSView>(of type: T.Type) -> [T] {
        subviews.flatMap { ($0 as? T).map { [$0] } ?? [] + $0.descendants(of: type) }
    }
}
