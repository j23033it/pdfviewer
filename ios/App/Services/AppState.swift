import SwiftUI
import PdfShelfCore

@MainActor @Observable
final class AppState {
    struct Job: Identifiable {
        let id: UUID
        let name: String
        var progress: Double?
        let task: Task<BookRecord, Error>
    }

    private let store = LibraryStore(url: PDFStorageManager.root.appending(path: "library.json"))
    private(set) var data = LibraryData()
    private(set) var jobs: [Job] = []
    var error: String?

    private(set) var loadFailed = false
    private var duplicates: [URL] = []
    private(set) var duplicate: URL?

    private func enqueueDuplicate(_ url: URL) {
        if duplicate == nil { duplicate = url }
        else { duplicates.append(url) }
    }

    func cancel(_ job: Job) {
        job.task.cancel()
        jobs.removeAll { $0.id == job.id }
    }

    init() {
        #if DEBUG
        if PDFStorageManager.demoRoot != nil {
            do { try UITestDemo.prepare(store: store) }
            catch {
                loadFailed = true
                self.error = "デモ用の本を作成できませんでした。"
                return
            }
        }
        #endif
        reload()
    }

    func reload() {
        do {
            data = try store.load()
            loadFailed = false
            if store.loadedExisting { PDFStorageManager.clean(keeping: Set(data.books.map(\.id))) }
        } catch {
            loadFailed = true
        }
    }

    func resolveDuplicate(importAgain: Bool) {
        guard let url = duplicate else { return }
        duplicate = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            if duplicate == nil && !duplicates.isEmpty { duplicate = duplicates.removeFirst() }
        }
        if importAgain { ingest(url, confirmed: true) }
    }

    var settings: AppSettings {
        get { data.settings }
        set {
            var next = data
            next.settings = newValue
            do { try store.save(next); data = next }
            catch { fail("設定を保存できませんでした。") }
        }
    }

    func feedback(_ event: HapticManager) { event.play(enabled: settings.hapticsEnabled) }

    func fail(_ message: String) {
        error = message
        feedback(.error)
    }

    func update(_ book: BookRecord) {
        do { try store.put(book, in: &data) }
        catch { fail("読書情報を保存できませんでした。") }
    }

    func delete(_ book: BookRecord) {
        do {
            try store.delete(book.id, in: &data)
            try PDFStorageManager.delete(book.id)
        } catch { fail("本の削除を完了できませんでした。") }
    }

    func ingest(_ url: URL, confirmed: Bool = false) {
        guard !loadFailed else { return }
        let sizes = Set(data.books.filter {
            !confirmed && ($0.sourceName ?? ($0.title + ".pdf")) == url.lastPathComponent
        }.map(\.bytes))
        let id = UUID()
        let defaults = settings
        let task = Task { [self] in
            try await PDFStorageManager.ingest(url, id: id, settings: defaults, existingSizes: sizes) { fraction in
                Task { @MainActor in
                    if let i = self.jobs.firstIndex(where: { $0.id == id }) {
                        self.jobs[i].progress = fraction
                    }
                }
            }
        }
        jobs.append(Job(id: id, name: url.lastPathComponent, task: task))
        Task {
            defer { jobs.removeAll { $0.id == id } }
            do {
                let book = try await task.value
                if task.isCancelled { try? PDFStorageManager.delete(id); return }
                if !confirmed && data.books.contains(where: { $0.sourceName == book.sourceName && $0.bytes == book.bytes }) {
                    try? PDFStorageManager.delete(id)
                    enqueueDuplicate(url)
                    return
                }
                try store.put(book, in: &data)
                feedback(.success)
            } catch {
                try? PDFStorageManager.delete(id)
                guard !task.isCancelled else { return }
                switch error {
                case PDFStorageManager.ImportError.duplicate: enqueueDuplicate(url)
                case PDFStorageManager.ImportError.empty: fail("ページがないPDFは取り込めません。")
                default: fail("「\(url.lastPathComponent)」を取り込めませんでした。空き容量やPDFの保護設定をご確認ください。")
                }
            }
        }
    }
}
