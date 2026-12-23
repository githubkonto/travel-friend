import Testing
@testable import TravelCore

@Suite struct RoadTextTests {
    @Test(arguments: [("E 4", "E4"), ("35", "Väg 35"), ("E 4.25", nil), ("Z 605.02", nil), ("Z 795", nil), ("E 919", nil), ("E 919.01", nil), ("E 265", "E265"), ("E 20", "E20"), ("", nil)] as [(String, String?)])
    func codes(code: String, shown: String?) { #expect(RoadText.code(code) == shown) }

    @Test(arguments: [("E 4, 50", "E4, Väg 50"), ("E 919, Vadstenavägen", "Vadstenavägen"), ("E 4,,Z 605.02", "E4"), ("", "")])
    func routeNames(roads: String, shown: String) { #expect(RoadText.route(roads) == shown) }

    @Test func roadPrefersSignedNumberThenName() {
        #expect(RoadText.road(names: ["Litsvägen"], codes: ["Z 605.02"]) == "Litsvägen")
        #expect(RoadText.road(names: ["Essingeleden"], codes: ["E 4"]) == "E4")
        #expect(RoadText.road(names: [], codes: ["E 4.25"]) == "")
    }

    @Test(arguments: [
        ("Sväng höger mot |E4 S, E20 S.", "Sväng höger mot E4 S, E20 S."),
        ("Sväng vänster in på Litsvägen/Z 605.02.", "Sväng vänster in på Litsvägen."),
        ("Kör ut ur rondellen in på Litsvägen/Z 605.02. Fortsätt på  Z 605.02.", "Kör ut ur rondellen in på Litsvägen."),
        ("Sväng höger in på Z 795.", "Sväng höger."),
        ("Sväng höger in på E 919.", "Sväng höger."),
        ("Håll vänster för att ta E 4.", "Håll vänster för att ta E 4."),
        ("Ta avfart 113 in på 35 mot Linköping, Västervik.", "Ta avfart 113 in på 35 mot Linköping, Västervik."),
    ])
    func spokenTexts(text: String, spoken: String) { #expect(RoadText.spoken(text) == spoken) }
}
