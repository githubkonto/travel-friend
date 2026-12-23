import SwiftUI
import TravelCore

struct RootView: View {
    @Environment(TripModel.self) private var trip
    @State private var selected: PlaceCandidate?

    var body: some View {
        ZStack {
            TripMap(select: { selected = $0 }).ignoresSafeArea()
            switch trip.phase {
            case .home: HomeView()
            case .planning: PlanView(select: { selected = $0 })
            case .driving, .exploring: DriveView(select: { selected = $0 })
            case .arrived: ArrivedView()
            }
        }
        .animation(.snappy(duration: 0.3), value: trip.phase)
        .sheet(item: $selected) { PlaceDetailView(candidate: $0) }
        #if DEBUG
        .task { await openDemoScreen() }
        #endif
        .onChange(of: isDriving, initial: true) { UIApplication.shared.isIdleTimerDisabled = isDriving }
    }

    #if DEBUG
    /// `-screen plan|detail|drive|explore` opens a screen directly in demo mode, for screenshots.
    /// Add `-landscape YES` to turn the phone.
    private func openDemoScreen() async {
        guard trip.backend is DemoBackend, let screen = UserDefaults.standard.string(forKey: "screen") else { return }
        if UserDefaults.standard.bool(forKey: "landscape") {
            (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
        }
        let motala = Stop(name: "Motala", coordinate: Coordinate(latitude: 58.538, longitude: 15.036))
        switch screen {
        case "plan": await trip.plan(to: motala)
        case "drive": await trip.plan(to: motala); trip.startTrip()
        case "explore": trip.startExploring()
        case "detail":
            await trip.plan(to: motala)
            try? await Task.sleep(for: .seconds(2))
            selected = trip.places.first { $0.place.imageFile != nil }
        default: break
        }
    }
    #endif

    private var isDriving: Bool { trip.phase == .driving || trip.phase == .exploring }
}

struct ArrivedView: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack {
            Spacer()
            VStack(spacing: 14) {
                Image(systemName: "flag.checkered").font(.system(size: 40, weight: .bold)).foregroundStyle(Theme.accent)
                Text("Du är framme").font(.title.bold())
                if let name = trip.destination?.name { Text(name).font(.title3).foregroundStyle(.secondary) }
                PrimaryButton("Klar") { trip.endTrip() }
            }
            .padding(20)
            .panel(scheme)
        }
        .padding(Theme.spacing)
    }
}
