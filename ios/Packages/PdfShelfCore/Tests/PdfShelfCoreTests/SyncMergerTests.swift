import Foundation
import XCTest
import PdfShelfCore

final class SyncMergerTests: XCTestCase {
    private let now = Date()
    private func library() -> LibraryData {
        var data = LibraryData()
        data.books = [BookRecord(id: UUID(), title: "本", pageCount: 20, bytes: 42, settings: data.settings)]
        return data
    }

    func testIndependentChangesAndOfflineMerge() {
        var local = library()
        var remote = local
        local.books[0].title = "改題"
        local.books[0].updatedAt = now.addingTimeInterval(10)
        local.books[0].put(BookmarkRecord(pageIndex: 2))
        local.books[0].bookmarksUpdatedAt = now
        remote.books[0].pageIndex = 12
        remote.books[0].readingStateUpdatedAt = now
        remote.books[0].remotePDFFileId = "file"
        let result = SyncMerger.merge(local: local, remote: remote)
        XCTAssertEqual(result.books.first?.title, "改題")
        XCTAssertEqual(result.books.first?.pageIndex, 12)
        XCTAssertEqual(result.books.first?.remotePDFFileId, "file")
        XCTAssertEqual(result.books.first?.bookmarks.first?.pageIndex, 2)
        let markID = local.books[0].bookmarks[0].id
        local.books[0].remove(markID)
        local.books[0].bookmarksUpdatedAt = now.addingTimeInterval(30)
        let again = SyncMerger.merge(local: result, remote: local)
        XCTAssertEqual(again.books.first?.bookmarks.count, 0)
        XCTAssertEqual(again.books.first?.pageIndex, 12)
    }

    func testDeletionAndReaddition() throws {
        var local = library()
        var offline = local
        let book = local.books[0]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = LibraryStore(url: url)
        try store.delete(book.id, in: &local, at: book.added)
        XCTAssertTrue(SyncMerger.merge(local: try store.load(), remote: offline).books.isEmpty)
        offline.books[0].readingStateUpdatedAt = book.added.addingTimeInterval(5)
        XCTAssertEqual(SyncMerger.merge(local: local, remote: offline).books.count, 1)
        try store.put(book, in: &local)
        XCTAssertNil(local.deletedBooks[book.id])
    }

    func testSettingsAndReadingTies() {
        let local = library()
        var remote = local
        remote.settings.hapticsEnabled = false
        remote.books[0].pageIndex = 100
        let result = SyncMerger.merge(local: local, remote: remote)
        XCTAssertTrue(result.settings.hapticsEnabled)
        XCTAssertEqual(result.books.first?.pageIndex, 19)
        remote.settings.updatedAt = now
        XCTAssertFalse(SyncMerger.merge(local: local, remote: remote).settings.hapticsEnabled)
    }

    func testLegacy() throws {
        let json = """
        {"settings":{},"books":[{"id":"\(UUID())","added":5,"lastRead":10,"remotePDFFileId":"legacy","pageCount":2,"bookmarks":[{"pageIndex":1}]}]}
        """
        let data = try JSONDecoder().decode(LibraryData.self, from: Data(json.utf8))
        let book = try XCTUnwrap(data.books.first)
        XCTAssertEqual(book.remotePDFUpdatedAt, book.added)
        XCTAssertEqual(book.remoteCoverUpdatedAt, .distantPast)
        XCTAssertTrue(book.deletedBookmarks.isEmpty)
        XCTAssertEqual(book.updatedAt, book.added)
        XCTAssertEqual(book.readingStateUpdatedAt, book.lastRead)
        XCTAssertEqual(book.bookmarks.first?.updatedAt, Date.distantPast)
        XCTAssertEqual(book.bookmarksUpdatedAt, .distantPast)
        XCTAssertEqual(data.settings.updatedAt, .distantPast)
        XCTAssertTrue(data.deletedBooks.isEmpty)
    }

