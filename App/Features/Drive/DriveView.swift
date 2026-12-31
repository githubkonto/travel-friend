import SwiftUI
import TravelCore

/// Guidance or free driving, with at most one suggestion at a time.
struct DriveView: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.colorScheme) private var scheme
    @State private var showsPlaces = false
    @State private var asksPassenger = false
    @Binding var mapIsMoved: Bool
    var select: (PlaceCandidate) -> Void

    var body: some View {
        Group {
            if height == .compact {
                HStack(alignment: .top, spacing: Theme.spacing) {
                    VStack { top; overview; center; bar }.frame(maxWidth: 380)
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing) { HStack(alignment: .top) { speed; buttons }; Spacer(); card }.frame(maxWidth: 380)
                }
            } else {
                VStack(spacing: Theme.spacing) {
                    top
                    HStack(alignment: .top) { speed; Spacer(); buttons }
                    overview
                    center
                    card
                    bar
                }
            }
        }
        .padding(.horizontal, Theme.spacing)
        .padding(.vertical, 6)
        .animation(.snappy(duration: 0.35), value: trip.suggestion?.id)
        .animation(.snappy(duration: 0.35), value: trip.road.notice?.key)
        .animation(.snappy(duration: 0.3), value: trip.settings.tripOverview)
        .animation(.snappy(duration: 0.25), value: trip.road.speedCamera?.isTooFast)
        .animation(.snappy(duration: 0.3), value: trip.road.border)
        .animation(.snappy(duration: 0.3), value: trip.showsDetails)
        .animation(.snappy(duration: 0.35), value: trip.pause?.area.id)
        .sheet(isPresented: $showsPlaces) { UpcomingPlacesView(select: { showsPlaces = false; select($0) }) }
        .confirmationDialog("Listan är till för passagerare", isPresented: $asksPassenger, titleVisibility: .visible) {
            Button("Jag är passagerare") { trip.isPassenger = true; showsPlaces = true }
            Button("Avbryt", role: .cancel) {}
        }
    }

    @ViewBuilder private var top: some View {
        if trip.phase == .exploring {
            HStack(spacing: 14) {
                Image(systemName: "binoculars.fill").font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Upptäck").font(.system(size: 26, weight: .bold))
                    Text(trip.vehicle?.roadName ?? String(localized: "Letar efter platser framåt")).font(.system(size: 18)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                }
                Spacer()
            }
            .foregroundStyle(.white)
            .padding(16)
            .background(Theme.banner, in: .rect(cornerRadius: Theme.corner, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
        } else if trip.isOffRoute {
            HStack(spacing: 14) {
                Image(systemName: "wifi.slash").font(.system(size: 28, weight: .bold)).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Utanför rutten").font(.system(size: 26, weight: .bold))
                    Text("Ny väg visas så snart det finns uppkoppling").font(.system(size: 18)).foregroundStyle(.white.opacity(0.8))
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(16)
            .background(Theme.banner, in: .rect(cornerRadius: Theme.corner, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
            .accessibilityElement(children: .combine)
        } else if let guidance = trip.guidance, let next = guidance.upcoming(1).first {
            ManeuverBanner(next: next, timeline: guidance.upcoming(trip.settings.upcomingTurns))
                .onTapGesture { trip.settings.upcomingTurns = trip.settings.upcomingTurns == 0 ? 3 : 0 }
                .accessibilityHint("Visar eller döljer kommande svängar")
        } else {
            HStack(spacing: 12) { ProgressView().tint(.white); Text("Förbereder vägledningen").font(.headline); Spacer() }
                .foregroundStyle(.white)
                .padding(18)
                .background(Theme.banner, in: .rect(cornerRadius: Theme.corner, style: .continuous))
        }
    }

    private var speed: some View {
        VStack(alignment: .leading, spacing: 10) {
            speedPanel
            if let warning = trip.road.speedCamera {
                SpeedCameraPill(warning: warning).transition(.scale(scale: 0.9).combined(with: .opacity))
            } else if let border = trip.road.border {
                BorderSign(crossing: border).transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
    }

    @ViewBuilder private var speedPanel: some View {
        if let vehicle = trip.vehicle {
            let current = Int((vehicle.speed * 3.6).rounded())
            HStack(spacing: 10) {
                VStack(spacing: -2) {
                    Text(verbatim: "\(current)").font(.system(size: 28, weight: .bold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(vehicle.speedLimit.map { current > $0 + trip.road.config.speedMargin } ?? false ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                    Text("km/h").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.muted)
                }
                .frame(minWidth: 52)
                if let limit = vehicle.speedLimit {
                    SpeedLimitSign(limit: limit, size: 46)
                }
                if let weather = trip.road.weather { RoadTemperatureView(nearby: weather, config: trip.road.config) }
            }
            .padding(8)
            .background(Theme.surface(scheme), in: .rect(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 8, y: 2)
        }
    }

    @ViewBuilder private var center: some View {
        if mapIsMoved { MapResetButton("Centrera", symbol: "location.north.fill") { mapIsMoved = false } }
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            RoundButton(symbol: "list.star", label: "Framåt längs vägen") {
                if trip.mayReadDetails { showsPlaces = true } else { asksPassenger = true }
            }
            RoundButton(symbol: trip.settings.voice ? "speaker.wave.2.fill" : "speaker.slash.fill", label: "Röst av eller på") {
                trip.settings.voice.toggle()
            }
        }
    }

    @ViewBuilder private var card: some View {
        // On a turned phone there is no room for a picture below the warning for a speed camera.
        if let notice = trip.road.notice, notice.isUrgent || height != .compact || trip.road.speedCamera == nil {
            RoadNoticeCard(notice: notice, position: trip.road.position, pace: trip.road.pace, conditions: trip.road.conditions(for: notice)) { trip.road.dismissNotice() }
                .id(notice.key)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if let suggestion = trip.suggestion {
            SuggestionCard(candidate: suggestion, acceptTitle: trip.phase == .exploring ? "Kör hit" : "Lägg till stopp",
                           accept: { Task { await trip.acceptSuggestion() } }, dismiss: { trip.dismissSuggestion() }) {
                PlacePicture(place: suggestion.place)
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if let pause = trip.pause {
            PauseCard(area: pause.area, position: trip.road.position, drivenFor: pause.drivenFor,
                      accept: { Task { await trip.acceptPause() } }, dismiss: { trip.dismissPause() })
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if trip.showsDetails, let arrival = trip.arrivalTime {
            Button { trip.hideDetails() } label: {
                TripDetails(progress: trip.progress, times: trip.times, arrival: arrival).padding(.horizontal, 10).padding(.vertical, 16).panel(scheme)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Stänger detaljerna")
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if trip.isLoading {
            HStack(spacing: 12) { ProgressView(); Text("Räknar ut vägen") }.font(.headline).padding(16).panel(scheme)
        } else if trip.problem == .noRoute {
            Label("Stoppet kunde inte läggas till", systemImage: "exclamationmark.triangle.fill")
                .font(.headline).padding(16).panel(scheme)
                .task { try? await Task.sleep(for: .seconds(5)); trip.problem = nil }
        }
    }

    /// Fills the room between what is above and below it, with the upright bar when it is chosen.
    private var overview: some View {
        HStack(spacing: 0) {
            if trip.settings.tripOverview == .bar, trip.guidance != nil {
                TripColumn(progress: trip.progress, marks: trip.marks).transition(.move(edge: .leading).combined(with: .opacity))
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }

    private var bar: some View {
        HStack(spacing: 10) {
            if let guidance = trip.guidance {
                let showsLine = trip.settings.tripOverview == .line
                TripBar(arrival: Date.now.addingTimeInterval(guidance.durationRemaining), timeLeft: guidance.durationRemaining,
                        distanceLeft: guidance.distanceRemaining, progress: showsLine ? trip.progress : nil, marks: showsLine ? trip.marks : [])
                    .contentShape(.rect(cornerRadius: Theme.corner, style: .continuous))
                    .gesture(LongPressGesture(minimumDuration: 0.4).exclusively(before: TapGesture()).onEnded { gesture in
                        if case .first = gesture { trip.showDetails() } else { trip.changeOverview() }
                    })
                    .sensoryFeedback(.impact, trigger: trip.showsDetails) { _, shows in shows }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Ändrar hur mycket av resan som visas")
                    .accessibilityAction { trip.changeOverview() }
                    .accessibilityAction(named: "Visa detaljer om resan") { trip.showDetails() }
            } else {
                Spacer()
            }
            RoundButton(symbol: "xmark", label: "Avsluta resan") { trip.endTrip() }
        }
    }
}

struct UpcomingPlacesView: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.dismiss) private var dismiss
    var select: (PlaceCandidate) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if trip.road.isAvailable {
                        RoadSection()
                        RoadsideSection()
                        Text("Platser").font(.title2.bold()).padding(.top, 8)
                    }
                    if trip.places.isEmpty {
                        ContentUnavailableView("Inget just nu", systemImage: "binoculars", description: Text("Nya platser dyker upp längre fram."))
                    }
                    ForEach(trip.places) { candidate in
                        Button { select(candidate) } label: { PlaceRow(candidate: candidate) }.buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .navigationTitle("Framåt längs vägen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Klar") { dismiss() } } }
        }
    }
}

struct PlaceRow: View {
    var candidate: PlaceCandidate
    var body: some View {
        HStack(spacing: 14) {
            PlacePicture(place: candidate.place).frame(width: 76, height: 76).clipShape(.rect(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(candidate.place.name).font(.headline).lineLimit(2)
                Text(PlaceKindStyle(candidate.place).title).font(.subheadline).foregroundStyle(Theme.muted)
                Text("\(TravelFormat.distance(candidate.distanceAhead)) fram").font(.subheadline.weight(.medium)).monospacedDigit()
                OpeningText(candidate: candidate).font(.subheadline).foregroundStyle(Theme.muted).monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}
