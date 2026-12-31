import Foundation

public enum SyncMerger {
    public static func merge(local: LibraryData, remote: LibraryData) -> LibraryData {
        var result = LibraryData()
        result.settings = remote.settings.updatedAt > local.settings.updatedAt ? remote.settings : local.settings
        result.deletedBooks = local.deletedBooks.merging(remote.deletedBooks, uniquingKeysWith: max)
        let groups = Dictionary(grouping: local.books + remote.books, by: \.id)
        for id in groups.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let copies = groups[id], var book = copies.first else { continue }
            if let deletion = result.deletedBooks[id], copies.allSatisfy({
                deletion >= max($0.added, $0.updatedAt, $0.readingStateUpdatedAt, $0.bookmarksUpdatedAt)
            }) { continue }
            for other in copies.dropFirst() { book = combine(book, other) }
            if let deletion = result.deletedBooks[id] {
                if book.remotePDFUpdatedAt <= deletion {
                    book.remotePDFFileId = nil
                    book.remotePDFUpdatedAt = deletion
                }
                if book.remoteCoverUpdatedAt <= deletion {
                    book.remoteCoverFileId = nil
                    book.remoteCoverUpdatedAt = deletion
                }
            }
            book.pageIndex = min(max(0, book.pageIndex), max(1, book.pageCount) - 1)
            result.books.append(book)
        }
        return result
    }

    private static func combine(_ a: BookRecord, _ b: BookRecord) -> BookRecord {
        let (first, second) = b.updatedAt > a.updatedAt ? (b, a) : (a, b)
        var book = first
        book.added = min(a.added, b.added)
        if book.pageCount <= 0 { book.pageCount = second.pageCount }
        if book.bytes <= 0 { book.bytes = second.bytes }
        let pdf = (a.remotePDFUpdatedAt, a.remotePDFFileId ?? "") >= (b.remotePDFUpdatedAt, b.remotePDFFileId ?? "") ? a : b
        let cover = (a.remoteCoverUpdatedAt, a.remoteCoverFileId ?? "") >= (b.remoteCoverUpdatedAt, b.remoteCoverFileId ?? "") ? a : b
        book.remotePDFFileId = pdf.remotePDFFileId
        book.remotePDFUpdatedAt = pdf.remotePDFUpdatedAt
        book.remoteCoverFileId = cover.remoteCoverFileId
        book.remoteCoverUpdatedAt = cover.remoteCoverUpdatedAt
        let reading = (a.readingStateUpdatedAt, a.pageIndex) >= (b.readingStateUpdatedAt, b.pageIndex) ? a : b
        book.pageIndex = reading.pageIndex
        book.lastRead = [a.lastRead, b.lastRead].compactMap { $0 }.max()
        book.readingStateUpdatedAt = reading.readingStateUpdatedAt
        book.bookmarksUpdatedAt = max(a.bookmarksUpdatedAt, b.bookmarksUpdatedAt)
        book.deletedBookmarks = a.deletedBookmarks.merging(b.deletedBookmarks, uniquingKeysWith: max)
        book.bookmarks = []
        var seen = Set<UUID>()
        var pages = Set<Int>()
        let marks = (a.bookmarks + b.bookmarks).sorted {
            ($0.updatedAt, $0.id.uuidString, $0.memo) > ($1.updatedAt, $1.id.uuidString, $1.memo)
        }
        for mark in marks where seen.insert(mark.id).inserted {
            if let deletion = book.deletedBookmarks[mark.id], deletion >= mark.updatedAt { continue }
            if pages.insert(mark.pageIndex).inserted {
                book.bookmarks.append(mark)
            } else {
                book.deletedBookmarks[mark.id] = mark.updatedAt
            }
        }
        book.bookmarks.sort { $0.pageIndex < $1.pageIndex }
        return book
    }
}
