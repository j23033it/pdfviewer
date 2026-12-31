import SwiftUI
import PdfShelfCore

@MainActor struct BookmarksSheetView: View {
    @Binding var book: BookRecord
    let go: (Int) -> Void
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var draft = BookmarkRecord(pageIndex: 0)

    var body: some View {
        NavigationStack {
            List {
                if let item = book.bookmarks.first(where: { $0.pageIndex == book.pageIndex }) {
                    Button("現在のページ（\(book.pageIndex + 1)）は登録済み（メモを編集）", systemImage: "bookmark.fill") {
                        draft = item
                        editing = true
                    }
                } else {
                    Button("現在のページ（\(book.pageIndex + 1)）に追加", systemImage: "bookmark") {
                        state.putBookmark(book.id, mark: BookmarkRecord(pageIndex: book.pageIndex))
                        state.feedback(.success)
                    }
                }
                ForEach(book.bookmarks) { item in
                    HStack {
                        Button { go(item.pageIndex) } label: {
                            VStack(alignment: .leading) {
                                Text("\(item.pageIndex + 1)ページ")
                                if !item.memo.isEmpty { Text(item.memo).foregroundStyle(.secondary) }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Button("メモを編集", systemImage: "pencil") {
                            draft = item
                            editing = true
                        }.labelStyle(.iconOnly)
                    }.buttonStyle(.borderless)
                }.onDelete { offsets in
                    for id in offsets.map({ book.bookmarks[$0].id }) { state.removeBookmark(book.id, bookmarkID: id) }
                }
            }.navigationTitle("しおり").toolbar { Button("閉じる") { dismiss() } }
            .alert("しおりのメモ", isPresented: $editing) {
                TextField("メモ", text: $draft.memo)
                Button("保存") { state.putBookmark(book.id, mark: draft) }
                Button("キャンセル", role: .cancel) {}
            }
        }
    }
}
