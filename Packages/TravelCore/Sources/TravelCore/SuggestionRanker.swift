import Foundation

public struct SuggestionRanker: Sendable {
    public var config: SuggestionConfig
    public init(config: SuggestionConfig = .init()) { self.config = config }

    /// How attractive a stop is, before variety is considered.
    public func value(of candidate: PlaceCandidate) -> Double {
        candidate.place.score - config.detourWeight * min(1, candidate.detour / config.maximumDetour)
    }

    /// Picks the best places with some variety, and returns them in driving order.
    public func top(_ limit: Int, of candidates: [PlaceCandidate]) -> [PlaceCandidate] {
        var pool = candidates
            .filter { $0.detour <= config.maximumDetour && $0.place.score >= config.minimumListScore }
            .map { (candidate: $0, value: value(of: $0)) }
        var chosen: [PlaceCandidate] = []
        while chosen.count < limit,
              let index = pool.indices.max(by: { (pool[$0].value, pool[$1].candidate.id) < (pool[$1].value, pool[$0].candidate.id) }) {
            let pick = pool.remove(at: index).candidate
            chosen.append(pick)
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
