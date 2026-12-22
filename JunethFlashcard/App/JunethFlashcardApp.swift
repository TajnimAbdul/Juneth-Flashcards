import SwiftUI

@main
struct JunethFlashcardApp: App {
    @State private var store = LibraryStore(fileURL: LibraryStore.defaultFileURL)

    init() {
        FontLibrary.registerBundledFonts()
    }

    var body: some Scene {
        Window(AppInfo.name, id: "main") {
            RootView()
                .environment(store)
                .frame(minWidth: 1080, minHeight: 720)
                .standardTitleBar()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 960)
        .commands { AppCommands(store: store) }
    }
}

enum AppInfo {
    /// Read from the bundle, so the product name in Xcode is the only place to change it.
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Juneth Flashcard"
    /// Shown in each screen's top bar.
    static let shortName = "Juneth"
}

/// The learner's light or dark choice. Follows the system until they pick one.
enum Appearance: String {
    case system, light, dark

    static let storageKey = "appearance"

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
