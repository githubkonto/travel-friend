import Foundation

/// Mends the Swedish of Valhalla, which joins words and sentences without looking at the result.
enum ValhallaText {
    /// "E 04" is another way of writing E4 in the map data, and "70.04" is a ramp at road 70.
    static func isOnSigns(_ code: String) -> Bool { code.range(of: #"^(?:E 0\d+|\d+\.\d+)$"#, options: .regularExpression) == nil }

    /// An announcement as it should be read aloud, without road numbers that are not on signs.
    static func spoken(_ text: String) -> String {
        let number = #"(?:E ?)?\d+(?:\.\d+)?"#, unsigned = RoadText.unsigned
        var result = text
        for (pattern, replacement) in [
            // "Kör mot sydöst  Vasagatan", "Kör norrut on Rindövägen"
            (#"(Kör (?:mot )?\p{L}+)(?:  | on )(?=\S)"#, "$1 på "),
            (#"\s+"#, " "),
            (#"[,/] ?(?:E 0\d+|\d+\.\d+)\b"#, ""),
            // "Ta E4, E20avfarten", "ta E 4påfarten", "Ta Trafikplats Skövde Södraavfarten"
            ("(\(number)(?:, \(number))*) ?(av|på)farten", "$2farten till $1"),
            (#"Ta Trafikplats ([^.,]+?) ?avfarten"#, "Ta avfarten vid trafikplats $1"),
            (#"Ta (\p{Lu}\p{L}*motet)avfarten"#, "Ta avfarten vid $1"),
            // "Ta Vaxholmsleden, 274 Färja"
            (#"Ta ([^.,]+)(?:, [^.,]+)* Färja\b"#, "Ta färjan $1"), (#"Ta Färja\b"#, "Ta färjan"),
            // What is left when an unsigned road goes away must still be a sentence.
            (", \(unsigned)", ""), ("\(unsigned), ", ""),
            (" (?:till|för att ta|för att stanna kvar på) \(unsigned)", ""),
            (#"\bCpl "#, "cirkulationsplats "),
            (#"(\d)\.(\d+)(?= (?:kilo)?meter)"#, "$1,$2"),
            ("Därefter, i (?=\\d)", "Därefter, om "),
            (#"(Därefter|meter),? Din destination kommer att vara till (höger|vänster)"#, "$1 ligger målet till $2"),
            (#"(Därefter|meter),? Du kommer att anlända till din destination"#, "$1 är du framme"),
        ] { result = result.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression) }
        // "Om 500 meter, Sväng vänster", "Därefter Håll höger"
        for word in ["Sväng", "Kör", "Håll", "Ta", "Fortsätt", "Gör", "Din", "Du"] {
            result = result.replacingOccurrences(of: #"(?<=Därefter |meter, )"# + word + #"\b"#, with: word.lowercased(), options: .regularExpression)
        }
        return RoadText.spoken(result)
    }
}
