import Foundation

/// A conservative check on the model's rewrite, including summaries. German
/// pronouns can be ambiguous, so prefer the transcript when the signals change.
enum AddressForm: Hashable {
    case informal, plural, formal

    private static let informalWords: Set<String> = [
        "du", "dich", "dir", "dein", "deins", "deine", "deinen", "deinem", "deiner", "deines"
    ]
    private static let pluralWords: Set<String> = [
        "euch", "euer", "eure", "euren", "eurem", "eurer", "eures", "euere", "eueren", "euerem", "euerer", "eueres"
    ]
    private static let formalWords: Set<String> = [
        "sie", "ihnen", "ihr", "ihre", "ihren", "ihrem", "ihrer", "ihres"
    ]

    private static func forms(in text: String) -> Set<Self> {
        var result: Set<Self> = []
        for word in text.split(whereSeparator: { !$0.isLetter }) {
            let lower = word.lowercased()
            if informalWords.contains(lower) {
                result.insert(.informal)
            } else if formalWords.contains(lower), word.first?.isUppercase == true {
                result.insert(.formal)
            } else if pluralWords.contains(lower) || word == "ihr" {
                result.insert(.plural)
            }
        }
        return result
    }

    static func checked(_ rewrite: String, original: String) -> String {
        let candidate = rewrite.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty, forms(in: candidate) == forms(in: original) else { return original }
        return candidate
    }
}
