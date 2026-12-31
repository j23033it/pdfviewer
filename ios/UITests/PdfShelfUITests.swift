import XCTest
import UIKit

final class PdfShelfUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testScreenshots() {
        let app = XCUIApplication()
        let landscape = UIDevice.current.userInterfaceIdiom == .pad
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait

        func wait(_ element: XCUIElement) {
            XCTAssertTrue(element.waitForExistence(timeout: 30), "\(element) が表示されません")
        }
        func tap(_ identifier: String) {
            let button = app.buttons[identifier].firstMatch
            wait(button)
            button.tap()
        }
        func capture(_ name: String) {
            // Allow asynchronous covers and PDFKit tiles to finish drawing.
            Thread.sleep(forTimeInterval: 2)
            if landscape {
                let frame = app.frame
                XCTAssertGreaterThan(frame.width, frame.height)
            }
            let image = XCUIScreen.main.screenshot().image
            let rotate = landscape && image.size.height > image.size.width
            let size = rotate ? CGSize(width: image.size.height, height: image.size.width) : image.size
            let format = UIGraphicsImageRendererFormat()
            format.scale = image.scale
            let upright = UIGraphicsImageRenderer(size: size, format: format).image { context in
                if rotate {
                    // landscapeLeft places the home button on the right.
                    context.cgContext.translateBy(x: 0, y: size.height)
                    context.cgContext.rotate(by: -.pi / 2)
                }
                image.draw(in: CGRect(origin: .zero, size: image.size))
            }
            guard let pngData = upright.pngData() else {
                XCTFail("PNG に変換できませんでした")
                return
            }
            let attachment = XCTAttachment(data: pngData, uniformTypeIdentifier: "public.png")
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        func openBook(dark: Bool) {
            app.launchArguments = ["--ui-test-demo", "-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
            if dark { app.launchArguments.append("--ui-test-dark") }
            app.launch()
            wait(app.buttons["bookshelf.book.世界の都市と地図"])
            wait(app.buttons["bookshelf.settingsButton"])
            capture(dark ? "07_bookshelf_dark" : "01_bookshelf_light")
            tap("bookshelf.book.日本の建築とデザイン")
            wait(app.buttons["reader.backButton"])
            wait(app.sliders.firstMatch)
            wait(app.staticTexts["3 / 8"].firstMatch)
            capture(dark ? "08_reader_dark" : "02_reader_light")
        }

        openBook(dark: false)
        tap("reader.outlineButton")
        for title in ["住まいと風土", "光と影の設計"] {
            wait(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch)
        }
        capture("03_outline_light")
        tap("閉じる")

        tap("reader.searchButton")
        let field = app.textFields["search.queryField"]
        wait(field)
        field.tap()
        field.typeText("建築")
        XCTAssertEqual(field.value as? String, "建築")
        wait(app.buttons["search.hit"].firstMatch)
        wait(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "8 / 8")).firstMatch)
        capture("04_search_light")
        tap("閉じる")

        tap("reader.bookmarksButton")
        wait(app.buttons["メモを編集"].firstMatch)
        capture("05_bookmarks_light")
        tap("閉じる")
        tap("reader.backButton")
        tap("bookshelf.settingsButton")
        wait(app.buttons["完了"].firstMatch)
        wait(app.switches["触覚フィードバック"].firstMatch)
        let note = app.staticTexts["settings.hapticsUnsupportedNote"].firstMatch
        if landscape {
            wait(note)
        } else {
            XCTAssertFalse(note.exists)
        }
        capture("06_settings_light")
        app.terminate()
        openBook(dark: true)
    }
}
