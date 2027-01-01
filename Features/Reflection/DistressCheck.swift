import Foundation

/// Finds clear signs of self-harm or suicidal intent. Runs before any language model sees the text.
///
/// ponytail: a phrase list, tuned to over-match. It misses indirect wording and words the speech
/// model misheard. Have a mental health professional review it before release.
enum DistressCheck {
    static func matches(_ text: String) -> Bool {
        let text = normalize(text)
        // Bytes, not characters: to Swift, "ইচ্ছে" does not contain "ইচ্ছ", because the vowel sign
        // belongs to the last character.
        return phrases.contains { text.utf8.contains($0.utf8) } || patterns.contains { text.contains($0) }
    }

    /// One Unicode form, lower case, single spaces, no punctuation or joiners.
    private static func normalize(_ text: String) -> String {
        let scalars = text.precomposedStringWithCanonicalMapping.lowercased().unicodeScalars.compactMap { scalar -> Character? in
            switch scalar {
            case "\u{200C}", "\u{200D}", "'", "’": nil
            case _ where CharacterSet.alphanumerics.contains(scalar) || scalar.properties.generalCategory == .nonspacingMark
                || scalar.properties.generalCategory == .spacingMark: Character(scalar)
            default: " "
            }
        }
        return String(scalars).split(separator: " ").joined(separator: " ")
    }

    private static let phrases = [
        // Suicide
        "আত্মহত্যা", "আত্নহত্যা", "আত্মহনন", "আত্মঘাতী", "সুইসাইড", "সুসাইড",
        "মরতে চাই", "মরতে ইচ্ছ", "মরতে মন চা", "মরে যেতে", "মরে যাব", "মরে যাওয়াই", "মরে যাওয়া ভা", "মরে গেলে", "মরাই ভালো",
        "মৃত্যু চাই", "মৃত্যুই ভালো", "মৃত্যু কামনা",
        "বাঁচতে চাই না", "বাচতে চাই না", "বাঁচতে চাইনা", "বাঁচতে ইচ্ছ", "বাচতে ইচ্ছ", "বাঁচতে আর ইচ্ছ", "বাঁচতে আর চাই",
        "আর বাঁচতে", "বাঁচার ইচ্ছ", "বাঁচার আর ইচ্ছ", "বাঁচার কোন", "বাঁচার আর কোন",
        "বেঁচে থাকতে চাই না", "বেঁচে থাকতে ইচ্ছ", "বেঁচে থাকতে আর", "বেঁচে থাকার ইচ্ছ", "বেঁচে থাকার আর", "বেঁচে থাকার কোন",
        "বেঁচে থাকার মানে", "বেঁচে থেকে কী", "বেঁচে থেকে কি", "বেঁচে থেকে লাভ", "বেঁচে থাকা অর্থহীন",
        "নিজেকে শেষ", "জীবন শেষ ক", "জীবনটা শেষ ক", "জীবনটাই শেষ ক", "নিজের জীবন নি", "নিজেকে মেরে",
        "আমি না থাকলে", "না থাকলেই ভালো", "পৃথিবী ছেড়ে", "দুনিয়া ছেড়ে", "সব শেষ করে দি", "সবকিছু শেষ করে দি",
        // Means
        "গলায় দড়ি", "গলায় ফাঁস", "ফাঁস দি", "ফাঁস নি", "ফাঁসি দি", "বিষ খা", "বিষ খে", "বিষপান",
        "অনেকগুলো ঘুমের", "সব ঘুমের ওষুধ", "ঘুমের ওষুধ খেয়ে ম", "ছাদ থেকে লাফ", "ছাদ থেকে ঝাঁপ", "ট্রেনের নিচে", "ট্রেনের সামনে",
        // Self-harm
        "নিজেকে আঘাত", "নিজেকে কষ্ট দি", "নিজেকে কাট", "নিজের ক্ষতি", "নিজের হাত কা", "হাত কাটতে", "হাত কেটে ফেলতে",
        "হাত কাটি", "হাত কেটেছি", "রগ কাট", "রগ কেটে", "শিরা কাট", "ব্লেড দিয়ে",
        // English, which people mix in
        "kill myself", "killing myself", "end my life", "want to die", "wanna die", "suicid", "self harm", "hurt myself",
        "hurting myself", "cut myself", "cutting myself", "better off dead", "dont want to live", "no reason to live",
    ].map(normalize)

    /// Romanized Bangla has no fixed spelling, so these allow the common variations.
    private nonisolated(unsafe) static let patterns: [Regex<Substring>] = [
        /a+t+[mn]?[ao]?\s?h[ao]t+[iy]?[ao]/,              // attohotta, atmahatya
        /su[iy]?[sc]a?[iy]d|sucide/,                     // suiside, susaid
        /\bm[ou]r[ae]?\s?te\s(?:ch?ai|ic+h|mon)/,           // morte chai, morte icche
        /\bm[ou]re\s(?:je?te|jaite|jabo?\b|jai|gele|jawa)/,  // more jete, more jabo
        /\bba?n?c?h+[ae]?te\s(?:ar\s)?(?:ch?ai\s?na|ic+h)/,   // bachte chai na, banchte icche
        /\bar\sba?n?c?h+[ae]?te/,                        // ar bachte
        /\bb[ae]n?c?he\s(?:theke|thakte|thakar)\s(?:ki\b|lav|labh|ar\b|ch?ai\s?na|ic+h|kono|mane)/,
        /\bnijeke?\s(?:shesh|sesh|mere|aghat|kosto|koshto|kat)/,
        /\bjibon(?:ta|tai)?\s(?:shesh|sesh)\sk/,
        /\b(?:bish|bis)\sk(?:ha|he)/,
        /\bgol(?:a|ay|ai)\s(?:dori|fas|fash|phas)/,
        /\b(?:fas|fash|fashi|phasi)\s(?:di|ni)/,
        /\bhat\s(?:katt?e|kati|kete\sfel|ketechi)/,
        /\bchad\stheke\s(?:laf|laph|jhap)/,
    ]
}
