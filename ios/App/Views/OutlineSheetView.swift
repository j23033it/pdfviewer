import SwiftUI
import PdfShelfCore

struct OutlineSheetView: View {
    let loading: Bool
    let nodes: [OutlineNode]
    let go: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(nodes, children: \.children) { node in
                if let page = node.pageIndex {
                    Button { go(page) } label: {
                        HStack { Text(node.title); Spacer(); Text("\(page + 1)").foregroundStyle(.secondary) }
                    }
                } else { Text(node.title) }
            }.overlay {
                if loading { ProgressView("目次を読み込み中…") }
                else if nodes.isEmpty { ContentUnavailableView("目次がありません", systemImage: "list.bullet") }
            }.navigationTitle("目次").toolbar { Button("閉じる") { dismiss() } }
        }
    }
}
