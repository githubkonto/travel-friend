import Foundation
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

@Suite struct FoodTests {
    private func food(_ id: Int64, ahead: Double = 5_000, offset: Double = 200, score: Double = 0.2, opening: Opening = .open(until: nil),
                      time: TimeInterval = 240, lat: Double = 58) -> PlaceCandidate {
        PlaceCandidate(place: place(id, lat, 15, score: score, category: .food, kind: "restaurant"), distanceAhead: ahead, offset: offset,
                       timeAhead: time, detour: 60, opening: opening)
    }

    @Test func openAndCloseToTheRoadMakesAnOrdinaryPlaceGoodEnough() {
        var s = SuggestionScheduler()
        #expect(s.update(now: 0, timeToTurn: nil, candidates: [food(1, opening: .unknown)]) == nil)
        #expect(s.update(now: 1, timeToTurn: nil, candidates: [food(2)])?.id == 2)
        #expect(SuggestionRanker().top(5, of: [food(1, opening: .unknown), food(3, score: 0.35, opening: .unknown)]).map(\.id) == [3])
    }

    @Test func closedIsNeverSuggested() {
        var s = SuggestionScheduler()
        #expect(s.update(now: 0, timeToTurn: nil, candidates: [food(1, score: 0.9, opening: .closed)]) == nil)
        #expect(SuggestionRanker().top(5, of: [food(1, score: 0.9, opening: .closed)]).isEmpty)
    }

    @Test func foodIsNotWorthALongDetour() {
        var s = SuggestionScheduler(), far = food(1)
        far.detour = 420
        #expect(s.update(now: 0, timeToTurn: nil, candidates: [far]) == nil)
        #expect(s.update(now: 1, timeToTurn: nil, candidates: [candidate(2, detour: 420)])?.id == 2)
    }

    @Test func openingHoursDoNotChangeSights() {
        let sight = candidate(1, score: 0.5)
        #expect(SuggestionRanker().merit(of: sight) == 0.5)
    }

    @Test func oneFoodSuggestionPerStretch() {
        var s = SuggestionScheduler()
        #expect(s.update(now: 0, timeToTurn: nil, candidates: [food(1)])?.id == 1)
        s.resolve(now: 1)
        // 11 km further north, then 22 km.
        #expect(s.update(now: 500, timeToTurn: nil, candidates: [food(2, lat: 58.1)]) == nil)
        #expect(s.update(now: 501, timeToTurn: nil, candidates: [food(2, lat: 58.1), candidate(9)])?.id == 9, "sights are not held back")
        s.resolve(now: 502)
        #expect(s.update(now: 900, timeToTurn: nil, candidates: [food(3, lat: 58.2)])?.id == 3)
    }

    @Test func waitsForSomethingClearlyBetter() {
        let ranker = SuggestionRanker()
        let near = food(1, ahead: 5_000), better = food(2, ahead: 15_000, score: 0.35), far = food(3, ahead: 25_000, score: 0.5)
        #expect(ranker.withoutOutshoneFood([near, better]).map(\.id) == [2])
        #expect(ranker.withoutOutshoneFood([near, far]).map(\.id) == [1, 3])
        #expect(ranker.withoutOutshoneFood([near, food(4, ahead: 9_000, score: 0.22)]).count == 2, "about as good is not worth waiting for")
        #expect(ranker.withoutOutshoneFood([near, food(5, ahead: 9_000, score: 0.6, opening: .closed)]).map(\.id).contains(1))
    }

    @Test func aTownDoesNotFillTheList() {
        let town = (1...10).map { food(Int64($0), ahead: 20_000 + Double($0) * 100, score: 0.3) }
        #expect(SuggestionRanker().top(12, of: town + [food(20, ahead: 40_000)]).count == 2)
    }

    @Test func searchReadsHoursAndLeavesFastFoodOut() throws {
        var open = place(1, 58.2, 15, score: 0.1, category: .food), closed = open, fast = open
        open.openingHours = "24/7"
        closed.id = 2; closed.openingHours = "Mo-Su off"
        fast.id = 3; fast.isFastFood = true
        let store = try makeStore([open, closed, fast])
        let search = CorridorSearch(store: store)
        let found = try search.candidates(along: northRoute(), minimumScore: 0.4)
        #expect(found.map(\.id) == [1, 2])
        #expect(found.map(\.opening) == [.always, .closed])
        #expect(try search.candidates(along: northRoute(), fastFood: true).count == 3)
    }
}
