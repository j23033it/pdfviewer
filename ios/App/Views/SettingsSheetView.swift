import SwiftUI
import PdfShelfCore

@MainActor struct SettingsSheetView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    @State private var revoke = false
    @State private var logout = false
    @State private var clear = false
    @State private var localBytes: Int64 = 0

    private var syncSection: some View {
        @Bindable var model = state
        return Section("Google Drive 同期") {
            if state.needsReauthentication {
                Text("Google アカウントの再ログインが必要です").foregroundStyle(.red)
                if state.isSignedIn {
                    Button("再ログイン") {
                        Task {
                            await state.signOutFromGoogle()
                            await state.signInWithGoogle()
                        }
                    }
                }
            }
            if let email = state.syncAccountEmail {
                if let name = state.syncAccountName { Text(name) }
                Text(email).foregroundStyle(.secondary)
                if state.isSyncing || state.transferJobs.contains(where: { $0.uploading }) {
                    ProgressView("同期中…")
                } else if let date = state.lastSyncedAt {
                    LabeledContent("最終同期", value: date.formatted(date: .abbreviated, time: .shortened))
                }
                if let error = state.syncError { Text(error).foregroundStyle(.red) }
                Button("今すぐ同期") { Task { await state.syncNow() } }.disabled(state.isSyncing)
                Button("全端末の Google 連携を解除", role: .destructive) { revoke = true }
                    .alert("全端末の Google 連携を解除しますか？", isPresented: $revoke) {
                        Button("連携を解除", role: .destructive) { Task { await state.signOutFromGoogle(revoke: true) } }
                        Button("キャンセル", role: .cancel) {}
                    } message: { Text("この操作は同じアカウントでログインしている他の端末の同期も停止します") }
                Button("ログアウト", role: .destructive) { logout = true }
                    .alert("ログアウトしますか？", isPresented: $logout) {
                        Button("ログアウト", role: .destructive) { Task { await state.signOutFromGoogle() } }
                        Button("キャンセル", role: .cancel) {}
                    } message: { Text("端末の本棚は残ります。再開時には同じGoogleアカウントが必要です。") }
            } else {
                Text("PDF、表紙、しおり、読書位置、設定をGoogle Driveに保存します。他の端末のPDFは開くときにダウンロードします。")
                    .font(.footnote)
                if !state.hasBundledClientID {
                    TextField("iOS用OAuthクライアントID", text: $model.syncClientID)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().disabled(state.isAuthenticating)
                }
                Button("Google アカウントでログイン") { Task { await state.signInWithGoogle() } }
                    .disabled(state.isAuthenticating || !GoogleOAuthHelper.isValid(state.syncClientID.trimmingCharacters(in: .whitespacesAndNewlines)))
            }
        }
    }

    var body: some View {
        @Bindable var model = state
        NavigationStack {
            Form {
                if PDFStorageManager.demoRoot == nil { syncSection }
                Section {
                    Toggle("触覚フィードバック", isOn: $model.settings.hapticsEnabled)
                } footer: {
                    if !HapticManager.supportsDeviceHaptics {
                        Text("この端末は本体の触覚フィードバックに対応していません。設定は同期先のiPhoneや対応アクセサリに反映されます。")
                            .accessibilityIdentifier("settings.hapticsUnsupportedNote")
                    }
                }
                Section("新しく追加する本") {
                    Picker("開き方向", selection: $model.settings.direction) {
                        ForEach(ReadingDirection.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    Toggle("iPad横向きで見開き", isOn: Binding(get: { state.settings.spread == .twoUp },
                        set: { state.settings.spread = $0 ? .twoUp : .single }))
                }
                let size = state.data.books.reduce(Int64(0)) { $0 + $1.bytes }
                Section("ストレージ") {
                    LabeledContent("端末に保存中のPDF容量", value: ByteCountFormatter.string(fromByteCount: localBytes, countStyle: .file))
                    LabeledContent("本棚全体のPDF合計容量", value: ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                    if state.data.books.contains(where: { $0.remotePDFFileId != nil && state.isDownloaded($0) }) {
                        Button("端末のPDFキャッシュをすべて削除（クラウドには残す）", role: .destructive) { clear = true }
                            .alert("同期済みのPDFを端末から削除しますか？", isPresented: $clear) {
                                Button("削除", role: .destructive) { Task { await state.evictAllSyncedLocalPDFs() } }
                                Button("キャンセル", role: .cancel) {}
                            } message: { Text("表紙としおりは残ります。次に開くときは通信が必要です。") }
                    }
                }.task(id: state.downloadedBookIDs) {
                    let books = state.data.books
                    localBytes = await Task.detached(priority: .utility) {
                        PDFStorageManager.localPDFTotalBytes(for: books)
                    }.value
                }
                LabeledContent("バージョン", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")
            }.navigationTitle("設定").toolbar { Button("完了") { dismiss() } }.errors(state)
        }
    }
}
