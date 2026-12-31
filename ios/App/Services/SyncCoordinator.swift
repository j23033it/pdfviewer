import Foundation
import PdfShelfCore

struct TransferJob: Identifiable {
    let id: UUID
    let title: String
    let uploading: Bool
    var progress = 0.0
    let task: Task<Void, Error>
}

@MainActor
final class SyncCoordinator {
    private unowned let state: AppState
    private let drive: GoogleDriveClient
    private var current: Task<Void, Never>?
    private var pending = false
    private var stopped = false
    private var queue: Task<Void, Never>?
    private var coverFailed = false
    private var skipped: Set<UUID> = []

    init(state: AppState, auth: GoogleAuthService) {
        self.state = state
        drive = GoogleDriveClient(auth: auth)
    }

    func waitForUploads() async { await queue?.value }

    func verifyPDF(_ file: String, bytes: Int64) async throws -> FileVerificationResult {
        try await drive.verifyFile(fileID: file, expectedBytes: bytes)
    }

    func stop() {
        stopped = true
        current?.cancel()
        queue?.cancel()
        for job in state.transferJobs { job.task.cancel() }
        state.transferJobs = []
        state.isSyncing = false
    }

    func synchronize(manual: Bool) async {
        guard !stopped, !state.loadFailed else { return }
        if manual { skipped.removeAll() }
        if let current {
            pending = true
            await current.value
            return
        }
        let task = Task { [self] in
            state.isSyncing = true
            repeat {
                pending = false
                do {
                    do { try await reconcile() }
                    catch GoogleDriveClient.Failure.http(412) { try await reconcile() }
                    try Task.checkCancellation()
                    state.lastSyncedAt = Date()
                    state.syncError = coverFailed ? "一部の表紙を同期できませんでした。" : nil
                    startUploads()
                } catch {
                    if !stopped && !error.isCancellation && !state.handleAuthError(error) { state.syncError = "同期できませんでした。通信環境とGoogle Driveの空き容量をご確認ください。" }
                }
            } while pending && !stopped
            current = nil
            if !stopped { state.isSyncing = false }
        }
        current = task
        await task.value
    }

    private func reconcile() async throws {
        let remote = try await drive.fetchLibraryData()
        try Task.checkCancellation()
        var merged = SyncMerger.merge(local: state.data, remote: remote)
        let live = Set(merged.books.map(\.id))
        let outstanding = merged.deletedBooks.keys.filter { remote.deletedBooks[$0] != merged.deletedBooks[$0] }
        let copies = state.data.books + remote.books
        let removed = Set(copies.map(\.id)).union(outstanding)
            .union(state.data.pendingAssetDeletes.keys).subtracting(live)
        for id in removed {
            var files = state.data.pendingAssetDeletes[id] ?? []
            for book in copies where book.id == id {
                if let file = book.remotePDFFileId { files.insert(file) }
                if let file = book.remoteCoverFileId { files.insert(file) }
            }
            merged.pendingAssetDeletes[id] = files
        }
        try state.apply(merged)
        for id in removed {
            if let job = state.transferJobs.first(where: { $0.id == id }) {
                job.task.cancel()
                _ = await job.task.result
            }
            try Task.checkCancellation()
            try PDFStorageManager.delete(id)
            try await drive.deleteAssets(for: id, recorded: merged.pendingAssetDeletes[id] ?? [])
            try Task.checkCancellation()
            var next = state.data
            next.pendingAssetDeletes[id] = nil
            try state.apply(next)
        }
        coverFailed = false
        for book in merged.books {
            try Task.checkCancellation()
            guard state.data.books.contains(where: { $0.id == book.id }) else { continue }
            if book.remotePDFFileId == nil, !state.isDownloaded(book),
               let file = try await drive.findVerifiedPDF(bookID: book.id, bytes: book.bytes) {
                try Task.checkCancellation()
                guard let latest = state.data.books.first(where: { $0.id == book.id }) else { continue }
                if latest.remotePDFFileId == nil, latest.bytes == book.bytes, !state.isDownloaded(latest) {
                    try state.recordFile(file, for: book.id, cover: false)
                }
            }
            do { try await reconcileCover(book) }
            catch {
                try Task.checkCancellation()
                if error is GoogleAuthError || error.isCancellation { throw error }
                coverFailed = true
            }
        }
        try Task.checkCancellation()
        // Process deletions made during a transfer before publishing their tombstones.
        if state.data.deletedBooks != merged.deletedBooks {
            pending = true
            return
        }
        try await drive.uploadLibraryData(state.data)
    }

