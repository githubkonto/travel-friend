import Foundation

/// An address as someone has written it in their contacts.
public struct PostalAddress: Hashable, Sendable {
    /// May have several lines, such as "c/o" and a street.
    public var street: String
    public var postcode: String
    public var city: String
    /// Two letters. Empty when it is not known.
    public var countryCode: String

    public init(street: String, postcode: String, city: String, countryCode: String = "") {
        self.street = street; self.postcode = postcode; self.city = city; self.countryCode = countryCode
    }

    /// The line with the house number, or the first line when there is none.
    public var streetLine: String {
        let lines = street.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return lines.first { $0.contains(where: \.isNumber) } ?? lines.first ?? ""
    }

    /// For the address search.
    public var searchText: String {
        let town = [postcode, city].filter { !$0.isEmpty }.joined(separator: " ")
        return [streetLine, town].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// For people to read.
    public var shortText: String { [streetLine, city].filter { !$0.isEmpty }.joined(separator: ", ") }

    /// Whether an address found by a search is this one. Searches answer with something similar when they don't know the address,
    /// sometimes in another part of the country, so the house number and the town or postcode have to agree.
    public func isSame(street found: String, postcode foundPostcode: String?, towns: [String]) -> Bool {
        let mine = Self.words(streetLine), theirs = Self.words(found)
        // Mine may go on with a flat or a floor: "Storgatan 1 lgh 1102".
        guard theirs.contains(where: { $0.contains(where: \.isNumber) }), mine.starts(with: theirs) else { return false }
        // "Storgatan 1 B" is another house than "Storgatan 1".
        if mine.count > theirs.count, mine[theirs.count].count == 1, mine[theirs.count].allSatisfy(\.isLetter) { return false }
        let digits = postcode.filter(\.isNumber)
        if !digits.isEmpty, digits == foundPostcode?.filter(\.isNumber) { return true }
        let town = Self.words(city)
        return !town.isEmpty && towns.contains { Self.words($0) == town }
    }

    /// Lowercase words, with the letter of a house number on its own: "12B" and "12 b" are the same.
    private static func words(_ text: String) -> [String] {
        var spaced = ""
        for character in text.lowercased() {
            if character.isLetter, spaced.last?.isNumber == true { spaced.append(" ") }
            spaced.append(character.isLetter || character.isNumber ? character : " ")
        }
        return spaced.split(separator: " ").map(String.init)
    }
}
