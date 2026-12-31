import PDFKit
import UIKit
import PdfShelfCore

enum PDFStorageManager {
    #if DEBUG
    static let demoRoot: URL? = ProcessInfo.processInfo.arguments.contains("--ui-test-demo")
        ? FileManager.default.temporaryDirectory.appendingPathComponent("PdfShelfUITestDemo", isDirectory: true)
        : nil
    static let root = demoRoot ?? productionRoot
    #else
    static let demoRoot: URL? = nil
    static let root = productionRoot
    #endif
    private static let productionRoot = URL.applicationSupportDirectory.appending(path: "PdfShelf")
    static func pdf(_ id: UUID) -> URL { root.appending(path: "Books/\(id).pdf") }
    static func cover(_ id: UUID) -> URL { root.appending(path: "Thumbnails/\(id).jpg") }

    static func uploadSession(_ id: UUID) -> URL { root.appending(path: "SyncState/upload-\(id).json") }

    static func hasLocalPDF(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: pdf(id).path) }
    static func hasCover(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: cover(id).path) }

    static func deleteLocalPDF(_ id: UUID) throws {
        let partial = pdf(id).appendingPathExtension("tmp")
        if FileManager.default.fileExists(atPath: partial.path) { try FileManager.default.removeItem(at: partial) }
        if hasLocalPDF(id) { try FileManager.default.removeItem(at: pdf(id)) }
    }

    static func localPDFTotalBytes(for books: [BookRecord]) -> Int64 {
        books.reduce(Int64(0)) { total, book in
            total + Int64((try? pdf(book.id).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    static func generateCover(_ id: UUID) async throws {
        let target = cover(id)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let page = PDFDocument(url: pdf(id))?.page(at: 0),
              let jpeg = page.thumbnail(of: CGSize(width: 480, height: 480), for: .cropBox)
                .jpegData(compressionQuality: 0.82) else { throw CocoaError(.fileReadCorruptFile) }
        try Task.checkCancellation()
        try jpeg.write(to: target, options: .atomic)
    }

    static func delete(_ id: UUID) throws {
        for file in [pdf(id), cover(id), uploadSession(id), pdf(id).appendingPathExtension("tmp"),
                     cover(id).appendingPathExtension("tmp")] where FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
    }

    static func clean(keeping ids: Set<UUID>) {
        let manager = FileManager.default
        for (folder, ext) in [("Books", "pdf"), ("Thumbnails", "jpg")] {
            let directory = root.appending(path: folder)
            guard let files = try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey]) else { continue }
            for file in files {
                guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                if file.pathExtension == "tmp" {
                    let base = file.deletingPathExtension()
                    if base.pathExtension == "pdf", let id = UUID(uuidString: base.deletingPathExtension().lastPathComponent),
                       ids.contains(id) { continue }
                    try? manager.removeItem(at: file)
                } else if file.pathExtension == ext,
                          let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                          !ids.contains(id) {
                    try? manager.removeItem(at: file)
                }
            }
        }
    }

    enum ImportError: Error { case empty, duplicate }

    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "PdfShelf.Import"
        queue.maxConcurrentOperationCount = 2
        return queue
    }()

    private final class Request: @unchecked Sendable {
        let coordinator = NSFileCoordinator()
        private let cancelled = Progress(totalUnitCount: 1)

        func cancel() {
            cancelled.cancel()
            coordinator.cancel()
        }

        func check() throws {
            if cancelled.isCancelled { throw CancellationError() }
        }
    }

    static func ingest(_ source: URL, id: UUID, settings: AppSettings, existingSizes: Set<Int64>,
                       progress: @escaping @Sendable (Double) -> Void) async throws -> BookRecord {
        let request = Request()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.addOperation {
                    continuation.resume(with: Result {
                        try request.check()
                        return try copy(source, id: id, settings: settings, request: request,
                                        existingSizes: existingSizes, progress: progress)
                    })
                }
            }
        } onCancel: { request.cancel() }
    }

    private static func copy(_ source: URL, id: UUID, settings: AppSettings, request: Request,
                             existingSizes: Set<Int64>, progress: @escaping @Sendable (Double) -> Void) throws -> BookRecord {
        let manager = FileManager.default
        var target = pdf(id)
        let temp = target.appendingPathExtension("tmp")
        for file in [target, cover(id)] {
            try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var result: Result<Int64, Error>?
        defer { try? manager.removeItem(at: temp) }
        try request.check()
        request.coordinator.coordinate(readingItemAt: source, options: [], error: &coordinationError) { url in
            result = Result {
                try request.check()
                let input = try FileHandle(forReadingFrom: url)
                defer { try? input.close() }
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                if size > 0 && existingSizes.contains(Int64(size)) { throw ImportError.duplicate }
                progress(0)
                var lastProgress = 0.0
                var lastUpdate = Date()
                guard manager.createFile(atPath: temp.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
                let output = try FileHandle(forWritingTo: temp)
                defer { try? output.close() }
                var copied: Int64 = 0
                while true {
                    try request.check()
                    let length = try autoreleasepool { () throws -> Int in
                        guard let chunk = try input.read(upToCount: 1 << 20) else { return 0 }
                        try output.write(contentsOf: chunk)
                        return chunk.count
                    }
                    if length == 0 { break }
                    copied += Int64(length)
                    if size > 0 {
                        let fraction = min(1, Double(copied) / Double(size))
                        if fraction - lastProgress >= 0.01 || Date().timeIntervalSince(lastUpdate) >= 0.1 {
                            progress(fraction)
                            lastProgress = fraction
                            lastUpdate = Date()
                        }
                    }
                }
                if existingSizes.contains(copied) { throw ImportError.duplicate }
                try output.synchronize()
                progress(1)
                return copied
            }
        }
        if let error = coordinationError { throw error }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        let bytes = try result.get()
        try request.check()
        try manager.moveItem(at: temp, to: target)
        do {
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try target.setResourceValues(flags)
            return try autoreleasepool {
                guard let doc = PDFDocument(url: target), !doc.isLocked else { throw CocoaError(.fileReadCorruptFile) }
                guard doc.pageCount > 0 else { throw ImportError.empty }
                guard let first = doc.page(at: 0) else { throw CocoaError(.fileReadCorruptFile) }
                let image = first.thumbnail(of: CGSize(width: 480, height: 480), for: .cropBox)
                guard let jpeg = image.jpegData(compressionQuality: 0.82) else { throw CocoaError(.fileWriteUnknown) }
                try jpeg.write(to: cover(id), options: .atomic)
                try request.check()
                let title = (doc.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                var book = BookRecord(id: id, title: title.isEmpty ? source.deletingPathExtension().lastPathComponent : title,
                                  pageCount: doc.pageCount, bytes: bytes, settings: settings)
                book.sourceName = source.lastPathComponent
                return book
            }
        } catch {
            try? delete(id)
            throw error
        }
    }
}
