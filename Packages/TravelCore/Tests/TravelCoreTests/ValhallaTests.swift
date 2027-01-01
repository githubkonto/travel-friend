import Foundation
import Testing
@testable import TravelCore

@Suite struct ValhallaTests {
    private func answer(_ name: String) throws -> [ValhallaRoute] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Answers"))
        return try ValhallaRoute.routes(from: Data(contentsOf: url))
    }

    @Test func ferriesAndUnknownLimits() throws {
        let route = try #require(try answer("vaxholm-varmdo").first)
        #expect(abs(route.path.length - route.distance) < route.distance * 0.01)
        #expect(route.legs.count == 1)
        #expect(route.path.speedLimits.count == route.path.coordinates.count - 1)
        #expect(Set(route.path.speedLimits) == [30, 50, 70, nil])

        #expect(route.path.ferries.count == 2)
        let first = try #require(route.path.ferries.first)
        #expect(abs(first.upperBound - first.lowerBound - 1_006) < 20)
        // Ferries have no speed limit, so the unknown ones say that the stretches are in the right place.
        #expect(route.path.ferries.allSatisfy { route.path.speedLimit(at: ($0.lowerBound + $0.upperBound) / 2) == nil })

        let ferry = try #require(route.legs[0].steps.first { $0.isFerry })
        #expect(ferry.names == ["Vaxholmsleden"])
        let before = route.legs[0].steps.flatMap(\.announcements).map(\.text)
        #expect(before.contains("Ta färjan Vaxholmsleden."))
    }

    @Test func stopsExitsAndSigns() throws {
        let route = try #require(try answer("linkoping-norrkoping").first)
        #expect(route.legs.map(\.roads) == ["Malmslättsvägen, E 4", "E 796, E 4"])
        #expect(route.legs.map { RoadText.route($0.roads) } == ["Malmslättsvägen, E4", "E4"])
        #expect(route.legs.allSatisfy { $0.steps.first?.maneuver == "depart" && $0.steps.last?.maneuver == "arrive" })
        #expect(route.path.speedLimits.count == route.path.coordinates.count - 1, "the legs share the point at the stop")
        #expect(route.path.ferries.isEmpty)
        #expect(abs(route.legs.flatMap(\.steps).reduce(0) { $0 + $1.duration } - route.duration) < 5)

        let steps = route.legs[0].steps
        let roundabout = try #require(steps.first { $0.maneuver == "rotary" })
        #expect(roundabout.roundaboutExit == 3)
        #expect(roundabout.exitNumber == nil)
        let ramps = steps.filter { $0.maneuver == "off ramp" }
        #expect(ramps.map(\.codes) == [["E 4"], []], "E 04 is the same road")
        #expect(ramps.map(\.exitNumber) == [nil, "115"])
        #expect(ramps.map(\.destinations) == [["Stockholm"], ["Söderköping", "Finspång", "Skärblacka", "Norsholm"]])
    }

    /// Every text in the answers, so that a new kind of mistake is found when answers are added.
    @Test(arguments: ["vaxholm-varmdo", "linkoping-norrkoping"])
    func announcementsAreGoodSwedish(name: String) throws {
        let texts = try answer(name).flatMap(\.legs).flatMap(\.steps).flatMap(\.announcements).map(\.text)
        #expect(texts.count > 30)
        for text in texts {
            for mistake in [#"\d(?:av|på)farten"#, #"(?:Därefter|meter),? [A-ZÅÄÖ]"#, #" on "#, #"Färja"#, #"\d\.\d"#, #"  "#, #"E 0\d"#,
                            #"E \d{3}"#, #" (?:på|mot|till|ta|att)[.,]"#, #",\."#] {
                #expect(text.range(of: mistake, options: .regularExpression) == nil, "\(text)")
            }
        }
    }

    @Test(arguments: [
        ("Kör mot sydöst  Vasagatan. Därefter, i 100 meter, Sväng höger för att ta påfarten mot Södermalm.",
         "Kör mot sydöst på Vasagatan. Därefter, om 100 meter, sväng höger för att ta påfarten mot Södermalm."),
        ("Kör mot sydöst  E 1064.", "Kör mot sydöst."),
        ("Ta E4, E20avfarten mot Mässan, Gullmarsplan.", "Ta avfarten till E4, E20 mot Mässan, Gullmarsplan."),
        ("Sväng höger för att ta E 4påfarten mot Norrköping.", "Sväng höger för att ta påfarten till E 4 mot Norrköping."),
        ("Om 400 meter, Ta E 1064avfarten.", "Om 400 meter, ta avfarten."),
        ("Ta Trafikplats Skövde Södraavfarten.", "Ta avfarten vid trafikplats Skövde Södra."),
        ("Ta Rödastensmotetavfarten mot Oslo, Hisingen.", "Ta avfarten vid Rödastensmotet mot Oslo, Hisingen."),
        ("Kör ut ur rondellen in på Kaplansgatan, 70.04.", "Kör ut ur rondellen in på Kaplansgatan."),
        ("Sväng höger. Därefter Du kommer att anlända till din destination.", "Sväng höger. Därefter är du framme."),
        ("Ta Beckershovavfarten mot Fiskeby, Centrum.", "Ta Beckershovavfarten mot Fiskeby, Centrum."),
        ("Ta avfart 73 mot Centrum, Gårda.", "Ta avfart 73 mot Centrum, Gårda."),
        ("Håll vänster för att stanna kvar på E 4, E 04.", "Håll vänster för att stanna kvar på E 4."),
        ("Om 200 meter, Håll vänster för att ta E 4.25.", "Om 200 meter, håll vänster."),
        ("Sväng vänster in på Litsvägen, Z 605.02.", "Sväng vänster in på Litsvägen."),
        ("Ta Vaxholmsleden, 274 Färja.", "Ta färjan Vaxholmsleden."),
        ("Sväng vänster. Därefter Ta Oxdjupsleden Färja.", "Sväng vänster. Därefter ta färjan Oxdjupsleden."),
        ("Om 700 meter, Kör in på Cpl Sågmon och ta den 3:e avfarten in på 52.",
         "Om 700 meter, kör in på cirkulationsplats Sågmon och ta den 3:e avfarten in på 52."),
        ("Fortsätt i 1.5 kilometer.", "Fortsätt i 1,5 kilometer."),
        ("Om 400 meter, Din destination kommer att vara till höger.", "Om 400 meter ligger målet till höger."),
        ("Sväng höger. Därefter Din destination kommer att vara till höger.", "Sväng höger. Därefter ligger målet till höger."),
    ])
    func spokenTexts(text: String, spoken: String) { #expect(ValhallaText.spoken(text) == spoken) }

    @Test func asksWithoutNamesOrTraffic() throws {
        let a = Coordinate(latitude: 59.33, longitude: 18.06), b = Coordinate(latitude: 58.41, longitude: 15.62)
        func body(_ request: URLRequest) throws -> [String: Any] {
            let data = try #require(request.httpBody)
            return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let request = try ValhallaRoute.request(from: a, to: [b], course: 359.7, alternatives: 2, key: "a&b")
        #expect(request.url?.absoluteString == "https://api-eu.stadiamaps.com/route/v1?api_key=a%26b")
        #expect(request.httpMethod == "POST")
        let one = try body(request)
        #expect(one["costing"] as? String == "auto")
        #expect(one["language"] as? String == "sv-SE")
        #expect(one["alternates"] as? Int == 2)
        let locations = try #require(one["locations"] as? [[String: Any]])
        #expect(locations.map { $0["heading"] as? Int } == [0, nil])
        #expect(Set(locations[1].keys) == ["lat", "lon", "type"])

        let two = try body(ValhallaRoute.request(from: a, to: [b, a], alternatives: 2, key: "k"))
        #expect(two["alternates"] == nil, "not possible with several stops")
        #expect((two["locations"] as? [[String: Any]])?.first?["heading"] == nil)
    }

    @Test(arguments: [
        (200, #"{"code":"NoRoute","message":"Impossible route between points"}"#, .noRoute),
        (400, #"{"code":"NoSegment"}"#, .noRoute),
        (400, #"{"error_code":442,"error":"No path could be found for input","status_code":400}"#, .noRoute),
        (400, #"{"code":"DistanceExceeded","message":"Path distance exceeds the max distance limit."}"#, .refused("DistanceExceeded")),
        (200, #"{"code":"Ok","routes":[]}"#, .noRoute),
        (429, "slow down", .tooManyRequests),
        (401, "{}", .badKey),
        (502, "<html>", .refused("HTTP 502")),
        (200, "<html>", .unreadable),
    ] as [(Int, String, ValhallaError)])
    func errors(status: Int, body: String, error: ValhallaError) {
        #expect(throws: error) { try ValhallaRoute.routes(from: Data(body.utf8), status: status) }
    }

    @Test func otherKindsOfLimits() throws {
        // Three points about 1.1 km apart, going north from 58°N 15°E.
        let json = #"""
            {"code":"Ok","routes":[{"distance":2224,"duration":100,"geometry":"_sdfnB_kgj\\_pR?_pR?","legs":[{"steps":[],
            "annotation":{"maxspeed":[{"speed":50,"unit":"mph"},{"none":true}]}}]}]}
            """#
        let line = try #require(decodePolyline(#"_sdfnB_kgj\_pR?_pR?"#))
        let path = try #require(try ValhallaRoute.routes(from: Data(json.utf8)).first?.path)
        #expect(path.coordinates == line)
        #expect(path.speedLimits == [80, nil])
    }

    @Test func damagedLines() {
        #expect(decodePolyline("")?.isEmpty == true)
        #expect(decodePolyline("_p~iF") == nil, "a latitude without a longitude")
        #expect(decodePolyline("_p~iF~ps|") == nil, "cut in the middle of a number")
        #expect(decodePolyline("å") == nil)
        // Google's own example, which has five decimals.
        #expect(decodePolyline("_p~iF~ps|U_ulLnnqC_mqNvxq`@") == [
            Coordinate(latitude: 3.85, longitude: -12.02), Coordinate(latitude: 4.07, longitude: -12.095), Coordinate(latitude: 4.3252, longitude: -12.6453)])
    }
}
