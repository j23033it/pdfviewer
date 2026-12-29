import Foundation

public enum ReadingDirection: String, Codable, Sendable, CaseIterable {
    case leftToRight = "左開き", rightToLeft = "右開き"
}

public enum PageSpreadMode: String, Codable, Sendable {
    case single, twoUp
}

public enum BookshelfSortOrder: String, Codable, Sendable, CaseIterable {
    case recent = "最近読んだ順", added = "追加順", title = "タイトル順"
}

public struct AppSettings: Codable, Sendable {
    public var hapticsEnabled = true
    public var direction = ReadingDirection.leftToRight
    public var spread = PageSpreadMode.single
    public var sort = BookshelfSortOrder.recent
    public init() {}
}

public struct LibraryData: Codable, Sendable {
    public var books: [BookRecord] = []
    public var settings = AppSettings()
    public init() {}
}

public struct BookmarkRecord: Codable, Identifiable, Sendable {
    public var id = UUID()
    public var pageIndex: Int
    public var memo = ""
    public init(pageIndex: Int) { self.pageIndex = pageIndex }
}

public struct BookRecord: Codable, Identifiable, Sendable {
    public let id: UUID
    public var sourceName: String?
    public var title: String
    public let pageCount: Int
    public let bytes: Int64
    public var pageIndex = 0
    public var direction: ReadingDirection
    public var spread: PageSpreadMode
    public var added = Date()
    public var lastRead: Date?
    public var bookmarks: [BookmarkRecord] = []

    public init(id: UUID, title: String, pageCount: Int, bytes: Int64, settings: AppSettings) {
        self.id = id
        self.title = title
        self.pageCount = pageCount
        self.bytes = bytes
        direction = settings.direction
        spread = settings.spread
    }

    public mutating func put(_ mark: BookmarkRecord) {
        guard (0..<pageCount).contains(mark.pageIndex) else { return }
        bookmarks.removeAll { $0.id == mark.id || $0.pageIndex == mark.pageIndex }
        bookmarks.append(mark)
        bookmarks.sort { $0.pageIndex < $1.pageIndex }
    }

    public mutating func remove(_ id: UUID) { bookmarks.removeAll { $0.id == id } }
}

public struct OutlineNode: Identifiable, Sendable {
    public let id = UUID()
    public let title: String
    public let pageIndex: Int?
    public let children: [OutlineNode]?
    public init(title: String, pageIndex: Int?, children: [OutlineNode]) {
        self.title = title
        self.pageIndex = pageIndex
        self.children = children.isEmpty ? nil : children
    }

    public func chapter(at index: Int) -> OutlineNode? {
        var best: OutlineNode?
        updateChapter(at: index, best: &best)
        return best
    }

    public static func chapter(in nodes: [OutlineNode], at index: Int) -> OutlineNode? {
        var best: OutlineNode?
        for node in nodes { node.updateChapter(at: index, best: &best) }
        return best
    }

    private func updateChapter(at index: Int, best: inout OutlineNode?) {
        // 同じ開始ページでは、親より後に訪れる子や後続の項目を優先する。
        if let pageIndex, pageIndex <= index, pageIndex >= (best?.pageIndex ?? -1) {
            best = self
        }
        for child in children ?? [] { child.updateChapter(at: index, best: &best) }
    }
}

public struct SearchHit: Identifiable, Sendable {
    public let id = UUID()
    public let pageIndex: Int
    public let range: NSRange
    public let before: String
    public let match: String
    public let after: String
}

extension AppSettings {
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        hapticsEnabled = try values.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? true
        direction = try values.decodeIfPresent(ReadingDirection.self, forKey: .direction) ?? .leftToRight
        spread = try values.decodeIfPresent(PageSpreadMode.self, forKey: .spread) ?? .single
        sort = try values.decodeIfPresent(BookshelfSortOrder.self, forKey: .sort) ?? .recent
    }
}

extension LibraryData {
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        books = try values.decodeIfPresent([BookRecord].self, forKey: .books) ?? []
        settings = try values.decodeIfPresent(AppSettings.self, forKey: .settings) ?? AppSettings()
    }
}

extension BookmarkRecord {
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        pageIndex = try values.decodeIfPresent(Int.self, forKey: .pageIndex) ?? 0
        memo = try values.decodeIfPresent(String.self, forKey: .memo) ?? ""
    }
}

extension BookRecord {
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        title = try values.decodeIfPresent(String.self, forKey: .title) ?? "無題"
        sourceName = try values.decodeIfPresent(String.self, forKey: .sourceName)
        pageCount = try values.decode(Int.self, forKey: .pageCount)
        bytes = try values.decodeIfPresent(Int64.self, forKey: .bytes) ?? 0
        pageIndex = try values.decodeIfPresent(Int.self, forKey: .pageIndex) ?? 0
        direction = try values.decodeIfPresent(ReadingDirection.self, forKey: .direction) ?? .leftToRight
        spread = try values.decodeIfPresent(PageSpreadMode.self, forKey: .spread) ?? .single
        added = try values.decodeIfPresent(Date.self, forKey: .added) ?? .distantPast
        lastRead = try values.decodeIfPresent(Date.self, forKey: .lastRead)
        for mark in try values.decodeIfPresent([BookmarkRecord].self, forKey: .bookmarks) ?? [] { put(mark) }
    }
}
