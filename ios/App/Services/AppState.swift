import UIKit
import SwiftUI
import PdfShelfCore

extension Error {
    var isCancellation: Bool {
        self is CancellationError || (self as? URLError)?.code == .cancelled
    }
}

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
        guard PDFStorageManager.demoRoot == nil else { return }
        let service = GoogleAuthService()
        auth = service
        do {
            try service.restore()
            connect(service)
        } catch { syncError = "ログイン情報を読み込めませんでした。" }
        syncClientID = service.clientID
    }

    func reload() {
        do {
            data = try store.load()
            refreshDownloads()
            loadFailed = false
            scheduleSync(seconds: 0)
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
            next.settings.updatedAt = Date()
            do { try store.save(next); data = next; scheduleSync() }
            catch { fail("設定を保存できませんでした。") }
        }
    }

    func feedback(_ event: HapticManager) { event.play(enabled: settings.hapticsEnabled) }

    func fail(_ message: String) {
        error = message
        feedback(.error)
    }

    private func edit(_ id: UUID, delay: Int = 1, _ change: (inout BookRecord) -> Void) {
        guard let old = data.books.first(where: { $0.id == id }) else { return }
        var value = old
        change(&value)
        guard value != old else { return }
        do { try store.put(value, in: &data); scheduleSync(seconds: delay) }
        catch { fail("読書情報を保存できませんでした。") }
    }

    func touchLastRead(_ bookID: UUID) {
        edit(bookID, delay: 3) { $0.lastRead = Date() }
    }

    func updateReadingPosition(_ bookID: UUID, pageIndex: Int) -> Bool {
        edit(bookID, delay: 3) {
            guard $0.pageIndex != pageIndex, (0..<$0.pageCount).contains(pageIndex) else { return }
            $0.pageIndex = pageIndex
            $0.readingStateUpdatedAt = Date()
            $0.lastRead = $0.readingStateUpdatedAt
        }
        return data.books.first(where: { $0.id == bookID })?.pageIndex == pageIndex
    }

    func updateTitle(_ bookID: UUID, title: String) {
        edit(bookID) { if $0.title != title { $0.title = title; $0.updatedAt = Date() } }
    }

    func updateDirection(_ bookID: UUID, direction: ReadingDirection) {
        edit(bookID) { if $0.direction != direction { $0.direction = direction; $0.updatedAt = Date() } }
    }

    func updateSpread(_ bookID: UUID, spread: PageSpreadMode) {
        edit(bookID) { if $0.spread != spread { $0.spread = spread; $0.updatedAt = Date() } }
    }

    func putBookmark(_ bookID: UUID, mark: BookmarkRecord) {
        edit(bookID) { $0.put(mark) }
    }

    func removeBookmark(_ bookID: UUID, bookmarkID: UUID) {
        edit(bookID) { $0.remove(bookmarkID) }
    }

    func delete(_ book: BookRecord) {
        do {
            try store.delete(book.id, in: &data)
            cancelTransfer(book.id)
            downloadedBookIDs.remove(book.id)
            scheduleSync()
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
                downloadedBookIDs.insert(id)
                scheduleSync()
                feedback(.success)
            } catch {
                try? PDFStorageManager.delete(id)
                guard !task.isCancelled, !error.isCancellation else { return }
                switch error {
                case PDFStorageManager.ImportError.duplicate: enqueueDuplicate(url)
                case PDFStorageManager.ImportError.empty: fail("ページがないPDFは取り込めません。")
                default: fail("「\(url.lastPathComponent)」を取り込めませんでした。空き容量やPDFの保護設定をご確認ください。")
                }
            }
        }
    }

    private var auth: GoogleAuthService?
    private var coordinator: SyncCoordinator?
    private var debounce: Task<Void, Never>?
    var syncAccountEmail: String?
    var syncAccountName: String?
    var isSignedIn: Bool { syncAccountEmail != nil }
    var hasBundledClientID: Bool { auth?.hasBundledClientID ?? false }
    var syncClientID = ""
    var isAuthenticating = false
    var isSyncing = false
    var lastSyncedAt: Date?
    private(set) var needsReauthentication = false

    @discardableResult
    func handleAuthError(_ error: Error) -> Bool {
        guard case GoogleAuthError.reauthenticationRequired = error else { return false }
        needsReauthentication = true
        syncError = nil
        return true
    }

    var syncError: String?
    var transferJobs: [TransferJob] = []
    var coverVersion: [UUID: Int] = [:]
    var downloadedBookIDs: Set<UUID> = []

    private func refreshDownloads() {
        downloadedBookIDs = Set(data.books.map(\.id).filter(PDFStorageManager.hasLocalPDF))
    }

    func apply(_ library: LibraryData) throws {
        try store.save(library)
        data = library
        refreshDownloads()
    }

    func recordFile(_ file: String?, for id: UUID, cover: Bool) throws {
        guard let index = data.books.firstIndex(where: { $0.id == id }) else { return }
        var next = data
        if cover {
            next.books[index].remoteCoverFileId = file
            next.books[index].remoteCoverUpdatedAt = max(Date(), data.books[index].remoteCoverUpdatedAt.addingTimeInterval(0.001))
        } else {
            next.books[index].remotePDFFileId = file
            next.books[index].remotePDFUpdatedAt = max(Date(), data.books[index].remotePDFUpdatedAt.addingTimeInterval(0.001))
        }
        try store.save(next)
        data = next
    }

    private func connect(_ service: GoogleAuthService) {
        guard let session = service.session else { return }
        syncAccountEmail = session.email
        syncAccountName = session.displayName
        coordinator = SyncCoordinator(state: self, auth: service)
        scheduleSync(seconds: 0)
    }

    func signInWithGoogle() async {
        guard let auth, !isAuthenticating, !isSignedIn else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        syncClientID = syncClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await auth.signIn(syncClientID)
            needsReauthentication = false
            connect(auth)
            feedback(.success)
        } catch GoogleAuthService.Failure.otherAccount {
            fail("この本棚を以前同期したGoogleアカウントでログインしてください。")
        } catch GoogleAuthError.drivePermissionDenied {
            fail("Google Driveへのアクセスが許可されませんでした。ログイン時に権限を許可してください。")
        } catch {
            guard !error.isCancellation, !handleAuthError(error) else { return }
            fail(hasBundledClientID
                ? "Google アカウントでログインできませんでした。通信環境をご確認のうえ、もう一度お試しください。"
                : "クライアントIDと通信環境をご確認ください。")
        }
    }

    func signOutFromGoogle(revoke: Bool = false) async {
        guard let auth, !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        debounce?.cancel()
        coordinator?.stop()
        coordinator = nil
        syncAccountEmail = nil
        syncAccountName = nil
        lastSyncedAt = nil
        syncError = nil
        do { try await auth.signOut(revoke: revoke); needsReauthentication = false; feedback(.light) }
        catch {
            connect(auth)
            if !error.isCancellation { fail(revoke ? "Google 連携を解除できませんでした。" : "ログアウトできませんでした。") }
        }
    }

    func scheduleSync(seconds: Int = 1) {
        guard let coordinator, !loadFailed else { return }
        debounce?.cancel()
        debounce = Task {
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            guard !Task.isCancelled else { return }
            await coordinator.synchronize(manual: false)
        }
    }

    func syncNow() async {
        debounce?.cancel()
        await coordinator?.synchronize(manual: true)
    }

    func handleScenePhaseChange(_ phase: ScenePhase) {
        if phase == .active { scheduleSync(seconds: 0) }
        guard phase == .background, let coordinator, backgroundID == .invalid else { return }
        debounce?.cancel()
        backgroundID = UIApplication.shared.beginBackgroundTask(withName: "PdfShelfSync") { [weak self] in
            MainActor.assumeIsolated { self?.endBackgroundSync() }
        }
        let identifier = backgroundID
        Task {
            await coordinator.synchronize(manual: false)
            await coordinator.waitForUploads()
            if backgroundID == identifier { endBackgroundSync() }
        }
    }

    private var backgroundID: UIBackgroundTaskIdentifier = .invalid

    private func endBackgroundSync() {
        guard backgroundID != .invalid else { return }
        let identifier = backgroundID
        backgroundID = .invalid
        UIApplication.shared.endBackgroundTask(identifier)
    }

    func cancelTransfer(_ id: UUID) {
        transferJobs.first { $0.id == id }?.task.cancel()
    }

    func downloadBook(_ book: BookRecord) async throws {
        guard let coordinator else { throw CancellationError() }
        try await coordinator.downloadPDF(for: book)
    }

    func isDownloaded(_ book: BookRecord) -> Bool { downloadedBookIDs.contains(book.id) }

    func invalidatePDF(_ id: UUID, file: String) throws {
        guard data.books.first(where: { $0.id == id })?.remotePDFFileId == file else { return }
        try recordFile(nil, for: id, cover: false)
        scheduleSync()
        fail("Drive上のPDFが見つからないか、サイズが異なります。PDFが残っている端末から再同期してください。")
    }

    @discardableResult
    func evictLocalPDF(_ book: BookRecord, notify: Bool = true) async -> Bool {
        guard let current = data.books.first(where: { $0.id == book.id }),
              let file = current.remotePDFFileId, isDownloaded(current) else { return false }
        guard let coordinator, current.bytes > 0 else {
            fail("Drive上のPDFを確認できないため、端末のPDFを残しました。")
            return false
        }
        do {
            let result = try await coordinator.verifyPDF(file, bytes: current.bytes)
            try Task.checkCancellation()
            guard self.coordinator === coordinator,
                  let latest = data.books.first(where: { $0.id == book.id }),
                  latest.remotePDFFileId == file, latest.bytes == current.bytes, isDownloaded(latest) else { return false }
            guard result == .verified else {
                try invalidatePDF(book.id, file: file)
                return false
            }
            try PDFStorageManager.deleteLocalPDF(book.id)
            downloadedBookIDs.remove(book.id)
            if notify { feedback(.light) }
            return true
        } catch {
            guard !error.isCancellation, !handleAuthError(error) else { return false }
            fail("Driveの確認またはキャッシュの削除に失敗しました。端末のPDFは残しています。")
            return false
        }
    }

    func evictAllSyncedLocalPDFs() async {
        var removed = false
        for book in data.books where book.remotePDFFileId != nil {
            if await evictLocalPDF(book, notify: false) { removed = true }
            if Task.isCancelled || needsReauthentication { break }
        }
        if removed { feedback(.light) }
    }
}
