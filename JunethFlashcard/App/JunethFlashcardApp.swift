import SwiftUI

/// The same program is the app and, when Claude starts it with `--mcp`, the connector Claude talks to.
@main
enum Launcher {
    static func main() {
        if CommandLine.arguments.contains(Connector.argument) { Connector.main() } else { JunethFlashcardApp.main() }
    }
}

struct JunethFlashcardApp: App {
    @State private var store: LibraryStore
    @State private var isShowingSettings = false
    /// `nil` in the tests, which make their own.
    @State private var tutor: Tutor?

    init() {
        FontLibrary.registerBundledFonts()
        let store = LibraryStore(fileURL: AppInfo.isRunningTests ? nil : LibraryStore.defaultFileURL)
        _store = State(initialValue: store)
        guard !AppInfo.isRunningTests else { return }
        _tutor = State(initialValue: Tutor(store: store, key: .shared, claude: .standard))
        LibraryLink.listen { LibraryTools(store: store).run($0) }
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { store.prepareToQuit() }
        }
    }

    var body: some Scene {
        Window(AppInfo.name, id: "main") {
            RootView(isShowingSettings: $isShowingSettings)
                .environment(store)
                .environment(\.tutor, tutor)
                .frame(minWidth: 1080, minHeight: 720)
                .standardTitleBar()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 960)
        .commands { AppCommands(store: store) { isShowingSettings = true } }
    }
}

enum AppInfo {
    /// Read from the bundle, so the product name in Xcode is the only place to change it.
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Juneth Flashcard"
    /// Shown in each screen's top bar. A debug build has a library of its own, so it says which one it is.
    #if DEBUG
    static let shortName = "Juneth Dev"
    #else
    static let shortName = "Juneth"
    #endif
    /// The tests run inside the app, which mustn't open the learner's own library then.
    static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
}

/// The learner's light or dark choice. Follows the system until they pick one.
enum Appearance: String, CaseIterable {
    case system, light, dark

    static let storageKey = "appearance"

    var name: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}
