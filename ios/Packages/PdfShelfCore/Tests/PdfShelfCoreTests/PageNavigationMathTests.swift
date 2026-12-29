import XCTest
import PdfShelfCore

final class PageNavigationMathTests: XCTestCase {
    typealias Math = PageNavigationMath
    func testSlider() {
        for index in 0..<17 {
            let value = Math.slider(index, count: 17)
            XCTAssertEqual(value, Double(index))
            XCTAssertEqual(Math.page(value, count: 17), index)
            XCTAssertEqual(Math.index(Math.number(index), count: 17), index)
        }
        XCTAssertEqual(Math.page(18, count: 17), 16)
        XCTAssertEqual(Math.page(-1, count: 17), 0)
        XCTAssertEqual(Math.page(1.5, count: 17), 2)
        XCTAssertEqual(Math.page(1, count: 0), 0)
        XCTAssertEqual(Math.page(1, count: 1), 0)
    }

    func testChapterAtSamePage() {
        let child = OutlineNode(title: "節", pageIndex: 2, children: [])
        let parent = OutlineNode(title: "章", pageIndex: 2, children: [child])
        let next = OutlineNode(title: "次章", pageIndex: 2, children: [])
        XCTAssertNil(parent.chapter(at: 1))
        XCTAssertEqual(parent.chapter(at: 2)?.id, child.id)
        XCTAssertEqual(OutlineNode.chapter(in: [parent, next], at: 3)?.id, next.id)
    }

    func testTwoUp() {
        XCTAssertTrue(Math.twoUp(.twoUp, pad: true, width: 900, height: 600))
        XCTAssertFalse(Math.twoUp(.twoUp, pad: false, width: 900, height: 600))
        XCTAssertFalse(Math.twoUp(.twoUp, pad: true, width: 600, height: 900))
    }
}
