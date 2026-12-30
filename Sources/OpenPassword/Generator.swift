import Foundation

/// Password generator modelled after the 1Password generator options.
/// Runs in the Swift backend with the system CSPRNG for every approach.
enum OnePasswordGenerator {
    private static let lettersLower = Array("abcdefghijklmnopqrstuvwxyz")
    private static let lettersUpper = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    private static let digitChars = Array("0123456789")
    private static let symbolChars = Array("!@#$%^&*()-_=+[]{};:,.?/")
    private static let smallSymbols = Array("!@#$%^&*")
    private static let consonants = Array("bcdfghjklmnprstvwz")
    private static let vowels = Array("aeiou")
    private static let ambiguous = Set(Array("Il1O0o|`'\";:,.{}[]()/\\"))

    private static let fallbackWords = [
        "acorn", "amber", "anchor", "apple", "april", "arrow", "aspen", "atlas", "autumn", "bamboo",
        "beacon", "berry", "bison", "blossom", "breeze", "bridge", "brook", "cabin", "cactus", "canyon",
    ]

    private static let words: [String] = {
        let names = ["wordlist", "eff_large_wordlist"]
        let subdirectories: [String?] = ["Web/assets", "assets", "Web", nil]
        for name in names {
            for subdirectory in subdirectories {
                if let url = Bundle.module.url(forResource: name, withExtension: "txt", subdirectory: subdirectory),
                   let text = try? String(contentsOf: url, encoding: .utf8) {
                    let parsed = text.split(whereSeparator: { $0.isNewline }).map { line -> String in
                        let pieces = line.split(whereSeparator: { $0 == "\t" || $0 == " " })
                        return String(pieces.last ?? "").trimmingCharacters(in: .whitespaces).lowercased()
                    }.filter { $0.count >= 2 }
                    if parsed.count > 1000 { return parsed }
                }
            }
        }
        return fallbackWords
    }()

    static func generate(options: [String: Any]) -> [String: Any] {
        let mode = (options["mode"] as? String ?? "random").lowercased()
        switch mode {
        case "memorable":
            return generateMemorable(options: options)
        case "pin":
            return generatePIN(options: options)
        case "rules":
            return generateRules(options: options)
        default:
            return generateRandom(options: options)
        }
    }

    private static func pick<T>(_ array: [T], using rng: inout SystemRandomNumberGenerator) -> T {
        array[Int.random(in: 0..<array.count, using: &rng)]
    }

    private static func filtered(_ characters: [Character], avoidAmbiguous: Bool) -> [Character] {
        guard avoidAmbiguous else { return characters }
        let result = characters.filter { !ambiguous.contains($0) }
        return result.isEmpty ? characters : result
    }

    private static func generateRandom(options: [String: Any]) -> [String: Any] {
        var rng = SystemRandomNumberGenerator()
        let length = min(128, max(8, intValue(options["length"], fallback: 20)))
        let numbers = boolValue(options["numbers"], fallback: true)
        let symbols = boolValue(options["symbols"], fallback: true)
        let avoidAmbiguous = boolValue(options["avoidAmbiguous"], fallback: false)

        let lower = filtered(lettersLower, avoidAmbiguous: avoidAmbiguous)
        let upper = filtered(lettersUpper, avoidAmbiguous: avoidAmbiguous)
        let digits = filtered(digitChars, avoidAmbiguous: avoidAmbiguous)
        let marks = filtered(symbolChars, avoidAmbiguous: avoidAmbiguous)

        var pools: [[Character]] = [lower + upper]
        if numbers { pools.append(digits) }
        if symbols { pools.append(marks) }

        var characters: [Character] = []
        // Guarantee at least one lowercase, one uppercase, and one from every enabled class.
        characters.append(pick(lower, using: &rng))
        characters.append(pick(upper, using: &rng))
        if numbers { characters.append(pick(digits, using: &rng)) }
        if symbols { characters.append(pick(marks, using: &rng)) }

        let alphabet = pools.flatMap { $0 }
        while characters.count < length {
            characters.append(pick(alphabet, using: &rng))
        }
        characters.shuffle(using: &rng)
        let value = String(characters.prefix(length))
        let bits = Double(length) * log2(Double(alphabet.count))
        return result(value: value, bits: bits, units: "\(length) characters")
    }

    /// Site or service password rules: required character classes, length, and no ambiguous glyphs.
    private static func generateRules(options: [String: Any]) -> [String: Any] {
        var rng = SystemRandomNumberGenerator()
        let length = min(128, max(8, intValue(options["rulesLength"], fallback: 20)))
        let upperOn = boolValue(options["upper"], fallback: true)
        let lowerOn = boolValue(options["lower"], fallback: true)
        let digitsOn = boolValue(options["digits"], fallback: true)
        let symbolsOn = boolValue(options["symbols"], fallback: true)
        let avoidAmbiguous = boolValue(options["avoidAmbiguous"], fallback: false)

        let upper = filtered(lettersUpper, avoidAmbiguous: avoidAmbiguous)
        let lower = filtered(lettersLower, avoidAmbiguous: avoidAmbiguous)
        let digits = filtered(digitChars, avoidAmbiguous: avoidAmbiguous)
        let marks = filtered(symbolChars, avoidAmbiguous: avoidAmbiguous)

        var pools: [[Character]] = []
        if lowerOn { pools.append(lower) }
        if upperOn { pools.append(upper) }
        if digitsOn { pools.append(digits) }
        if symbolsOn { pools.append(marks) }
        if pools.isEmpty { pools = [lower] }

        let alphabet = pools.flatMap { $0 }
        var characters: [Character] = pools.map { pick($0, using: &rng) }
        while characters.count < length {
            characters.append(pick(alphabet, using: &rng))
        }
        characters.shuffle(using: &rng)
        let value = String(characters.prefix(length))
        let bits = Double(length) * log2(Double(alphabet.count))
        return result(value: value, bits: bits, units: "\(length) characters · rules")
    }

