import AppIntents
import Foundation

extension Notification.Name {
  static let zephyrOpenQuickPanel = Notification.Name("ZephyrOpenQuickPanel")
}

@available(iOS 16.0, *)
struct AskAssistantIntent: AppIntent {
  static var title: LocalizedStringResource = "Ask assistant"
  static var description = IntentDescription(
    "Opens Zephyr into the compact quick panel for fast offline answers."
  )
  static var openAppWhenRun: Bool = true

  @MainActor
  func perform() async throws -> some IntentResult {
    UserDefaults.standard.set(true, forKey: "zephyr_pending_quick_panel")
    NotificationCenter.default.post(name: .zephyrOpenQuickPanel, object: nil)
    return .result()
  }
}

@available(iOS 16.0, *)
struct ZephyrShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: AskAssistantIntent(),
      phrases: [
        "Ask assistant in \(.applicationName)",
        "Ask \(.applicationName)",
      ],
      shortTitle: "Ask assistant",
      systemImageName: "wind"
    )
  }
}
