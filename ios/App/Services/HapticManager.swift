import CoreHaptics
import UIKit

@MainActor
enum HapticManager {
    case selection, light, medium, success, warning, error

    static let supportsDeviceHaptics: Bool = {
        #if targetEnvironment(simulator)
        return UIDevice.current.userInterfaceIdiom != .pad
        #else
        return CHHapticEngine.capabilitiesForHardware().supportsHaptics
        #endif
    }()

    @MainActor
    private struct Generators {
        weak var view: UIView?
        let wasBound: Bool
        let selection: UISelectionFeedbackGenerator
        let light: UIImpactFeedbackGenerator
        let medium: UIImpactFeedbackGenerator
        let notification: UINotificationFeedbackGenerator

        init(view: UIView?) {
            self.view = view
            wasBound = view != nil
            if #available(iOS 17.5, *), let view {
                selection = UISelectionFeedbackGenerator(view: view)
                light = UIImpactFeedbackGenerator(style: .light, view: view)
                medium = UIImpactFeedbackGenerator(style: .medium, view: view)
                notification = UINotificationFeedbackGenerator(view: view)
            } else {
                selection = UISelectionFeedbackGenerator()
                light = UIImpactFeedbackGenerator(style: .light)
                medium = UIImpactFeedbackGenerator(style: .medium)
                notification = UINotificationFeedbackGenerator()
            }
        }
    }

    private static var cached: Generators?

    private static var generators: Generators {
        var view: UIView?
        if #available(iOS 17.5, *) {
            let windows = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .filter { $0.activationState == .foregroundActive }
                .flatMap { $0.windows }
            view = windows.first(where: \.isKeyWindow) ?? windows.first
        }
        if let cached {
            if let old = cached.view {
                // 一時的に非アクティブになっても紐付けを維持する。
                if view == nil || old === view { return cached }
                if #available(iOS 17.5, *) {
                    old.removeInteraction(cached.selection)
                    old.removeInteraction(cached.light)
                    old.removeInteraction(cached.medium)
                    old.removeInteraction(cached.notification)
                }
            } else if !cached.wasBound && view == nil {
                return cached
            }
        }
        let generators = Generators(view: view)
        cached = generators
        return generators
    }

    func prepare(enabled: Bool) {
        guard enabled else { return }
        let generators = Self.generators
        switch self {
        case .selection: generators.selection.prepare()
        case .light: generators.light.prepare()
        case .medium: generators.medium.prepare()
        case .success, .warning, .error: generators.notification.prepare()
        }
    }

    func play(enabled: Bool) {
        guard enabled else { return }
        let generators = Self.generators
        switch self {
        case .selection:
            generators.selection.selectionChanged()
            generators.selection.prepare()
        case .light, .medium:
            let impact = self == .light ? generators.light : generators.medium
            impact.impactOccurred()
        case .success, .warning, .error:
            generators.notification.notificationOccurred(
                self == .success ? .success : (self == .warning ? .warning : .error))
        }
    }
}
