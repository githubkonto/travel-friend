import Foundation

public struct SuggestionRanker: Sendable {
    public var config: SuggestionConfig
    public init(config: SuggestionConfig = .init()) { self.config = config }

    /// How attractive a stop is, before variety is considered.
    public func value(of candidate: PlaceCandidate) -> Double {
        merit(of: candidate) - config.detourWeight * min(1, candidate.detour / config.maximumDetour)
    }

    /// The score of the place, and for food also what matters at this moment.
    public func merit(of candidate: PlaceCandidate) -> Double {
        guard candidate.place.category == .food else { return candidate.place.score }
        return candidate.place.score + (candidate.opening.isOpen ? config.openBonus : 0)
            + config.roadsideBonus * max(0, 1 - candidate.offset / config.foodReach)
    }

    /// Good enough to suggest while driving, wherever it is.
    public func isWorthwhileLive(_ candidate: PlaceCandidate) -> Bool {
        candidate.detour <= (candidate.place.category == .food ? config.maximumFoodDetour : config.maximumLiveDetour)
            && isWorthwhile(candidate, minimum: config.minimumLiveScore)
    }

    /// Good enough to suggest, and neither closed nor probably closed on arrival.
    func isWorthwhile(_ candidate: PlaceCandidate, minimum: Double) -> Bool {
        candidate.opening != .closed && !candidate.isProbablyClosed && merit(of: candidate) >= minimum
    }

    /// Leaves out food places that are worse than one a little further ahead, since only one of them will be suggested.
    public func withoutOutshoneFood(_ candidates: [PlaceCandidate]) -> [PlaceCandidate] {
        let food = candidates.filter { $0.place.category == .food && isWorthwhileLive($0) }
            .map { (ahead: $0.distanceAhead, value: value(of: $0)) }
        return candidates.filter { candidate in
            guard candidate.place.category == .food else { return true }
            let value = value(of: candidate)
            return !food.contains { $0.ahead > candidate.distanceAhead && $0.ahead - candidate.distanceAhead < config.foodSpacing && $0.value > value + config.foodAdvantage }
        }
    }

    /// Picks the best places with some variety, and returns them in driving order.
    public func top(_ limit: Int, of candidates: [PlaceCandidate]) -> [PlaceCandidate] {
        var pool = candidates
            .filter { $0.detour <= config.maximumDetour && isWorthwhile($0, minimum: config.minimumListScore) }
            .map { (candidate: $0, value: value(of: $0)) }
        var chosen: [PlaceCandidate] = []
        while chosen.count < limit,
              let index = pool.indices.max(by: { (pool[$0].value, pool[$1].candidate.id) < (pool[$1].value, pool[$0].candidate.id) }) {
            let pick = pool.remove(at: index).candidate
            chosen.append(pick)
            if pick.place.category == .food {
                pool.removeAll { $0.candidate.place.category == .food && abs($0.candidate.distanceAhead - pick.distanceAhead) < config.foodListSpacing }
            }
            for i in pool.indices {
                let other = pool[i].candidate
                if other.place.kind == pick.place.kind { pool[i].value -= config.sameKindPenalty }
                if other.place.category == pick.place.category { pool[i].value -= config.sameCategoryPenalty }
                if abs(other.distanceAhead - pick.distanceAhead) < config.crowdingDistance { pool[i].value -= config.crowdingPenalty }
            }
        }
        return chosen.sorted { ($0.distanceAhead, $0.id) < ($1.distanceAhead, $1.id) }
    }
}
