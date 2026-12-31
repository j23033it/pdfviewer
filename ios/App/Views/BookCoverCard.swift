import SwiftUI
import PdfShelfCore

struct BookCoverCard: View {
    let book: BookRecord
    let isDownloaded: Bool
    let isUploading: Bool
    let coverVersion: Int
    @State private var cover: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.secondary.opacity(0.1).aspectRatio(0.72, contentMode: .fit)
                .overlay {
                    if let cover { Image(uiImage: cover).resizable().scaledToFit() }
                    else { Image(systemName: "book.closed").font(.largeTitle) }
                }
                .overlay(alignment: .topTrailing) {
                    if !isDownloaded || isUploading {
                        Image(systemName: isUploading ? "icloud.and.arrow.up" : "icloud.and.arrow.down")
                            .padding(6).background(.regularMaterial, in: Circle()).padding(5)
                            .accessibilityLabel(isUploading ? "アップロード中" : "端末に未保存")
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(alignment: .bottomTrailing) {
                    Text(book.direction.rawValue).font(.caption2).padding(5).background(.regularMaterial, in: Capsule()).padding(5)
                }
            Text(book.title).font(.headline).lineLimit(2, reservesSpace: true)
            ProgressView(value: Double(book.pageIndex + 1), total: Double(book.pageCount))
            HStack {
                Text("\(book.pageIndex + 1) / \(book.pageCount)")
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: book.bytes, countStyle: .file))
            }.font(.caption).foregroundStyle(.secondary).minimumScaleFactor(0.7)
        }.task(id: "\(book.id)-\(coverVersion)") {
            let path = PDFStorageManager.cover(book.id).path
            cover = await Task.detached(priority: .utility) { UIImage(contentsOfFile: path) }.value
        }
    }
}
