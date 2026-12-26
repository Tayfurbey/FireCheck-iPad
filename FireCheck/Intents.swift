import AppIntents
import Foundation

/// Siri ve Kestirmeler: "Fire Check ile yeni not"
struct NewNoteIntent: AppIntent {
    static var title: LocalizedStringResource = "Yeni not"
    static var description = IntentDescription("Fire Check'i açar ve boş bir not başlatır.")
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(true, forKey: "intentNewNote")
        return .result()
    }
}

struct FireShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: NewNoteIntent(), phrases: ["\(.applicationName) yeni not", "\(.applicationName) ile not al"])
    }
}
