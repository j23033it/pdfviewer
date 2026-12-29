import PDFKit
import PdfShelfCore

enum PDFOutlineExtractor {
    static func read(_ url: URL) -> [OutlineNode] {
        guard let doc = PDFDocument(url: url), let root = doc.outlineRoot else { return [] }
        var seen = Set<ObjectIdentifier>()
        var budget = 20000
        func walk(_ parent: PDFOutline, depth: Int) -> [OutlineNode] {
            guard depth < 48, seen.insert(ObjectIdentifier(parent)).inserted else { return [] }
            var nodes = [OutlineNode]()
            for i in 0..<max(0, parent.numberOfChildren) {
                guard budget > 0, !Task.isCancelled else { break }
                budget -= 1
                guard let item = parent.child(at: i) else { continue }
                let dest = item.destination ?? (item.action as? PDFActionGoTo)?.destination
                var index: Int?
                if let page = dest?.page {
                    let position = doc.index(for: page)
                    if (0..<doc.pageCount).contains(position) { index = position }
                }
                nodes.append(OutlineNode(title: item.label ?? "無題", pageIndex: index,
                                         children: walk(item, depth: depth + 1)))
            }
            return nodes
        }
        return walk(root, depth: 0)
    }
}
