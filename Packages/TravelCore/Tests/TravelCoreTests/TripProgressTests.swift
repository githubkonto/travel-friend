import Foundation
import Testing
@testable import TravelCore

struct TripProgressTests {
    private func progress(_ traveled: Double, _ remaining: Double) -> TripProgress {
        var progress = TripProgress()
        progress.update(traveled: traveled, remaining: remaining)
        return progress
    }

    private func camera(_ start: Double) -> TripMark { TripMark(id: "c\(start)", kind: .camera, start: start) }

    @Test func drivenPartStaysAfterANewRoute() {
        var progress = progress(20_000, 30_000)
        progress.changeRoute()
        #expect(progress.driven == 20_000)
        progress.update(traveled: 0, remaining: 34_000)
        #expect(progress.driven == 20_000)
        progress.update(traveled: 4_000, remaining: 30_000)
        progress.changeRoute()
        progress.update(traveled: 1_000, remaining: 28_000)
        #expect(progress.driven == 25_000)
        #expect(progress.total == 53_000)
    }

    @Test func nothingToShowBeforeTheTripHasStarted() {
        #expect(TripProgress().offset(of: 0, length: 300) == 0)
        #expect(TripProgress().marks(stops: [("A", 10)], overview: RoadOverview()).isEmpty)
        #expect(TripProgress().place([], length: 300, size: 28).isEmpty)
    }

    @Test func marksAreCountedFromTheStartOfTheTripAndLeaveWhenPassed() {
        var progress = progress(20_000, 30_000)
        progress.changeRoute()
        progress.update(traveled: 5_000, remaining: 25_000)
        let marks = progress.marks(stops: [("Passerad", 4_000), ("Vadstena", 9_000)], overview: RoadOverview())
        #expect(marks.map(\.kind) == [.stop("Vadstena")])
        #expect(marks.first?.start == 29_000)
    }

    @Test func incidentStaysUntilItsEnd() {
        let work = RoadIncident(id: "1", kind: .roadwork, severity: 2, title: "Vägarbete", message: nil, road: nil, location: nil, start: .now, end: nil,
                                affectsOneDirection: false, line: [])
        var overview = RoadOverview()
        overview.incidents = [OnRoad(item: work, start: 8_000, end: 12_000, pass: 0)]
        #expect(progress(5_000, 20_000).marks(stops: [], overview: overview).first?.start == 8_000)
        #expect(progress(10_000, 15_000).marks(stops: [], overview: overview).first?.start == 10_000)
        #expect(progress(12_500, 12_500).marks(stops: [], overview: overview).isEmpty)
    }

    @Test func symbolsNeverCoverEachOtherOrTheCar() {
        let progress = progress(10_000, 90_000)
        let marks = stride(from: 11_000.0, to: 100_000, by: 2_500).map(camera)
        let placed = progress.place(marks, length: 400, size: 28)
        #expect(placed.count > 5)
        #expect(placed.first!.offset >= 40 + 28)
        #expect(zip(placed, placed.dropFirst()).allSatisfy { $1.offset - $0.offset >= 28 })
        #expect(placed.last!.offset <= 400)
    }

    @Test func stopIsKeptWhereItIsCrowded() {
        let marks = [camera(50_000), TripMark(id: "s", kind: .stop("Vadstena"), start: 51_000),
                     TripMark(id: "i", kind: .incident(.accident, isSerious: true), start: 52_000), camera(80_000)]
        let placed = progress(10_000, 90_000).place(marks, length: 400, size: 28)
        #expect(placed.map(\.mark.id) == ["s", "c80000.0"])
    }

    @Test func symbolJustAheadIsMovedClearOfTheCar() {
        let placed = progress(50_000, 50_000).place([camera(51_000)], length: 400, size: 28)
        #expect(placed.map(\.offset) == [228])
        #expect(placed.first?.mark.start == 51_000)
    }

    @Test func noSymbolBeyondTheGoal() {
        #expect(progress(98_000, 2_000).place([camera(99_000)], length: 400, size: 28).isEmpty)
    }
}
