import Foundation

/// Cleans road names from the routing service so they match what is on Swedish signs.
public enum RoadText {
    /// Minor county roads ("Z 605.02") and ramp numbers ("E 4.25") are never signposted. E is also the letter of
    /// Östergötland, so "E 919" is a county road: the only three-digit European road in Sweden is E265.
    private static let unsigned = #"(?:\bE (?:\d{1,2}\.\d+|(?!265\b)\d{3,}(?:\.\d+)?)|\b(?!E )[A-ZÅÄÖ]{1,2} \d+(?:\.\d+)?)"#

    public static func isSigned(_ code: String) -> Bool {
        code.range(of: "^\(unsigned)$", options: .regularExpression) == nil
    }

    /// "35" -> "Väg 35", "E 4" -> "E4".
    public static func code(_ code: String) -> String? {
        let code = clean(code)
        guard !code.isEmpty, isSigned(code) else { return nil }
        if code.allSatisfy(\.isNumber) { return "Väg \(code)" }
        return code.replacingOccurrences(of: #"^E (\d+)"#, with: "E$1", options: .regularExpression)
    }

    /// The best short name for a road: its number when signposted, otherwise its name.
    public static func road(names: [String], codes: [String]) -> String {
        codes.lazy.compactMap(code).first ?? names.lazy.map(clean).first { !$0.isEmpty } ?? ""
    }

    /// The roads that describe a route option: "E 919, 50, Vadstenavägen" -> "Väg 50, Vadstenavägen".
    public static func route(_ roads: String) -> String {
        roads.split(separator: ",").map { clean(String($0)) }.compactMap { road in
            let isCode = road.range(of: #"^(?:[A-ZÅÄÖ]{1,2} )?\d+(?:\.\d+)?$"#, options: .regularExpression) != nil
            return isCode ? code(road) : road
        }
        .filter { !$0.isEmpty }.joined(separator: ", ")
    }

    public static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "|", with: "")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// Removes unsigned road numbers from an instruction that will be read aloud.
    public static func spoken(_ text: String) -> String {
        var result = clean(text)
        for (pattern, replacement) in [
            (#"(?<=\S)/"# + unsigned, ""), (unsigned + "/", ""),
            // A sentence that only named an unsigned road has nothing left to say.
            (#"\s*Fortsätt på "# + unsigned + #"(?= i |\.)[^.]*\."#, ""),
            (#" (?:in på|på|mot) "# + unsigned, ""), (unsigned, ""),
            (#"\s+([.,])"#, "$1"),
        ] { result = result.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression) }
        return clean(result)
    }
}