    private func reconcileCover(_ book: BookRecord) async throws {
        let id = book.id
        let url = PDFStorageManager.cover(id)
        if let file = book.remoteCoverFileId {
            guard !PDFStorageManager.hasCover(id) else { return }
            do { try await drive.downloadCover(fileID: file, to: url) }
            catch GoogleDriveClient.Failure.http(404) {
                try state.recordFile(nil, for: id, cover: true)
                guard PDFStorageManager.hasLocalPDF(id) else { throw GoogleDriveClient.Failure.http(404) }
                try await PDFStorageManager.generateCover(id)
                let replacement = try await drive.uploadCover(bookID: id, localURL: url)
                try Task.checkCancellation()
                try state.recordFile(replacement, for: id, cover: true)
            }
            state.coverVersion[id, default: 0] += 1
        } else if PDFStorageManager.hasCover(id) {
            let file = try await drive.uploadCover(bookID: id, localURL: url)
            try Task.checkCancellation()
            try state.recordFile(file, for: id, cover: true)
        }
    }

    private func startUploads() {
        guard queue == nil else { return }
        queue = Task(priority: .utility) { [self] in
            defer { queue = nil }
            while !stopped, let book = state.data.books.first(where: {
                $0.remotePDFFileId == nil && state.isDownloaded($0) && !skipped.contains($0.id)
            }) {
                let id = book.id
                let report = reporter(id)
                let task = Task {
                    let file = try await drive.uploadPDF(bookID: id, localURL: PDFStorageManager.pdf(id), progress: report)
                    try Task.checkCancellation()
                    try state.recordFile(file, for: id, cover: false)
                }
                state.transferJobs.append(TransferJob(id: id, title: book.title, uploading: true, task: task))
                let result = await task.result
                guard !stopped else { return }
                state.transferJobs.removeAll { $0.id == id }
                if case .failure(let error) = result {
                    if state.handleAuthError(error) { return }
                    if task.isCancelled || error.isCancellation { skipped.insert(id) }
                    else {
                        state.syncError = "「\(book.title)」をアップロードできませんでした。"
                        return
                    }
                } else {
                    await synchronize(manual: false)
                }
            }
        }
    }

    private func reporter(_ id: UUID) -> @Sendable (Double) -> Void {
        { [weak self] fraction in
            Task { @MainActor [weak self] in
                guard let self, !self.stopped,
                      let index = self.state.transferJobs.firstIndex(where: { $0.id == id }) else { return }
                self.state.transferJobs[index].progress = fraction
            }
        }
    }

    func downloadPDF(for book: BookRecord, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        let id = book.id
        guard !stopped, let book = state.data.books.first(where: { $0.id == id }),
              let file = book.remotePDFFileId else { throw CancellationError() }
        if let job = state.transferJobs.first(where: { $0.id == id }) {
            try await job.task.value
            return
        }
        if PDFStorageManager.hasLocalPDF(id) { return }
        let report = reporter(id)
        let task = Task {
            do {
                let expected = book.bytes > 0 ? book.bytes : nil
                guard try await drive.verifyFile(fileID: file, expectedBytes: expected) == .verified else {
                    throw GoogleDriveClient.Failure.http(404)
                }
                try await drive.downloadPDF(fileID: file, to: PDFStorageManager.pdf(id), expectedBytes: expected) { value in
                    report(value)
                    progress(value)
                }
            } catch GoogleDriveClient.Failure.http(404) {
                try Task.checkCancellation()
                try state.invalidatePDF(id, file: file)
                throw GoogleDriveClient.Failure.http(404)
            } catch {
                if !stopped { state.handleAuthError(error) }
                throw error
            }
            guard state.data.books.contains(where: { $0.id == id }) else {
                try PDFStorageManager.deleteLocalPDF(id)
                throw CancellationError()
            }
            state.downloadedBookIDs.insert(id)
            if !PDFStorageManager.hasCover(id) {
                try? await PDFStorageManager.generateCover(id)
                if book.remoteCoverFileId == nil { state.scheduleSync() }
                state.coverVersion[id, default: 0] += 1
            }
        }
        state.transferJobs.append(TransferJob(id: id, title: book.title, uploading: false, task: task))
        defer { if !stopped { state.transferJobs.removeAll { $0.id == id } } }
        try await task.value
    }
}
