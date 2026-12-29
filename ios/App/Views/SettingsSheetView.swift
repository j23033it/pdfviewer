import SwiftUI
import PdfShelfCore

struct SettingsSheetView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = state
        NavigationStack {
            Form {
                Toggle("触覚フィードバック", isOn: $model.settings.hapticsEnabled)
                Section("新しく追加する本") {
                    Picker("開き方向", selection: $model.settings.direction) {
                        ForEach(ReadingDirection.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    Toggle("iPad横向きで見開き", isOn: Binding(get: { state.settings.spread == .twoUp },
                        set: { state.settings.spread = $0 ? .twoUp : .single }))
                }
                let size = state.data.books.reduce(Int64(0)) { $0 + $1.bytes }
                LabeledContent("PDFの合計容量", value: ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                LabeledContent("バージョン", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")
            }.navigationTitle("設定").toolbar { Button("完了") { dismiss() } }.errors(state)
        }
    }
}
