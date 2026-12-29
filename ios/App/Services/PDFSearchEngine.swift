import PDFKit
import PdfShelfCore

enum PDFSearchEngine {
    struct Batch: Sendable {
        let searchedPages: Int
        let totalPages: Int
        let limited: Bool
        let hits: [SearchHit]
        var errorMessage: String? = nil
    }

    static func search(_ url: URL, query: String) -> AsyncStream<Batch> {
        AsyncStream { stream in
            let worker = Task.detached(priority: .userInitiated) {
                defer { stream.finish() }
                var document = PDFDocument(url: url)
                guard let count = document?.pageCount, count > 0 else { return }
                var pending = [SearchHit]()
                var remaining = 1000
                var last = Date()
                var delivered = 0
                for page in 0..<count {
                    guard !Task.isCancelled else { return }
                    if page > 0 && page.isMultiple(of: 50) {
                        document = nil
                        document = PDFDocument(url: url)
                    }
                    guard let doc = document, page < doc.pageCount else {
                        if !pending.isEmpty {
                            stream.yield(Batch(searchedPages: page, totalPages: count, limited: false, hits: pending))
                        }
                        stream.yield(Batch(searchedPages: page, totalPages: count, limited: false, hits: [],
                                           errorMessage: "PDFを再読み込みできなかったため、検索を途中で終了しました。"))
                        return
                    }
                    let hits = autoreleasepool {
                        SearchSnippetFormatter.hits(doc.page(at: page)?.string ?? "", query: query,
                                                    page: page, limit: remaining)
                    }
                    guard !Task.isCancelled else { return }
                    pending += hits
                    remaining -= hits.count
                    let scanned = page + 1
                    if remaining == 0 || scanned == count || scanned - delivered >= 25 || Date().timeIntervalSince(last) >= 0.15 {
                        stream.yield(Batch(searchedPages: scanned, totalPages: count, limited: remaining == 0, hits: pending))
                        pending.removeAll(keepingCapacity: true)
                        delivered = scanned
                        last = Date()
                    }
                    if remaining == 0 { return }
                }
            }
            stream.onTermination = { _ in worker.cancel() }
        }
    }
}
