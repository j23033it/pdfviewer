import SwiftUI
import PDFKit
import PdfShelfCore

@MainActor struct ReaderView: View {
    enum Panel: Int, Identifiable {
        case outline, search, marks
        var id: Int { rawValue }
    }
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State var book: BookRecord
    @State private var panel: Panel?
    @State private var outline = [OutlineNode]()
    @State private var loadingOutline = true
    @State private var search = ReaderSearch()
    @State private var document: PDFDocument?
    @State private var openingError: String?
    @State private var pages: [Int] = []
    @State private var jump: PageJump?
    @State private var visible = true
    @State private var dragging = false
    @State private var preview: Int
    @State private var lastSeek = Date.distantPast
    private var rtl: Bool { book.direction == .rightToLeft }
    private var mark: BookmarkRecord? {
        book.bookmarks.first { $0.pageIndex == book.pageIndex }
            ?? book.bookmarks.first { pages.contains($0.pageIndex) }
    }

    init(book: BookRecord) {
        _book = State(initialValue: book)
        _preview = State(initialValue: book.pageIndex)
    }

    var body: some View {
        GeometryReader { geo in
            let spread = PageNavigationMath.twoUp(book.spread, pad: UIDevice.current.userInterfaceIdiom == .pad,
                                                 width: geo.size.width, height: geo.size.height)
            Group {
                if let document {
                    PDFKitReaderView(document: document, book: book, spread: spread, jump: jump) { index, visiblePages in
                        guard !dragging else { return }
                        pages = visiblePages
                        if index != book.pageIndex {
                            guard state.data.books.first(where: { $0.id == book.id })?.pageIndex == book.pageIndex else { return }
                            guard state.updateReadingPosition(book.id, pageIndex: index) else { return }
                            book.pageIndex = index
                            preview = index
                            state.feedback(.selection)
                        }
                    } tapped: {
                        withAnimation(.easeInOut(duration: 0.2)) { visible.toggle() }
                    }
                } else if let openingError {
                    ContentUnavailableView(openingError, systemImage: "doc.badge.ellipsis")
                } else {
                    if let job = state.transferJobs.first(where: { $0.id == book.id && !$0.uploading }) {
                        VStack {
                            ProgressView(value: job.progress) { Text("PDFをダウンロード中…") }
                                currentValueLabel: { Text(job.progress, format: .percent.precision(.fractionLength(0))) }
                            Button("キャンセル") { state.cancelTransfer(book.id); dismiss() }
                        }.padding(32)
                    } else { ProgressView("PDFを読み込み中…") }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .overlay(alignment: .top) { if visible { header.transition(.move(edge: .top)) } }
            .overlay(alignment: .bottom) { if visible && document != nil { seek.transition(.move(edge: .bottom)) } }
            .overlay { if dragging { indicator.allowsHitTesting(false) } }
        }
        .ignoresSafeArea(.keyboard)
        .statusBarHidden(!visible)
        .task(id: search.stopped ? nil : search.query) {
            await search.run(PDFStorageManager.pdf(book.id), state: state)
        }
        .onChange(of: state.data.books.first(where: { $0.id == book.id })) { _, latest in
            guard var latest else { dismiss(); return }
            if dragging {
                latest.pageIndex = book.pageIndex
            } else if latest.pageIndex != book.pageIndex {
                preview = latest.pageIndex
                jump = PageJump(page: latest.pageIndex)
            }
            book = latest
        }
        .onDisappear { state.scheduleSync(seconds: 0) }
        .task {
            guard let latest = state.data.books.first(where: { $0.id == book.id }) else {
                openingError = "この本は削除されました"
                return
            }
            if !PDFStorageManager.hasLocalPDF(book.id) {
                guard latest.remotePDFFileId != nil else {
                    openingError = "PDFが端末にありません。アップロード元の端末で同期してください。"
                    return
                }
                guard state.isSignedIn else {
                    openingError = "設定でGoogleにログインしてから開いてください。"
                    return
                }
                do { try await state.downloadBook(latest) }
                catch {
                    if error.isCancellation { dismiss(); return }
                    openingError = state.needsReauthentication ? "Google アカウントの再ログインが必要です" : "PDFをダウンロードできませんでした。"
                    return
                }
            }
            let url = PDFStorageManager.pdf(book.id)
            let opened = await Task.detached(priority: .userInitiated) { PDFDocument(url: url) }.value
            guard !Task.isCancelled else { return }
            guard let opened, !opened.isLocked, opened.pageCount > 0, opened.pageCount == book.pageCount else {
                openingError = opened?.pageCount == 0 ? "ページがないPDFです" : "PDFを開けませんでした"
                state.feedback(.error)
                return
            }
            guard let current = state.data.books.first(where: { $0.id == book.id }) else {
                openingError = "この本は削除されました"
                return
            }
            book = current
            preview = current.pageIndex
            document = opened
            state.touchLastRead(book.id)
            let worker = Task.detached(priority: .utility) { PDFOutlineExtractor.read(url) }
            outline = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
            loadingOutline = false
        }
        .sheet(item: $panel) { item in
            Group {
                switch item {
                case .outline: OutlineSheetView(loading: loadingOutline, nodes: outline, currentPage: book.pageIndex) { go($0) }
                case .search: SearchSheetView(go: { go($0.pageIndex, range: $0.range) }, search: search)
                case .marks: BookmarksSheetView(book: $book) { go($0) }
                }
            }.errors(state)
        }.errors(state, active: panel == nil)
    }

    private func go(_ index: Int, range: NSRange? = nil) {
        guard (0..<book.pageCount).contains(index) else { return }
        panel = nil
        jump = PageJump(page: index, range: range)
        state.feedback(.light)
    }

    private var header: some View {
        HStack(spacing: 0) {
            Button("戻る", systemImage: "chevron.left") { dismiss() }.accessibilityIdentifier("reader.backButton")
            Text(book.title).font(.headline).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            if document != nil {
                Button("しおり", systemImage: mark == nil ? "bookmark" : "bookmark.fill") {
                    if let mark { state.removeBookmark(book.id, bookmarkID: mark.id); state.feedback(.light) }
                    else { state.putBookmark(book.id, mark: BookmarkRecord(pageIndex: book.pageIndex)); state.feedback(.success) }
                }.accessibilityIdentifier("reader.bookmarkToggleButton")
                Button("目次", systemImage: "list.bullet") { panel = .outline }.accessibilityIdentifier("reader.outlineButton")
                Button("本文検索", systemImage: "magnifyingglass") { panel = .search }.accessibilityIdentifier("reader.searchButton")
                Button("しおり一覧", systemImage: "book.closed") { panel = .marks }.accessibilityIdentifier("reader.bookmarksButton")
                Menu("表示設定", systemImage: "textformat.size") {
                    Picker("開き方向", selection: Binding(get: { book.direction }, set: {
                        state.updateDirection(book.id, direction: $0)
                        state.feedback(.selection)
                    })) {
                        ForEach(ReadingDirection.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    Toggle("iPad横向きで見開き", isOn: Binding(get: { book.spread == .twoUp },
                        set: { state.updateSpread(book.id, spread: $0 ? .twoUp : .single); state.feedback(.selection) }))
                }.accessibilityIdentifier("reader.displayMenuButton")
            }
        }.labelStyle(.iconOnly).buttonStyle(ReaderButtonStyle()).padding(.horizontal, 4).background(.regularMaterial)
    }

    private var indicator: some View {
        VStack {
            Text("\(preview + 1) / \(book.pageCount)").font(.title.monospacedDigit())
            if let chapter = OutlineNode.chapter(in: outline, at: preview) {
                Text(chapter.title).lineLimit(2)
            }
        }.padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16)).padding()
    }

    private var seek: some View {
        let count = book.pageCount
        let value = Binding<Double>(get: {
            PageNavigationMath.slider(dragging ? preview : book.pageIndex, count: count)
        }, set: { newValue in
            let page = PageNavigationMath.page(newValue, count: count)
            guard page != preview else { return }
            preview = page
            if !dragging || Date().timeIntervalSince(lastSeek) >= 0.12 {
                lastSeek = Date()
                jump = PageJump(page: preview)
                state.feedback(.selection)
            }
        })
        return VStack(spacing: 2) {
            Text("\(book.pageIndex + 1) / \(count)")
            HStack {
                Text("\(rtl ? count : 1)")
                Slider(value: value, in: 0...Double(max(1, count - 1))) { editing in
                    if editing {
                        HapticManager.selection.prepare(enabled: state.settings.hapticsEnabled)
                        preview = book.pageIndex
                    }
                    dragging = editing
                    if !editing {
                        let saved = state.updateReadingPosition(book.id, pageIndex: preview)
                        guard let latest = state.data.books.first(where: { $0.id == book.id }) else { dismiss(); return }
                        book = latest
                        if !saved { preview = latest.pageIndex }
                        go(preview)
                    }
                }.environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
                .id(book.direction)
                .disabled(count < 2)
                Text("\(rtl ? 1 : count)")
            }
        }.font(.caption.monospacedDigit()).padding().background(.regularMaterial)
    }
}

private struct ReaderButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(width: 42, height: 44).opacity(configuration.isPressed ? 0.45 : 1)
    }
}
