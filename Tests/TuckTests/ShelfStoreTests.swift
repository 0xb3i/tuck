import XCTest
@testable import Tuck

@MainActor
final class ShelfStoreTests: XCTestCase {
    private var sandbox: URL!

    override func setUp() async throws {
        sandbox = FileManager.default.temporaryDirectory.appendingPathComponent("TuckTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: sandbox)
    }

    private func makeFile(_ name: String) throws -> URL {
        let url = sandbox.appendingPathComponent(name)
        try Data("x".utf8).write(to: url)
        return url
    }

    private func makeFolder(_ name: String) throws -> URL {
        let url = sandbox.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private var storeFile: URL { sandbox.appendingPathComponent("shelf.json") }

    func testAddAppendsInOrderAndSkipsDuplicates() throws {
        let a = try makeFile("a.txt"), b = try makeFolder("B"), c = try makeFile("c.txt")
        let store = ShelfStore(fileURL: storeFile)
        store.add([a, b])
        store.add([b, c, c])
        XCTAssertEqual(store.items.map(\.url.lastPathComponent), ["a.txt", "B", "c.txt"])
        XCTAssertTrue(store.items[1].isDirectory)
    }

    func testPersistsAcrossInstances() throws {
        let a = try makeFile("a.txt"), b = try makeFolder("B")
        let first = ShelfStore(fileURL: storeFile)
        first.add([a, b])
        let second = ShelfStore(fileURL: storeFile)
        XCTAssertEqual(second.items.map(\.url.lastPathComponent), ["a.txt", "B"])
        XCTAssertEqual(second.items.map(\.id), first.items.map(\.id))
    }

    func testRefreshFollowsMovedFileAndDropsDeletedOne() throws {
        let moved = try makeFile("moved.txt"), deleted = try makeFile("deleted.txt")
        let store = ShelfStore(fileURL: storeFile)
        store.add([moved, deleted])

        let destination = try makeFolder("dest").appendingPathComponent("moved.txt")
        try FileManager.default.moveItem(at: moved, to: destination)
        try FileManager.default.removeItem(at: deleted)
        store.refresh()

        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items[0].url.resolvingSymlinksInPath().path, destination.resolvingSymlinksInPath().path)
    }

    func testRemoveAndClearNotifyChange() throws {
        let a = try makeFile("a.txt"), b = try makeFile("b.txt")
        let store = ShelfStore(fileURL: storeFile)
        var changes = 0
        store.onChange = { changes += 1 }
        store.add([a, b])
        store.remove(id: store.items[0].id)
        XCTAssertEqual(store.items.map(\.url.lastPathComponent), ["b.txt"])
        store.removeAll()
        XCTAssertTrue(store.isEmpty)
        XCTAssertEqual(changes, 3)
    }
}
