import Foundation

// The caller serializes transactions. Publish changes only after a successful replacement.
public final class LibraryStore {
    public private(set) var loadFailed = false
    public private(set) var loadedExisting = false
    public let url: URL
    public init(url: URL) { self.url = url }

    public func load() throws -> LibraryData {
        loadedExisting = false
        let previouslyFailed = loadFailed
        loadFailed = true
        let bytes: Data
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            bytes = try handle.readToEnd() ?? Data()
        } catch {
            let code = (error as? CocoaError)?.code
            let missing = code == .fileReadNoSuchFile || code == .fileNoSuchFile ||
                (error as? POSIXError)?.code == .ENOENT
            guard missing && !previouslyFailed else { throw error }
            loadFailed = false
            return LibraryData()
        }
        // An absent book list cannot authorize removal of any local files.
        struct UUIDEntry: Decodable { let id: UUID }
        struct Inventory: Decodable { let books: [UUIDEntry] }
        let decoder = JSONDecoder()
        _ = try decoder.decode(Inventory.self, from: bytes)
        let data = try decoder.decode(LibraryData.self, from: bytes)
        guard Set(data.books.map(\.id)).count == data.books.count,
              data.books.allSatisfy({ $0.pageCount > 0 && (0..<$0.pageCount).contains($0.pageIndex) }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        loadFailed = false
        loadedExisting = true
        return data
    }

    public func save(_ data: LibraryData) throws {
        guard !loadFailed else { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(data).write(to: url, options: .atomic)
    }

    public func put(_ book: BookRecord, in data: inout LibraryData) throws {
        var next = data
        next.books.removeAll { $0.id == book.id }
        next.pendingAssetDeletes[book.id] = nil
        next.deletedBooks[book.id] = nil
        var value = book
        guard value.pageCount > 0 else { throw CocoaError(.fileReadCorruptFile) }
        value.pageIndex = min(max(0, book.pageIndex), book.pageCount - 1)
        value.bookmarks = []
        for mark in book.bookmarks { value.insertPreservingDate(mark) }
        next.books.append(value)
        try save(next)
        data = next
    }

    public func delete(_ id: UUID, in data: inout LibraryData, at date: Date = Date()) throws {
        var next = data
        if let book = next.books.first(where: { $0.id == id }) {
            next.pendingAssetDeletes[id] = Set([book.remotePDFFileId, book.remoteCoverFileId].compactMap { $0 })
        }
        next.deletedBooks[id] = date
        next.books.removeAll { $0.id == id }
        try save(next)
        data = next
    }
}
