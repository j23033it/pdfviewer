import SwiftUI

@main @MainActor
struct PdfShelfApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var state = AppState()
    var body: some Scene {
        WindowGroup {
            BookshelfView().environment(state)
                .onChange(of: phase) { _, value in state.handleScenePhaseChange(value) }
                #if DEBUG
                .preferredColorScheme(PDFStorageManager.demoRoot != nil &&
                    ProcessInfo.processInfo.arguments.contains("--ui-test-dark") ? .dark : nil)
                #endif
        }
    }
}

extension View {
    @MainActor func errors(_ state: AppState, active: Bool = true) -> some View {
        alert("PDF本棚", isPresented: Binding(get: { active && state.error != nil }, set: { if active && !$0 { state.error = nil } })) {
            Button("閉じる") { state.error = nil }
        } message: { Text(state.error ?? "") }
    }
}
