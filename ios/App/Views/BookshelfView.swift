import SwiftUI
import PdfShelfCore

@MainActor struct BookshelfView: View {
    @Environment(AppState.self) private var state
    @State private var query = ""
    @State private var picker = false
    @State private var settings = false
    @State private var reading: BookRecord?
    @State private var target: BookRecord?
    @State private var rename = false
    @State private var removing = false
    @State private var title = ""

    private var books: [BookRecord] {
        let sort = state.settings.sort
        return state.data.books.filter { query.isEmpty || $0.title.localizedStandardContains(query) }.sorted {
            switch sort {
            case .recent: return ($0.lastRead ?? $0.added) > ($1.lastRead ?? $1.added)
            case .added: return $0.added > $1.added
            case .title: return $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
        }
    }

    var body: some View {
        @Bindable var model = state
        NavigationStack {
            VStack {
                if state.needsReauthentication {
                    Button("Google アカウントの再ログインが必要です") { settings = true }
                } else if state.isSignedIn, let error = state.syncError {
                    HStack {
                        Text(error).font(.footnote).foregroundStyle(.secondary)
                        Button("再試行") { Task { await state.syncNow() } }
                    }.padding(.horizontal)
                }
                if !state.transferJobs.isEmpty {
                    ScrollView {
                        ForEach(state.transferJobs) { job in
                            HStack {
                                ProgressView(value: job.progress) {
                                    Text((job.uploading ? "アップロード中　" : "ダウンロード中　") + job.title).lineLimit(1)
                                } currentValueLabel: { Text(job.progress, format: .percent.precision(.fractionLength(0))) }
                                Button("中止") { state.cancelTransfer(job.id) }
                            }.padding(.horizontal)
                        }
                    }.frame(height: min(180, CGFloat(state.transferJobs.count) * 64))
                }
                if !state.jobs.isEmpty {
                    ScrollView {
                        ForEach(state.jobs) { job in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text("取り込み中　\(job.name)").lineLimit(1)
                                    if let progress = job.progress {
                                        ProgressView(value: progress) { Text(progress, format: .percent.precision(.fractionLength(0))) }
                                    } else { ProgressView("ダウンロード待ち…") }
                                }
                                Button("中止") { state.cancel(job) }
                            }.padding(.horizontal)
                        }
                    }.frame(height: min(228, CGFloat(state.jobs.count) * 76))
                }
                if state.loadFailed {
                    ContentUnavailableView {
                        Label("本棚を読み込めませんでした", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text("PDFは端末に残っています。読み込めるまで保存を停止しています。")
                    } actions: { Button("再読み込み") { state.reload() } }
                } else if books.isEmpty {
                    if query.isEmpty {
                        ContentUnavailableView("本棚は空です", systemImage: "books.vertical",
                                               description: Text("右下の＋からPDFを追加しましょう。"))
                    } else { ContentUnavailableView.search(text: query) }
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 18)], spacing: 24) {
                            ForEach(books) { book in
                                Button { reading = book } label: { BookCoverCard(
                                    book: book, isDownloaded: state.isDownloaded(book),
                                    isUploading: state.transferJobs.contains { $0.id == book.id && $0.uploading },
                                    coverVersion: state.coverVersion[book.id] ?? 0
                                ) }.accessibilityIdentifier("bookshelf.book.\(book.title)")
                                    .buttonStyle(.plain).contextMenu { actions(book) }
                            }
                        }.padding().padding(.bottom, 120)
                    }.refreshable { await state.syncNow() }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                Button { state.feedback(.light); picker = true } label: {
                    Image(systemName: "plus").font(.title2.bold()).frame(width: 58, height: 58)
                        .background(Color.accentColor, in: Circle()).foregroundStyle(.white).shadow(radius: 4)
                }.disabled(state.loadFailed).accessibilityLabel("PDFを追加").accessibilityIdentifier("bookshelf.addButton").padding()
            }
            .navigationTitle("PDF本棚").searchable(text: $query, prompt: "タイトルで検索")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !state.loadFailed {
                        Menu("並び替え", systemImage: "arrow.up.arrow.down") {
                            Picker("並び替え", selection: $model.settings.sort) {
                                ForEach(BookshelfSortOrder.allCases, id: \.self) { Text($0.rawValue) }
                            }
                        }
                        Button("設定", systemImage: "gearshape") { settings = true }.accessibilityIdentifier("bookshelf.settingsButton")
                    }
                }
            }
            .sheet(isPresented: $picker) {
                DocumentPickerView { urls in picker = false; urls.forEach { state.ingest($0) } }
            }
            .sheet(isPresented: $settings) { SettingsSheetView() }
            .fullScreenCover(item: $reading) { ReaderView(book: $0) }
            .alert("タイトルを変更", isPresented: $rename) {
                TextField("タイトル", text: $title)
                Button("保存") {
                    if let target {
                        state.updateTitle(target.id, title: title.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("キャンセル", role: .cancel) {}
            }
            .alert("「\(target?.title ?? "")」を削除しますか？", isPresented: $removing) {
                Button("削除", role: .destructive) { if let target { state.delete(target) } }
                Button("キャンセル", role: .cancel) {}
            } message: { Text(state.isSignedIn ? "この端末と Google Drive（同期済みの全デバイス）から PDF としおりを削除します。元のファイルは残ります。" : "アプリ内のPDFとしおりを削除します。元のファイルは残ります。") }
            .alert("同じ名前とサイズのPDFがあります", isPresented: Binding(
                get: { state.duplicate != nil && reading == nil && !settings && !picker && state.error == nil },
                set: { _ in }
            )) {
                Button("追加する") { state.resolveDuplicate(importAgain: true) }
                Button("キャンセル", role: .cancel) { state.resolveDuplicate(importAgain: false) }
            } message: { Text("「\(state.duplicate?.lastPathComponent ?? "")」をもう一度追加しますか？") }
            .errors(state, active: reading == nil && !settings && !picker)
        }
    }

    @ViewBuilder private func actions(_ book: BookRecord) -> some View {
        let next: ReadingDirection = book.direction == .leftToRight ? .rightToLeft : .leftToRight
        Button("\(next.rawValue)に変更") {
            state.updateDirection(book.id, direction: next)
            state.feedback(.selection)
        }
        Button("タイトルを変更") { target = book; title = book.title; rename = true }
        if book.remotePDFFileId != nil {
            if state.isDownloaded(book) {
                Button("端末のキャッシュを削除") { Task { await state.evictLocalPDF(book) } }
            } else {
                Button("端末にダウンロード") {
                    Task {
                        do { try await state.downloadBook(book); state.feedback(.success) }
                        catch let error where error.isCancellation || state.needsReauthentication || state.error != nil {}
                        catch { state.fail("PDFをダウンロードできませんでした。") }
                    }
                }.disabled(!state.isSignedIn)
            }
        }
        Button("本を削除", role: .destructive) { state.feedback(.medium); target = book; removing = true }
    }
}
