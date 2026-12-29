#if DEBUG
import PDFKit
import UIKit
import PdfShelfCore

// Only generated fixtures are writable. Never pass an imported document to this renderer.
@MainActor enum UITestDemo {
    private struct Sample {
        let title: String
        let color: UIColor
        let chapters: [String]
        let body: String
        let current: Int
        let marks: [Int]
    }

    static func prepare(store: LibraryStore) throws {
        guard let root = PDFStorageManager.demoRoot else { return }
        let files = FileManager.default
        if files.fileExists(atPath: root.path) { try files.removeItem(at: root) }
        for folder in ["Books", "Thumbnails"] {
            try files.createDirectory(at: root.appending(path: folder), withIntermediateDirectories: true)
        }
        let samples = [
            Sample(title: "日本の建築とデザイン", color: UIColor(red: 0.12, green: 0.29, blue: 0.26, alpha: 1),
                   chapters: ["住まいと風土", "光と影の設計", "障子と窓辺", "庭を望む空間", "縁側の役割", "木の手触り", "暮らしの余白"],
                   body: "日本の建築では、自然光をどのように室内へ導くかが空間の印象を決める。\n\n深い軒は夏の日差しを遮り、冬には低い角度から差し込む光を迎える。季節による変化を読むことが、住まいの設計の第一歩となる。",
                   current: 2, marks: [2, 5]),
            Sample(title: "SwiftUI 開発ハンドブック", color: UIColor(red: 0.17, green: 0.23, blue: 0.52, alpha: 1),
                   chapters: ["ビューの基本", "レイアウト", "状態の管理", "画面遷移", "操作とフィードバック"],
                   body: "画面を小さなビューに分けて組み立てる。まずは本の表紙とタイトルを縦に並べてみよう。\n\n状態をどのビューが持つかを決めると、操作に応じて表示が変わる仕組みを追いやすくなる。",
                   current: 1, marks: [1]),
            Sample(title: "世界の都市と地図", color: UIColor(red: 0.66, green: 0.24, blue: 0.13, alpha: 1),
                   chapters: ["川と街の始まり", "港町を歩く", "広場のある風景", "鉄道と郊外"],
                   body: "地図の上で川の流れをたどると、街の成り立ちが見えてくる。\n\n橋のたもとには多くの道が集まり、人と物が行き交う。古い市場の位置を探してみよう。",
                   current: 0, marks: [])
        ]
        var library = LibraryData()
        let now = Date()
        for (index, sample) in samples.enumerated() {
            let id = UUID()
            let url = PDFStorageManager.pdf(id)
            try render(sample, index: index, id: id, draft: root.appending(path: "draft.pdf"))
            let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            var book = BookRecord(id: id, title: sample.title, pageCount: sample.chapters.count + 1,
                                  bytes: Int64(bytes), settings: library.settings)
            book.direction = index == 0 ? .rightToLeft : .leftToRight
            book.added = now.addingTimeInterval(-Double(index + 3) * 86400)
            book.pageIndex = sample.current
            if sample.current > 0 { book.lastRead = now.addingTimeInterval(-Double(index) * 3600) }
            for page in sample.marks {
                var mark = BookmarkRecord(pageIndex: page)
                if index == 0 && page == 2 { mark.memo = "軒の深さと冬の日差しの関係" }
                book.put(mark)
            }
            library.books.append(book)
        }
        try store.save(library)
    }

    private static func render(_ sample: Sample, index: Int, id: UUID, draft: URL) throws {
        defer { try? FileManager.default.removeItem(at: draft) }
        let bounds = CGRect(x: 0, y: 0, width: 540, height: 750)
        try UIGraphicsPDFRenderer(bounds: bounds).writePDF(to: draft) { context in
            for (page, heading) in ([sample.title] + sample.chapters).enumerated() {
                context.beginPage()
                let cover = page == 0
                let ink: UIColor = cover ? .white : sample.color
                (cover ? sample.color : UIColor.white).setFill()
                context.cgContext.fill(bounds)
                func text(_ value: String, _ y: CGFloat, _ size: CGFloat, bold: Bool = false) {
                    let style = NSMutableParagraphStyle()
                    style.lineSpacing = 9
                    (value as NSString).draw(in: CGRect(x: 44, y: y, width: 452, height: 750 - y),
                        withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular),
                                         .foregroundColor: ink, .paragraphStyle: style])
                }
                text(cover ? "文庫選集    /    0\(index + 1)" : sample.title, 55, 17)
                text(heading, 110, cover ? 40 : 34, bold: true)
                if cover {
                    ink.withAlphaComponent(0.65).setStroke()
                    for n in 0..<9 {
                        let d = CGFloat(n) * 15
                        let rect = CGRect(x: 52 + d, y: 254 + d, width: 340, height: 195)
                        let path = index == 2 ? UIBezierPath(ovalIn: rect)
                            : UIBezierPath(roundedRect: rect, cornerRadius: index == 0 ? 0 : 46)
                        path.lineWidth = 3
                        path.stroke()
                    }
                    text(String(sample.body.prefix(19)) + "…", 625, 18)
                } else {
                    text(sample.body, 205, 23)
                    text("第 \(page) 節     /     \(page + 1)", 660, 16)
                }
            }
        }
        guard let doc = PDFDocument(url: draft), let first = doc.page(at: 0) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let root = PDFOutline()
        var parent = root
        for (i, title) in sample.chapters.enumerated() {
            guard let page = doc.page(at: i + 1) else { throw CocoaError(.fileReadCorruptFile) }
            let entry = PDFOutline()
            entry.label = title
            entry.destination = PDFDestination(page: page, at: CGPoint(x: 0, y: bounds.height))
            let container = i.isMultiple(of: 2) ? root : parent
            container.insertChild(entry, at: container.numberOfChildren)
            if i.isMultiple(of: 2) { parent = entry }
        }
        doc.outlineRoot = root
        guard doc.write(to: PDFStorageManager.pdf(id)),
              let jpeg = first.thumbnail(of: bounds.size, for: .mediaBox).jpegData(compressionQuality: 0.9)
        else { throw CocoaError(.fileWriteUnknown) }
        try jpeg.write(to: PDFStorageManager.cover(id))
    }
}
#endif
