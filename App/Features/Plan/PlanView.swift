import SwiftUI
import TravelCore

/// Route options and the best places along the way, before starting.
struct PlanView: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.colorScheme) private var scheme
    @State private var isSlow = false
    @Binding var mapIsMoved: Bool
    var select: (PlaceCandidate) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                RoundButton(symbol: "xmark", label: "Avbryt") { trip.cancelPlan() }
                Spacer()
                if mapIsMoved, !trip.routes.isEmpty {
                    MapResetButton("Visa hela rutten", symbol: "point.topleft.down.to.point.bottomright.curvepath.fill") { mapIsMoved = false }
                }
            }
            .padding(Theme.spacing)
            Spacer(minLength: 160)
            VStack(spacing: 0) {
                header.padding(16)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if trip.routes.count > 1 { routePicker }
                        if trip.road.isAvailable, !trip.routes.isEmpty { RoadSection().padding(.bottom, 6); RoadsideSection().padding(.bottom, 6) }
                        Text("Längs vägen").font(.title2.bold())
                        if trip.places.isEmpty, !trip.isLoading, !trip.routes.isEmpty {
                            Text("Vi hittade inga utvalda platser längs den här vägen.").foregroundStyle(Theme.muted)
                        }
                        ForEach(trip.places) { candidate in
                            PlaceCard(candidate: candidate, isAdded: trip.isAdded(candidate.place),
                                      toggle: { Task { await trip.toggleStop(candidate) } }) { PlacePicture(place: candidate.place) }
                                .onTapGesture { select(candidate) }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
                Group {
                    if trip.problem != nil, trip.routes.isEmpty {
                        PrimaryButton("Försök igen", symbol: "arrow.clockwise") { Task { await trip.retryPlan() } }
                    } else {
                        PrimaryButton("Starta", symbol: "location.north.fill") { trip.startTrip() }
                            .disabled(trip.isLoading || trip.routes.isEmpty)
                            .opacity(trip.isLoading || trip.routes.isEmpty ? 0.5 : 1)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .frame(maxHeight: 560)
            .background(Theme.surface(scheme).ignoresSafeArea(edges: .bottom))
            .clipShape(.rect(topLeadingRadius: 26, topTrailingRadius: 26, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 14)
        }
        .ignoresSafeArea(edges: .bottom)
        .task(id: trip.isLoading) {
            isSlow = false
            guard trip.isLoading else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { isSlow = true }
        }
    }

    @ViewBuilder private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(trip.destination?.name ?? "").font(.title2.bold()).lineLimit(1)
                if let problem = trip.problem {
                    Text(problem == .noPosition ? "Vi hittar inte din position. Kontrollera platstjänster." : "Vägen kunde inte räknas ut. Kontrollera uppkopplingen.")
                        .foregroundStyle(.red)
                } else if trip.isLoading, isSlow {
                    Text("Det tar längre tid än vanligt. Uppkopplingen kan vara dålig.").foregroundStyle(Theme.muted)
                } else if trip.stops.count > 1 {
                    Text("\(trip.stops.count - 1) stopp på vägen").foregroundStyle(Theme.muted)
                }
            }
            Spacer()
            if trip.isLoading {
                ProgressView()
            } else if let route = trip.routes.first(where: { $0.id == trip.selectedRoute }) {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(TravelFormat.duration(route.duration)).font(.title2.bold())
                    Text(TravelFormat.distance(route.distance)).foregroundStyle(Theme.muted)
                }
                .monospacedDigit()
            }
        }
    }

    private var routePicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(trip.routes) { route in
                    let selected = route.id == trip.selectedRoute
                    Button { Task { await trip.selectRoute(route.id) } } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(TravelFormat.duration(route.duration)).font(.headline)
                            Text(route.name).font(.subheadline).lineLimit(1)
                        }
                        .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                        .frame(maxWidth: 200, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(selected ? Theme.banner : Theme.subtle(scheme), in: .rect(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}
