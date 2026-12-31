import SwiftUI
import TravelCore

struct HomeView: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.engine) private var engine
    @Environment(\.colorScheme) private var scheme
    @State private var isSearching = false
    @State private var showsSettings = false
    @Binding var mapIsMoved: Bool

    var body: some View {
        VStack {
            HStack {
                Spacer()
                RoundButton(symbol: "gearshape.fill", label: "Inställningar") { showsSettings = true }
            }
            Spacer()
            if mapIsMoved { MapResetButton("Centrera", symbol: "location.fill") { mapIsMoved = false }.padding(.bottom, 4) }
            VStack(spacing: 12) {
                if trip.problem == .noPlaces {
                    Label("Platserna kunde inte läsas in", systemImage: "exclamationmark.triangle.fill").font(.subheadline)
                }
                Button { isSearching = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "magnifyingglass")
                        Text("Vart vill du åka?")
                        Spacer()
                    }
                    .font(.title3.weight(.semibold))
                    .padding(.horizontal, 16)
                    .frame(minHeight: 60)
                    .background(Theme.subtle(scheme), in: .rect(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                PrimaryButton("Upptäck utan mål", symbol: "binoculars.fill") { trip.startExploring() }
            }
            .padding(14)
            .panel(scheme)
        }
        .padding(Theme.spacing)
        .sheet(isPresented: $isSearching) { if let engine { SearchView(search: engine.makeSearch()) } }
        .sheet(isPresented: $showsSettings) { SettingsView(settings: trip.settings) }
    }
}
