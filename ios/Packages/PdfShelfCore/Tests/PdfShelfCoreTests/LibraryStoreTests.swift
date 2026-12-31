import XCTest
@testable import PdfShelfCore

final class LibraryStoreTests: XCTestCase {
    func testTransactions() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = LibraryStore(url: dir.appendingPathComponent("library.json"))
        var data = try store.load()
        XCTAssertFalse(store.loadedExisting)
        var book = BookRecord(id: UUID(), title: "本", pageCount: 4, bytes: 13, settings: data.settings)
        try store.put(book, in: &data)
        var mark = BookmarkRecord(pageIndex: 3)
        book.put(mark)
        mark.memo = "後で読む"
        book.put(mark)
        book.pageIndex = 100
        book.direction = .rightToLeft
        book.spread = .twoUp
        try store.put(book, in: &data)
        let saved = try XCTUnwrap(store.load().books.first)
        XCTAssertEqual(saved.bookmarks, book.bookmarks)
        XCTAssertEqual(saved.pageIndex, 3)
        XCTAssertEqual(saved.direction, .rightToLeft)
        XCTAssertEqual(saved.spread, .twoUp)
        XCTAssertEqual(saved.bookmarks.map(\.memo), ["後で読む"])
        book.remove(mark.id)
        try store.put(book, in: &data)
        XCTAssertTrue(try store.load().books[0].bookmarks.isEmpty)
        XCTAssertNotNil(try store.load().books[0].deletedBookmarks[mark.id])
        let bad = LibraryStore(url: store.url.appendingPathComponent("invalid"))
        XCTAssertThrowsError(try bad.delete(book.id, in: &data))
        XCTAssertEqual(data.books.count, 1)
        XCTAssertEqual(try store.load().books.count, 1)
        try store.delete(book.id, in: &data)
        XCTAssertTrue(try store.load().books.isEmpty)
        try Data("{".utf8).write(to: store.url)
        XCTAssertThrowsError(try store.load())
        XCTAssertTrue(store.loadFailed)
        XCTAssertThrowsError(try store.save(data))
        XCTAssertThrowsError(try store.load())
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 1)
    }

    func testLegacyFieldsAndDuplicatePages() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = LibraryStore(url: url)
        try Data("{}".utf8).write(to: url)
        XCTAssertThrowsError(try store.load())
        let json = #"{"books":[{"id":"\#(UUID())","pageCount":3,"bookmarks":[{"pageIndex":1}]}],"settings":{}}"#
        try Data(json.utf8).write(to: url)
        var data = try store.load()
        XCTAssertTrue(store.loadedExisting)
        XCTAssertFalse(store.loadFailed)
        XCTAssertTrue(data.settings.hapticsEnabled)
        var book = try XCTUnwrap(data.books.first)
        XCTAssertEqual(book.pageIndex, 0)
        XCTAssertEqual(book.bookmarks.first?.memo, "")
        var replacement = BookmarkRecord(pageIndex: 1)
        replacement.memo = "更新"
        book.put(replacement)
        XCTAssertEqual(book.bookmarks.count, 1)
        try store.put(book, in: &data)
        XCTAssertEqual(try store.load().books.first?.bookmarks.map(\.memo), ["更新"])
    }
}
