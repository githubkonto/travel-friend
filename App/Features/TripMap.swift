import SwiftUI
import TravelCore

/// The map behind every screen, drawn by the chosen engine.
struct TripMap: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.engine) private var engine
    /// True once the user has moved the map by hand. Set it to false to go back to the car, or to the whole route.
    @Binding var isMoved: Bool
    var select: (PlaceCandidate) -> Void

    /// Room for the trip bar and the card above it, on a phone held upright. nil without a card.
    private var cardSpace: CGFloat? {
        if let notice = trip.road.notice {
            if case .ferry = notice { return 270 }
            guard let conditions = trip.road.conditions(for: notice) else { return 330 }
            return conditions.remarks.isEmpty ? 385 : 420
        }
        if let suggestion = trip.suggestion { return suggestion.place.category == .food || suggestion.opening.isOpen ? 355 : 330 }
        return trip.pause != nil ? 340 : trip.showsDetails ? 270 : nil
    }

    var body: some View {
        engine?.map(TripMapContent(
            places: trip.places, incidents: trip.road.overview.incidents.map(\.item).filter(\.isSerious),
            restAreas: trip.road.overview.restAreas.map(\.item), chargers: trip.road.overview.chargers.map(\.item),
            follows: trip.phase != .planning, cardSpace: cardSpace, overview: trip.phase == .driving ? trip.settings.tripOverview : .figures,
            isExploring: trip.phase == .exploring, isOffRoute: trip.isOffRoute), $isMoved, select)
    }
}
