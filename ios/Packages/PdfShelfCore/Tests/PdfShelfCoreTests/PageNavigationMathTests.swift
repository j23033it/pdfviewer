import XCTest
import PdfShelfCore

final class PageNavigationMathTests: XCTestCase {
    typealias Math = PageNavigationMath
    func testSlider() {
        for rtl in [true, false] {
            for index in 0..<17 {
                let value = Math.slider(index, count: 17, rtl: rtl)
                XCTAssertEqual(Math.page(value, count: 17, rtl: rtl), index)
                XCTAssertEqual(Math.index(Math.number(index), count: 17), index)
            }
        }
        XCTAssertEqual(Math.page(0, count: 17, rtl: true), 16)
        XCTAssertEqual(Math.page(18, count: 17, rtl: true), 0)
        XCTAssertEqual(Math.page(-1, count: 0, rtl: true), 0)
        XCTAssertEqual(Math.page(1, count: 1, rtl: false), 0)
        XCTAssertTrue(Math.twoUp(.twoUp, pad: true, width: 900, height: 600))
        XCTAssertFalse(Math.twoUp(.twoUp, pad: false, width: 900, height: 600))
        XCTAssertFalse(Math.twoUp(.twoUp, pad: true, width: 600, height: 900))
    }
}