    func testConcurrentBookmarks() {
        var a = library()
        var b = a
        a.books[0].put(BookmarkRecord(pageIndex: 1))
        b.books[0].put(BookmarkRecord(pageIndex: 2))
        XCTAssertEqual(SyncMerger.merge(local: a, remote: b).books[0].bookmarks.map(\.pageIndex), [1, 2])
    }

    func testBookmarkDeletionAndEdit() {
        var a = library()
        let mark = BookmarkRecord(pageIndex: 3)
        a.books[0].put(mark)
        var b = a
        b.books[0].remove(mark.id)
        a.books[0].bookmarks[0].memo = "編集"
        a.books[0].bookmarks[0].updatedAt = b.books[0].bookmarksUpdatedAt
        XCTAssertTrue(SyncMerger.merge(local: a, remote: b).books[0].bookmarks.isEmpty)
        a.books[0].bookmarks[0].updatedAt.addTimeInterval(1)
        XCTAssertEqual(SyncMerger.merge(local: b, remote: a).books[0].bookmarks.first?.memo, "編集")
    }

    func testSamePageConflict() {
        var a = library()
        var b = a
        a.books[0].put(BookmarkRecord(pageIndex: 1))
        b.books[0].put(BookmarkRecord(pageIndex: 1))
        b.books[0].bookmarks[0].updatedAt.addTimeInterval(1)
        let merged = SyncMerger.merge(local: a, remote: b).books[0]
        XCTAssertEqual(merged.bookmarks, b.books[0].bookmarks)
        XCTAssertNotNil(merged.deletedBookmarks[a.books[0].bookmarks[0].id])
    }

    func testOpenDoesNotRewindOrResurrect() {
        var a = library()
        var b = a
        a.books[0].lastRead = now.addingTimeInterval(100)
        b.books[0].readingStateUpdatedAt = now
        b.books[0].pageIndex = 6
        let merged = SyncMerger.merge(local: a, remote: b).books[0]
        XCTAssertEqual(merged.pageIndex, 6)
        XCTAssertEqual(merged.lastRead, a.books[0].lastRead)
        b.deletedBooks[merged.id] = merged.added.addingTimeInterval(1)
        XCTAssertTrue(SyncMerger.merge(local: a, remote: b).books.isEmpty)
    }

    func testFileInvalidation() {
        var a = library()
        var b = a
        a.books[0].remotePDFFileId = "old"
        a.books[0].remotePDFUpdatedAt = now
        b.books[0].remotePDFUpdatedAt = now.addingTimeInterval(1)
        XCTAssertNil(SyncMerger.merge(local: a, remote: b).books[0].remotePDFFileId)
        b.deletedBooks[a.books[0].id] = now.addingTimeInterval(2)
        a.books[0].updatedAt = now.addingTimeInterval(3)
        XCTAssertNil(SyncMerger.merge(local: a, remote: b).books[0].remotePDFFileId)
    }

    func testDeletedAssetsRemainQueuedAcrossRestart() throws {
        var data = library()
        data.books[0].remotePDFFileId = "pdf"
        data.books[0].remoteCoverFileId = "cover"
        let id = data.books[0].id
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = LibraryStore(url: url)
        try store.delete(id, in: &data)
        XCTAssertEqual(try store.load().pendingAssetDeletes[id], Set(["pdf", "cover"]))
    }

    func testIndependentAssetClocks() {
        var local = library()
        var remote = local
        local.books[0].remotePDFFileId = "pdf"
        local.books[0].remotePDFUpdatedAt = now
        remote.books[0].remoteCoverFileId = "cover"
        remote.books[0].remoteCoverUpdatedAt = now
        let book = SyncMerger.merge(local: local, remote: remote).books[0]
        XCTAssertEqual(book.remotePDFFileId, "pdf")
        XCTAssertEqual(book.remoteCoverFileId, "cover")
    }
}
