import Foundation

/// 暂存夹里的一项：只记录对原文件的引用，不复制文件。
struct ShelfItem: Identifiable, Equatable {
    let id: UUID
    var url: URL
    var bookmark: Data

    var isDirectory: Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
    }

    var isPackage: Bool {
        (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
    }
}

/// 暂存项的唯一数据源：负责增删、按书签追踪文件移动，并持久化到 Application Support。
@MainActor
final class ShelfStore {
    private(set) var items: [ShelfItem] = []
    var onChange: (() -> Void)?

    private let fileURL: URL

    init(fileURL: URL = ShelfStore.defaultFileURL) {
        self.fileURL = fileURL
        load()
    }

    var isEmpty: Bool { items.isEmpty }

    /// 追加到末尾，保证已有项的序号（⌥1…⌥9）不因新增而变化；已在暂存夹中的路径不重复添加。
    func add(_ urls: [URL]) {
        var known = Set(items.map { $0.url.path })
        var added = false
        for url in urls where url.isFileURL {
            let path = url.standardizedFileURL.path
            guard known.insert(path).inserted else { continue }
            guard let bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else { continue }
            items.append(ShelfItem(id: UUID(), url: url.standardizedFileURL, bookmark: bookmark))
            added = true
        }
        if added { commit() }
    }

    func remove(id: UUID) {
        let before = items.count
        items.removeAll { $0.id == id }
        if items.count != before { commit() }
    }

    func removeAll() {
        guard !items.isEmpty else { return }
        items.removeAll()
        commit()
    }

    /// 通过书签解析当前位置：文件被移动则更新路径，被删除则移出暂存夹。
    func refresh() {
        var changed = false
        var kept: [ShelfItem] = []
        for var item in items {
            var stale = false
            guard let resolved = try? URL(resolvingBookmarkData: item.bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale),
                  FileManager.default.fileExists(atPath: resolved.path) else {
                changed = true
                continue
            }
            if resolved.standardizedFileURL != item.url {
                item.url = resolved.standardizedFileURL
                changed = true
            }
            if stale, let fresh = try? resolved.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                item.bookmark = fresh
                changed = true
            }
            kept.append(item)
        }
        if changed {
            items = kept
            commit()
        }
    }

    // MARK: - 持久化

    private struct Record: Codable {
        let id: UUID
        let bookmark: Data
    }

    nonisolated static var defaultFileURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Tuck", isDirectory: true).appendingPathComponent("shelf.json")
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let records = try? JSONDecoder().decode([Record].self, from: data) else { return }
        items = records.compactMap { record in
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: record.bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale),
                  FileManager.default.fileExists(atPath: url.path) else { return nil }
            return ShelfItem(id: record.id, url: url.standardizedFileURL, bookmark: record.bookmark)
        }
    }

    private func commit() {
        save()
        onChange?()
    }

    private func save() {
        let records = items.map { Record(id: $0.id, bookmark: $0.bookmark) }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(records).write(to: fileURL, options: .atomic)
        } catch {
            NSLog("Tuck: 保存暂存夹失败：\(error.localizedDescription)")
        }
    }
}
