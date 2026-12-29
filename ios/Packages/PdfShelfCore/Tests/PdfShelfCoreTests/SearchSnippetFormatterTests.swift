import XCTest
import PdfShelfCore

final class SearchSnippetFormatterTests: XCTestCase {
    func testLineBreakOffsetsAndLimit() throws {
        let text = "📚日本\r\n語と日本\n語"
        let hits = SearchSnippetFormatter.hits(text, query: "日本語", page: 0)
        XCTAssertEqual(hits.map(\.match), ["日本語", "日本語"])
        XCTAssertEqual(hits.map { (text as NSString).substring(with: $0.range) }, ["日本\r\n語", "日本\n語"])
        XCTAssertEqual(SearchSnippetFormatter.hits(text, query: "日本語", page: 0, limit: 1).count, 1)
    }

    func testJapanese() {
        let text = "📚日本語\n  ＰＤＦとpdfの本"
        let matches = SearchSnippetFormatter.hits(text, query: "Pdf", page: 7)
        XCTAssertEqual(matches.map(\.match), ["ＰＤＦ", "pdf"])
        XCTAssertEqual(matches.first?.before, "📚日本語 ")
        XCTAssertEqual(matches.last?.after, "の本")
        for hit in matches { XCTAssertEqual((text as NSString).substring(with: hit.range), hit.match) }
        XCTAssertTrue(SearchSnippetFormatter.hits(text, query: "  ", page: 0).isEmpty)
        XCTAssertEqual(SearchSnippetFormatter.hits("本本", query: "本", page: 0).count, 2)
        XCTAssertEqual(SearchSnippetFormatter.hits("café", query: "CAFE", page: 0).count, 1)
    }
}
