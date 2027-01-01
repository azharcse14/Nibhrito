import Foundation

/// Bangla needs care in Swift: a vowel sign belongs to the letter before it, so "রাতে" neither
/// ends with "ে" nor contains "রাত". Everything here therefore works on Unicode scalars.
enum BanglaText {
    /// Lower-cased words in one Unicode form, without punctuation or invisible joiners.
    static func words(_ text: String) -> [String] {
        var result = [String.UnicodeScalarView()]
        for scalar in text.precomposedStringWithCanonicalMapping.lowercased().unicodeScalars {
            switch scalar.properties.generalCategory {
            case .nonspacingMark, .spacingMark, .decimalNumber, .otherLetter, .lowercaseLetter, .uppercaseLetter, .modifierLetter:
                result[result.count - 1].append(scalar)
            default:
                if ["\u{200C}", "\u{200D}", "'", "’"].contains(scalar) { continue }
                if !result[result.count - 1].isEmpty { result.append(.init()) }
            }
        }
        return result.filter { !$0.isEmpty }.map(String.init)
    }

    /// The word and every form left after removing up to two endings. Which ending is the real one
    /// is often unclear (রাতে is রাত + ে, not রা + তে), so two words match if any forms are equal.
    static func stems(_ word: String) -> Set<String> {
        var all: Set = [word], latest: Set = [word]
        for _ in 0..<2 {
            latest = Set(latest.flatMap { form -> [String] in
                let scalars = Array(form.unicodeScalars)
                return endings.compactMap { ending -> String? in
                    guard scalars.count - ending.count >= 2, scalars.suffix(ending.count).elementsEqual(ending) else { return nil }
                    return String(String.UnicodeScalarView(scalars.dropLast(ending.count)))
                }
            })
            all.formUnion(latest)
        }
        return all
    }

    private static let endings: [[Unicode.Scalar]] = [
        "এর", "ের", "য়ের", "র", "কে", "তে", "য়", "ে", "টা", "টি", "টার", "টির", "টাকে", "টাতে",
        "গুলো", "গুলি", "গুলোর", "গুলোকে", "গুলোতে", "রা", "েরা", "দের", "ও", "ই",
    ].map { Array($0.precomposedStringWithCanonicalMapping.unicodeScalars) }
}
