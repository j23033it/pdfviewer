import SwiftUI
import PdfShelfCore

struct OutlineSheetView: View {
    let loading: Bool
    let nodes: [OutlineNode]
    let currentPage: Int
    let go: (Int) -> Void
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var collapsed: Set<UUID> = []

    private struct Row: Identifiable {
        let node: OutlineNode
        let depth: Int
        var id: UUID { node.id }
    }

    private struct Outline {
        var rows: [Row] = []
        var parents: Set<UUID> = []
        var current: UUID?

        mutating func visit(_ nodes: [OutlineNode], target: UUID?, collapsed: Set<UUID>,
                            depth: Int = 0, hiddenBy: UUID? = nil) {
            for node in nodes {
                if hiddenBy == nil { rows.append(Row(node: node, depth: depth)) }
                if node.id == target { current = hiddenBy ?? node.id }
                if let children = node.children {
                    parents.insert(node.id)
                    visit(children, target: target, collapsed: collapsed, depth: depth + 1,
                          hiddenBy: hiddenBy ?? (collapsed.contains(node.id) ? node.id : nil))
                }
            }
        }
    }

    private var outline: Outline {
        var result = Outline()
        let target = OutlineNode.chapter(in: nodes, at: currentPage)?.id
        result.visit(nodes, target: target, collapsed: collapsed)
        return result
    }

    var body: some View {
        let contents = outline
        NavigationStack {
            ScrollViewReader { proxy in
                List(contents.rows) { row in
                    outlineRow(row, current: row.id == contents.current)
                        .id(row.id)
                }
                .listStyle(.plain)
                .onChange(of: contents.current, initial: true) { _, id in
                    guard let id else { return }
                    Task { @MainActor in
                        await Task.yield()
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
            }
            .overlay {
                if loading { ProgressView("目次を読み込み中…") }
                else if nodes.isEmpty { ContentUnavailableView("目次がありません", systemImage: "list.bullet") }
            }
            .navigationTitle("目次")
            .toolbar {
                if !contents.parents.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(collapsed.isEmpty ? "すべて折りたたむ" : "すべて展開") {
                            collapsed = collapsed.isEmpty ? contents.parents : []
                            state.feedback(.selection)
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("閉じる") { dismiss() } }
            }
        }
    }

    private func outlineRow(_ row: Row, current: Bool) -> some View {
        let node = row.node
        let folded = collapsed.contains(row.id)
        func toggle() {
            if folded { collapsed.remove(row.id) } else { collapsed.insert(row.id) }
            state.feedback(.selection)
        }
        return HStack(spacing: 0) {
            Button {
                if let page = node.pageIndex { go(page) }
                else if node.children != nil { toggle() }
            } label: {
                HStack {
                    Text(node.title).multilineTextAlignment(.leading)
                    Spacer()
                    if let page = node.pageIndex {
                        Text("\(page + 1)").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                .fontWeight(current ? .bold : .regular)
                .padding(.leading, 12 + CGFloat(row.depth) * 20)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(node.pageIndex == nil && node.children == nil)
            if node.children != nil {
                Button(action: toggle) {
                    Image(systemName: folded ? "chevron.right" : "chevron.down")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(folded ? "展開" : "折りたたむ")
                .accessibilityHint(node.title)
            }
        }
        .overlay(alignment: .leading) {
            if current {
                RoundedRectangle(cornerRadius: 2).fill(Color.accentColor).frame(width: 4).padding(.vertical, 5)
            }
        }
    }
}
