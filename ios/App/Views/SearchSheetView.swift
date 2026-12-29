import SwiftUI
import PdfShelfCore

@MainActor @Observable
final class ReaderSearch {
    var query = ""
    var hits = [SearchHit]()
    var searched = 0
    var total = 0
    var stopped = false
    var running = false

    var limited = false
    var errorMessage: String?

    func run(_ url: URL, state: AppState) async {
        guard !stopped else { running = false; return }
        limited = false
        errorMessage = nil
        hits = []
        searched = 0
        total = 0
        running = false
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
        running = true
        for await batch in PDFSearchEngine.search(url, query: term) {
            guard !Task.isCancelled else { return }
            searched = batch.searchedPages
            total = batch.totalPages
            limited = batch.limited
            errorMessage = batch.errorMessage
            hits.append(contentsOf: batch.hits)
            await Task.yield()
        }
        guard !Task.isCancelled else { return }
        running = false
        if hits.isEmpty || errorMessage != nil { state.feedback(.warning) }
    }
}

struct SearchSheetView: View {
    let go: (SearchHit) -> Void
    @Environment(\.dismiss) private var dismiss
    @Bindable var search: ReaderSearch

    var body: some View {
        NavigationStack {
            VStack {
                HStack {
                    TextField("本文を検索", text: $search.query).textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("search.queryField")
                        .onChange(of: search.query) { search.stopped = false }
                    if search.running { Button("中断") { search.stopped = true } }
                }
                if search.total > 0 {
                    ProgressView(value: Double(search.searched), total: Double(search.total))
                    Text("\(search.searched) / \(search.total) ページ　\(search.hits.count)件").font(.caption)
                }
                if let message = search.errorMessage {
                    Text(message).font(.caption).foregroundStyle(.red)
                }
                if search.limited { Text("検索結果が上限の1,000件に達しました。").font(.caption) }
                List(search.hits) { hit in
                    Button { go(hit) } label: {
                        VStack(alignment: .leading) {
                            Text("\(hit.pageIndex + 1)ページ").font(.caption).foregroundStyle(.secondary)
                            Text(hit.before) + Text(hit.match).bold().foregroundColor(.accentColor) + Text(hit.after)
                        }
                    }.buttonStyle(.plain).accessibilityIdentifier("search.hit")
                }.listStyle(.plain)
            }.padding(.horizontal).navigationTitle("本文検索")
                .toolbar { Button("閉じる") { dismiss() } }
        }
    }
}
