import SwiftUI
import TravelCore

struct RootView: View {
    @Environment(TripModel.self) private var trip
    @State private var selected: PlaceCandidate?
    @State private var mapIsMoved = false

    var body: some View {
        ZStack {
            TripMap(isMoved: $mapIsMoved, select: { selected = $0 }).ignoresSafeArea()
            switch trip.phase {
            case .home: HomeView(mapIsMoved: $mapIsMoved)
            case .planning: PlanView(mapIsMoved: $mapIsMoved, select: { selected = $0 })
            case .driving, .exploring: DriveView(mapIsMoved: $mapIsMoved, select: { selected = $0 })
            case .arrived: ArrivedView()
            }
        }
        .animation(.snappy(duration: 0.3), value: trip.phase)
        .animation(.snappy(duration: 0.2), value: mapIsMoved)
        .onChange(of: mapIsMoved) { TripLog.write("mapMoved", ["moved": mapIsMoved]) }
        .onChange(of: trip.phase) { mapIsMoved = false }
        .sheet(item: $selected) { PlaceDetailView(candidate: $0) }
        #if DEBUG
        .task { await openDemoScreen() }
        #endif
        .onChange(of: isDriving, initial: true) { UIApplication.shared.isIdleTimerDisabled = isDriving }
    }

    #if DEBUG
    /// `-screen plan|detail|drive|explore` opens a screen directly, for screenshots and simulated drives.
    /// Add `-landscape YES` to turn the phone.
    private func openDemoScreen() async {
        guard let screen = UserDefaults.standard.string(forKey: "screen") else { return }
        if UserDefaults.standard.bool(forKey: "landscape") {
            (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
        }
        let goal = Stop(name: UserDefaults.standard.string(forKey: "goalName") ?? "Motala",
                        coordinate: TravelFriendApp.launchCoordinate("goal") ?? Coordinate(latitude: 58.538, longitude: 15.036))
        switch screen {
        case "plan": await trip.plan(to: goal)
        case "drive": await trip.plan(to: goal); trip.startTrip()
        case "explore": trip.startExploring()
        case "detail":
            await trip.plan(to: goal)
            try? await Task.sleep(for: .seconds(2))
            selected = trip.places.first { $0.place.imageFile != nil }
        default: break
        }
    }
    #endif

    private var isDriving: Bool { trip.phase == .driving || trip.phase == .exploring }
}

struct ArrivedView: View {
    @State private var arrivedAt = Date.now
    @Environment(TripModel.self) private var trip
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack {
            Spacer()
            VStack(spacing: 14) {
                Image(systemName: "flag.checkered").font(.system(size: 40, weight: .bold)).foregroundStyle(Theme.accent)
                Text("Du är framme").font(.title.bold())
                if let name = trip.destination?.name { Text(name).font(.title3).foregroundStyle(Theme.muted) }
                if trip.progress.driven >= 500 { TripDetails(progress: trip.progress, times: trip.times, arrival: arrivedAt).padding(.vertical, 4) }
                PrimaryButton("Klar") { trip.endTrip() }
            }
            .padding(20)
            .panel(scheme)
        }
        .padding(Theme.spacing)
    }
}