    private static func generateMemorable(options: [String: Any]) -> [String: Any] {
        var rng = SystemRandomNumberGenerator()
        let wordCount = min(12, max(3, intValue(options["words"], fallback: 4)))
        let separator = (options["separator"] as? String ?? "hyphen").lowercased()
        let capitalize = boolValue(options["capitalize"], fallback: false)
        let fullWords = boolValue(options["fullWords"], fallback: true)
        let list = words

        var units: [String] = []
        for _ in 0..<wordCount {
            var unit: String
            if fullWords {
                unit = pick(list, using: &rng)
            } else {
                // Three-letter mode: consonant-vowel-consonant syllables.
                unit = String(pick(consonants, using: &rng)) + String(pick(vowels, using: &rng)) + String(pick(consonants, using: &rng))
            }
            if capitalize && !unit.isEmpty {
                unit = unit.prefix(1).uppercased() + unit.dropFirst()
            }
            units.append(unit)
        }

        var gapEntropy = 0.0
        let joined: String
        switch separator {
        case "space":
            joined = units.joined(separator: " ")
        case "period":
            joined = units.joined(separator: ".")
        case "comma":
            joined = units.joined(separator: ",")
        case "underscore":
            joined = units.joined(separator: "_")
        case "digits":
            var parts: [String] = []
            for (index, unit) in units.enumerated() {
                parts.append(unit)
                if index < units.count - 1 {
                    parts.append(String(Int.random(in: 10...99, using: &rng)))
                }
            }
            joined = parts.joined()
            gapEntropy = Double(wordCount - 1) * log2(90.0)
        case "digitsSymbols":
            var parts: [String] = []
            for (index, unit) in units.enumerated() {
                parts.append(unit)
                if index < units.count - 1 {
                    let digit = String(pick(digitChars, using: &rng))
                    let symbol = String(pick(smallSymbols, using: &rng))
                    parts.append(Int.random(in: 0...1, using: &rng) == 0 ? digit + symbol : symbol + digit)
                }
            }
            joined = parts.joined()
            gapEntropy = Double(wordCount - 1) * log2(160.0)
        default:
            joined = units.joined(separator: "-")
        }

        let unitBits = fullWords ? log2(Double(list.count)) : log2(pow(20.0, 1.0) * 5.0 * 20.0)
        let bits = Double(wordCount) * unitBits + gapEntropy
        return result(value: joined, bits: bits, units: "\(wordCount) words")
    }

    private static func generatePIN(options: [String: Any]) -> [String: Any] {
        var rng = SystemRandomNumberGenerator()
        let length = min(12, max(3, intValue(options["pinLength"], fallback: 6)))
        let value = String((0..<length).map { _ in pick(digitChars, using: &rng) })
        let bits = Double(length) * log2(10.0)
        return result(value: value, bits: bits, units: "\(length) digits")
    }

    private static func intValue(_ raw: Any?, fallback: Int) -> Int {
        if let value = raw as? Int { return value }
        if let value = raw as? Double { return Int(value) }
        if let value = raw as? NSNumber { return value.intValue }
        if let value = raw as? String, let parsed = Int(value) { return parsed }
        return fallback
    }

    private static func boolValue(_ raw: Any?, fallback: Bool) -> Bool {
        if let value = raw as? Bool { return value }
        if let value = raw as? NSNumber { return value.boolValue }
        return fallback
    }

    private static func result(value: String, bits: Double, units: String) -> [String: Any] {
        let strength = strengthInfo(bits: bits)
        return [
            "value": value,
            "bits": (bits * 10).rounded() / 10,
            "units": units,
            "strengthLabel": strength.label,
            "strengthPercent": strength.percent,
            "strengthColor": strength.hex,
        ]
    }

    private static func strengthInfo(bits: Double) -> (label: String, percent: Double, hex: String) {
        let label: String
        let hex: String
        switch bits {
        case ..<28:
            label = "Terrible"; hex = "#f17471"
        case ..<40:
            label = "Weak"; hex = "#f28d6b"
        case ..<54:
            label = "Fair"; hex = "#f2cf76"
        case ..<68:
            label = "Good"; hex = "#c7df76"
        case ..<82:
            label = "Very good"; hex = "#96e3a6"
        case ..<95:
            label = "Excellent"; hex = "#6bd586"
        default:
            label = "Fantastic"; hex = "#49c970"
        }
        let percent = max(4, min(100, (bits / 120.0) * 100.0))
        return (label, percent, hex)
    }
}
