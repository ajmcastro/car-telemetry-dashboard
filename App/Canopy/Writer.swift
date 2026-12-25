import Foundation
import FoundationModels
import Intelligence

/// Lets Apple's on-device language model put finished facts into nicer words. Whatever it writes is thrown away if a
/// number was added, lost or changed, or if it takes too long. Nothing leaves the iPad.
enum Writer {
    static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    static func reword(_ facts: [String], _ language: Language) async -> [String] {
        let locale = Locale(identifier: language.rawValue), text = facts.joined(separator: " ")
        guard !facts.isEmpty, isAvailable, SystemLanguageModel.default.supportsLocale(locale) else { return facts }
        let work = Task { () -> String? in
            let s = LanguageModelSession(instructions: """
                Rewrite the facts as a short, calm message to a driver, at most four sentences, in \(language == .portuguese ? "European Portuguese" : "British English"). \
                Keep every number exactly as written, in digits. Add nothing: no advice, no new facts, no greeting.
                """)
            return try? await s.respond(to: text).content
        }
        let limit = Task { try? await Task.sleep(for: .seconds(5)); work.cancel() }
        defer { limit.cancel() }
        guard let out = await work.value?.trimmingCharacters(in: .whitespacesAndNewlines), NumberGuard.allows(out, facts: text) else { return facts }
        return [out]
    }
}
