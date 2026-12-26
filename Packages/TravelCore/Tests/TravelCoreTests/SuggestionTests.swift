import Testing
@testable import TravelCore

@Suite struct SuggestionTests {
    @Test func rankerPrefersVariety() {
        let castles = (1...4).map { candidate(Int64($0), ahead: Double($0) * 20_000, score: 0.8) }
        let view = candidate(9, ahead: 50_000, score: 0.65, category: .nature, kind: "viewpoint")
        let top = SuggestionRanker().top(3, of: castles + [view])
        #expect(top.contains { $0.id == 9 })
        #expect(top.map(\.distanceAhead) == top.map(\.distanceAhead).sorted())
    }

    @Test func rankerDropsLongDetours() {
        #expect(SuggestionRanker().top(3, of: [candidate(1, detour: 3_600)]).isEmpty)
    }

    @Test func listIsNotFilledWithWeakPlaces() {
        #expect(SuggestionRanker().top(5, of: [candidate(1, score: 0.39), candidate(2, score: 0.4)]).map(\.id) == [2])
    }

    @Test func showsOnlyInsideTheNoticeWindow() {
        var s = SuggestionScheduler()
        #expect(s.update(now: 0, timeToTurn: nil, candidates: [candidate(1, time: 170), candidate(2, time: 310)]) == nil)
        #expect(s.update(now: 1, timeToTurn: nil, candidates: [candidate(3, time: 240)])?.id == 3)
    }

    @Test func waitsWhenATurnIsNear() {
        var s = SuggestionScheduler()
        #expect(s.update(now: 0, timeToTurn: 39, candidates: [candidate(1)]) == nil)
        #expect(s.update(now: 1, timeToTurn: 40, candidates: [candidate(1)])?.id == 1)
        #expect(s.update(now: 5, timeToTurn: 19, candidates: [candidate(1)]) == nil)
    }

    @Test func expiresKeepsIntervalAndNeverRepeats() {
        var s = SuggestionScheduler()
        #expect(s.update(now: 0, timeToTurn: nil, candidates: [candidate(1)])?.id == 1)
        #expect(s.update(now: 19, timeToTurn: nil, candidates: [])?.id == 1)
        #expect(s.update(now: 20, timeToTurn: nil, candidates: [candidate(2)]) == nil)
        #expect(s.update(now: 199, timeToTurn: nil, candidates: [candidate(2)]) == nil)
        #expect(s.update(now: 200, timeToTurn: nil, candidates: [candidate(1)]) == nil)
        #expect(s.update(now: 201, timeToTurn: nil, candidates: [candidate(1), candidate(2)])?.id == 2)
    }

    @Test func placesPassedWithTheAppHiddenWaitUntilItIsSeen() {
        var s = SuggestionScheduler()
        for second in 0..<150 {
            #expect(s.update(now: Double(second), timeToTurn: nil, candidates: [candidate(1, time: 290 - Double(second))], isNoticed: false) == nil)
        }
        // Closer than new suggestions may be, but there is still time to decide.
        #expect(s.update(now: 150, timeToTurn: 10, candidates: [candidate(1, time: 140)]) == nil, "a turn comes first")
        #expect(s.update(now: 160, timeToTurn: nil, candidates: [candidate(2, time: 130), candidate(1, time: 130)])?.id == 1)
        #expect(s.update(now: 181, timeToTurn: nil, candidates: [candidate(1, time: 109)]) == nil)
        #expect(s.update(now: 400, timeToTurn: nil, candidates: [candidate(1, time: 200)]) == nil, "seen once is enough")
    }

    @Test func aHiddenPlaceThatIsTooCloseIsLeftOut() {
        var s = SuggestionScheduler()
        s.update(now: 0, timeToTurn: nil, candidates: [candidate(1, time: 200)], isNoticed: false)
        #expect(s.update(now: 120, timeToTurn: nil, candidates: [candidate(1, time: 80)]) == nil)
    }

    @Test func aCardOnScreenWhenTheAppIsHiddenComesBack() {
        var s = SuggestionScheduler()
        #expect(s.update(now: 0, timeToTurn: nil, candidates: [candidate(1, time: 290)])?.id == 1)
        #expect(s.update(now: 2, timeToTurn: nil, candidates: [candidate(1, time: 288)], isNoticed: false) == nil)
        #expect(s.update(now: 60, timeToTurn: nil, candidates: [candidate(1, time: 230)])?.id == 1)
        #expect(s.update(now: 79, timeToTurn: nil, candidates: [candidate(1, time: 211)])?.id == 1)
    }

    @Test func answeringClosesTheCardAndResetStartsOver() {
        var s = SuggestionScheduler()
        s.update(now: 0, timeToTurn: nil, candidates: [candidate(1)])
        s.resolve(now: 3)
        #expect(s.active == nil)
        #expect(s.update(now: 4, timeToTurn: nil, candidates: [candidate(2)]) == nil)
        s.reset()
        #expect(s.update(now: 5, timeToTurn: nil, candidates: [candidate(1)])?.id == 1)
    }

    @Test func longDetoursAreNotShownLive() {
        var s = SuggestionScheduler()
        #expect(s.update(now: 0, timeToTurn: nil, candidates: [candidate(1, detour: 960)]) == nil)
        #expect(s.update(now: 1, timeToTurn: nil, candidates: [candidate(1, detour: 960), candidate(2, detour: 500)])?.id == 2)
    }

    @Test func weakPlacesAreNotShownLive() {
        var s = SuggestionScheduler()
        #expect(s.update(now: 0, timeToTurn: nil, candidates: [candidate(1, score: 0.2)]) == nil)
    }
}
