import Foundation

enum PasswordGenerator {
    private static let lower = Array("abcdefghijklmnopqrstuvwxyz")
    private static let upper = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    private static let digits = Array("0123456789")
    private static let symbols = Array("!@#$%^&*()-_=+[]{};:,.?/")
    private static let ambiguous = Set(Array("Il1O0o|`'\";:,.{}[]()/\\"))

    static let words: [String] = [
        "acorn", "amber", "anchor", "apple", "april", "arrow", "aspen", "atlas", "autumn", "bamboo",
        "beacon", "berry", "bison", "blossom", "breeze", "bridge", "brook", "cabin", "cactus", "canyon",
        "cedar", "cipher", "clover", "cobalt", "comet", "copper", "coral", "cosmos", "cotton", "creek",
        "crimson", "crystal", "daisy", "delta", "desert", "dolphin", "dragon", "ember", "emerald", "falcon",
        "fathom", "fern", "fjord", "flint", "forest", "fossil", "frost", "galaxy", "garden", "garnet",
        "glacier", "glimmer", "granite", "harbor", "hazel", "heron", "hickory", "horizon", "indigo", "island",
        "ivory", "jasper", "jungle", "juniper", "kestrel", "lagoon", "lantern", "laurel", "legend", "lichen",
        "lilac", "linden", "lotus", "lunar", "maple", "marble", "meadow", "mesa", "meteor", "mirage",
        "moss", "mountain", "nectar", "nimbus", "noble", "north", "oasis", "ocean", "olive", "onyx",
        "opal", "orbit", "orchard", "osprey", "otter", "panther", "pebble", "pelican", "pepper", "pine",
        "planet", "plume", "polar", "pond", "prairie", "prism", "pulse", "quartz", "quill", "rain",
        "raven", "reef", "ridge", "river", "robin", "saffron", "sage", "sail", "salmon", "sapphire",
        "shadow", "shell", "sierra", "silver", "sky", "slate", "solar", "sparrow", "spruce", "star",
        "stone", "storm", "summit", "sunset", "surge", "swallow", "tango", "thistle", "thunder", "tiger",
        "timber", "topaz", "tower", "trail", "tulip", "tundra", "umber", "valley", "velvet", "venture",
        "vertex", "violet", "vista", "willow", "wind", "winter", "wolf", "wren", "zephyr", "zinnia",
    ]

    static func generate(
        length: Int = 20,
        upper: Bool = true,
        lower: Bool = true,
        digits: Bool = true,
        symbols: Bool = true,
        avoidAmbiguous: Bool = false
    ) -> String {
        var sets: [[Character]] = []
        if lower { sets.append(filtered(Self.lower, avoidAmbiguous)) }
        if upper { sets.append(filtered(Self.upper, avoidAmbiguous)) }
        if digits { sets.append(filtered(Self.digits, avoidAmbiguous)) }
        if symbols { sets.append(filtered(Self.symbols, avoidAmbiguous)) }
        if sets.isEmpty { sets = [Self.lower] }

        let size = max(length, sets.count)
        var characters: [Character] = []
        for set in sets {
            if let character = set.randomElement() {
                characters.append(character)
            }
        }
        let all = sets.flatMap { $0 }
        while characters.count < size {
            if let character = all.randomElement() {
                characters.append(character)
            }
        }
        characters.shuffle()
        return String(characters.prefix(size))
    }

    static func passphrase(words count: Int = 4, separator: String = "-", capitalize: Bool = true, addNumber: Bool = true) -> String {
        let picked = (0..<max(count, 3)).compactMap { _ in words.randomElement() }
        var pieces = picked.map { word in
            if capitalize {
                return word.prefix(1).uppercased() + word.dropFirst()
            }
            return word
        }
        if addNumber, let last = pieces.popLast() {
            pieces.append(last + String(Int.random(in: 10...99)))
        }
        return pieces.joined(separator: separator)
    }

    private static func filtered(_ set: [Character], _ avoidAmbiguous: Bool) -> [Character] {
        guard avoidAmbiguous else { return set }
        let result = set.filter { !ambiguous.contains($0) }
        return result.isEmpty ? set : result
    }

    static func randomToken(prefix: String = "ov") -> String {
        let bytes = VaultCrypto.randomBytes(24)
        let base64 = bytes.base64EncodedString()
            .replacingOccurrences(of: "+", with: "")
            .replacingOccurrences(of: "/", with: "")
            .replacingOccurrences(of: "=", with: "")
        return "\(prefix)_\(base64)"
    }
}
