import Foundation
import Observation
import Security

/// A secret of the learner's, such as their own Gemini API key. It's kept in the Keychain and nowhere else: not in the settings, the library, a
/// backup or a log.
///
/// The app is signed without a developer account, so to the Keychain each new version is another app. macOS then asks
/// for the learner's password before the key can be read, though not to see that there is one. So read it only when it's
/// about to be used.
@Observable
final class TutorKey {
    static let shared = TutorKey(service: "\(Bundle.main.bundleIdentifier ?? AppInfo.name).gemini")

    /// The last few characters, to tell which key it is. `nil` when there's none.
    private(set) var ending: String?

    @ObservationIgnored private let service: String
    @ObservationIgnored private let label: String
    /// Once it's been read, until the app quits.
    @ObservationIgnored private var inUse: String?
    private static let endingLength = 4

    nonisolated struct Failure: LocalizedError {
        let status: OSStatus
        var errorDescription: String? { SecCopyErrorMessageString(status, nil) as String? }
    }

    /// Tests give a service of their own.
    /// - Parameter label: What macOS calls it when it asks for a password.
    init(service: String, label: String = "Gemini API key") {
        self.service = service
        self.label = label
        ending = storedEnding()
    }

    private var item: [CFString: Any] { Self.item(service) }

    private nonisolated static func item(_ service: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "API key"]
    }

    /// Takes the place of the one before.
    func save(_ text: String) throws {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        inUse = nil
        // Short enough to be a mistake, so none of it is shown.
        let ending = key.count > 2 * Self.endingLength ? String(key.suffix(Self.endingLength)) : "…"
        defer { self.ending = storedEnding() }
        try store(key, ending)
    }

    func remove() throws {
        inUse = nil
        let status = SecItemDelete(item as CFDictionary)
        // An older version's can't be deleted, but it can be emptied.
        if status != errSecSuccess, status != errSecItemNotFound { try update("", "") }
        ending = nil
    }

    /// The key, for a message that's about to be sent. macOS is only asked for it once, and not on the main thread, as it
    /// may be waiting for the learner's password.
    func readForUse() async throws -> String? {
        guard ending != nil else { return nil }
        if let inUse { return inUse }
        let service = service
        inUse = try await Task.detached { try Self.read(service) }.value
        return inUse
    }

    /// Can bring up macOS's request for a password.
    func read() throws -> String? { ending == nil ? nil : try Self.read(service) }

    private nonisolated static func read(_ service: String) throws -> String? {
        var found: CFTypeRef?
        let status = SecItemCopyMatching(item(service).merging([kSecReturnData: true]) { $1 } as CFDictionary, &found)
        guard status != errSecItemNotFound else { return nil }
        guard status == errSecSuccess, let data = found as? Data else { throw Failure(status: status) }
        return String(decoding: data, as: UTF8.self)
    }

    private func store(_ key: String, _ ending: String) throws {
        // A new one belongs to this version, which can then read it without asking.
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { return try update(key, ending) }
        let new = item.merging([
            kSecAttrLabel: "\(AppInfo.name): \(label)", kSecAttrComment: ending, kSecValueData: Data(key.utf8)
        ]) { $1 }
        try check(SecItemAdd(new as CFDictionary, nil))
    }

    private func update(_ key: String, _ ending: String) throws {
        let changes: [CFString: Any] = [kSecAttrComment: ending, kSecValueData: Data(key.utf8)]
        try check(SecItemUpdate(item as CFDictionary, changes as CFDictionary))
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    /// Kept beside the key, as this can be read without a password.
    private func storedEnding() -> String? {
        var found: CFTypeRef?
        SecItemCopyMatching(item.merging([kSecReturnAttributes: true]) { $1 } as CFDictionary, &found)
        let ending = (found as? [CFString: Any])?[kSecAttrComment] as? String
        return ending?.isEmpty == false ? ending : nil
    }
}
