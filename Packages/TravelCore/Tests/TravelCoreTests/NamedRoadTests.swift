import Testing
@testable import TravelCore

@Suite struct NamedRoadTests {
    /// Meters east and north of 58°N 15°E.
    private func at(_ east: Double, _ north: Double) -> Coordinate {
        Coordinate(latitude: 58 + north / 111_195, longitude: 15 + east / (111_195 * 0.52992))
    }
    private func road(_ name: String, _ points: (Double, Double)...) -> NamedRoad { NamedRoad(name: name, line: points.map { at($0.0, $0.1) }) }

    @Test func takesTheRoadTheCarFollows() {
        let roads = [road("Väg 50", (0, -500), (0, 500)), road("Slottsgatan", (-500, 3), (500, 3))]
        #expect(nameOfRoad(at: at(6, 0), course: 2, among: roads) == "Väg 50")
        #expect(nameOfRoad(at: at(6, 0), course: 182, among: roads) == "Väg 50", "drawn the other way")
        #expect(nameOfRoad(at: at(6, 0), course: 92, among: roads) == "Slottsgatan")
        #expect(nameOfRoad(at: at(6, 0), course: 45, among: roads) == nil)
    }

    @Test func saysNothingWhenUnsure() {
        let roads = [road("E4", (0, -500), (0, 500)), road("Gamla vägen", (12, -500), (12, 500))]
        #expect(nameOfRoad(at: at(6, 0), course: 0, among: roads) == nil, "between two roads")
        #expect(nameOfRoad(at: at(0, 0), course: 0, among: roads) == "E4")
        #expect(nameOfRoad(at: at(-40, 0), course: 0, among: roads) == nil, "too far away")
        #expect(nameOfRoad(at: at(0, 0), course: -1, among: roads) == nil, "unknown course")
        #expect(nameOfRoad(at: at(0, 0), course: 0, among: []) == nil)
    }

    @Test func partsOfTheSameRoadAreOne() {
        let roads = [road("E4", (0, -500), (0, 10)), road("E4", (5, -10), (5, 500))]
        #expect(nameOfRoad(at: at(2, 0), course: 0, among: roads) == "E4")
    }
}
