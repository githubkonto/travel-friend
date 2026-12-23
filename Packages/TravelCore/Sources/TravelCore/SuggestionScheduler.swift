import Foundation

/// Decides when a live suggestion may be on screen. Pure state: the caller supplies the time.
public struct SuggestionScheduler: Sendable {
    public struct Active: Sendable, Equatable {
        public var candidate: PlaceCandidate
        public var shownAt: TimeInterval
    }

    public private(set) var active: Active?
    public private(set) var shownIDs: Set<Int64> = []
    private var lastEnded: TimeInterval?
    private let ranker: SuggestionRanker
    private var config: SuggestionConfig { ranker.config }

    public init(config: SuggestionConfig = .init()) { ranker = SuggestionRanker(config: config) }

    /// Call about once a second with a steadily increasing time.
    /// - Parameter timeToTurn: Seconds to the next turn, or nil when there is none.
    /// - Returns: The suggestion that should be visible now.
    @discardableResult
    public mutating func update(now: TimeInterval, timeToTurn: TimeInterval?, candidates: [PlaceCandidate]) -> PlaceCandidate? {
        if let current = active {
            let expired = now - current.shownAt >= config.displayDuration
            let turnIsClose = timeToTurn.map { $0 < config.turnMargin } ?? false
            guard expired || turnIsClose else { return current.candidate }
            end(now: now)
        }
        if let lastEnded, now - lastEnded < config.minimumInterval { return nil }
        // Leave room for the whole display time, so a card never has to vanish into a turn.
        if let timeToTurn, timeToTurn < config.turnMargin + config.displayDuration { return nil }

        let next = candidates
            .filter {
                $0.timeAhead >= config.latestNotice && $0.timeAhead <= config.earliestNotice
                    && $0.detour <= config.maximumLiveDetour && $0.place.score >= config.minimumLiveScore
                    && !shownIDs.contains($0.id)
            }
            .max { (ranker.value(of: $0), $1.id) < (ranker.value(of: $1), $0.id) }
        guard let next else { return nil }
        shownIDs.insert(next.id)
        active = Active(candidate: next, shownAt: now)
        return next
    }

    /// The driver answered, by adding the stop or tapping "Inte nu".
    public mutating func resolve(now: TimeInterval) {
        guard active != nil else { return }
        end(now: now)
    }

    /// Start of a new trip.
    public mutating func reset() {
        active = nil
        lastEnded = nil
        shownIDs = []
    }

    private mutating func end(now: TimeInterval) {
        active = nil
        lastEnded = now
    }
}
