import UIKit

@MainActor
enum HapticManager {
    case selection, light, medium, success, warning, error

    func play(enabled: Bool) {
        guard enabled else { return }
        switch self {
        case .selection: UISelectionFeedbackGenerator().selectionChanged()
        case .light, .medium:
            UIImpactFeedbackGenerator(style: self == .light ? .light : .medium).impactOccurred()
        case .success, .warning, .error:
            UINotificationFeedbackGenerator().notificationOccurred(
                self == .success ? .success : (self == .warning ? .warning : .error))
        }
    }
}
