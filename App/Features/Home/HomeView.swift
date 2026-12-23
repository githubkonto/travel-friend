import SwiftUI
import TravelCore

struct HomeView: View {
    @Environment(TripModel.self) private var trip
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
                    .font(.system(size: 21, weight: .semibold))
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
        .sheet(isPresented: $isSearching) { SearchView() }
        .sheet(isPresented: $showsSettings) { SettingsView(settings: trip.settings) }
    }
}

struct SearchView: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var hits: [SearchHit] = []
    @State private var failed = false
    @State private var search = DestinationSearch()
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            List(hits) { hit in
                Button { choose(hit) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hit.name).font(.headline)
                        if !hit.detail.isEmpty { Text(hit.detail).font(.subheadline).foregroundStyle(.secondary) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
            .overlay {
                if failed {
                    ContentUnavailableView("Sökningen misslyckades", systemImage: "wifi.slash", description: Text("Kontrollera uppkopplingen och försök igen."))
                }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Adress eller plats")
            .searchFocused($focused)
            .navigationTitle("Resmål")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() } } }
            .onAppear { focused = true }
            .task(id: text) { await update() }
        }
    }

    private func update() async {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard query.count >= 2 else { hits = []; failed = false; return }
        do {
            try await Task.sleep(for: .milliseconds(200))
            hits = try await search.suggestions(for: query, near: trip.vehicle?.coordinate)
            failed = false
        } catch {
            if !Task.isCancelled { failed = true; hits = [] }
        }
    }

    private func choose(_ hit: SearchHit) {
        Task {
            guard let stop = try? await search.stop(for: hit) else { failed = true; return }
            dismiss()
            await trip.plan(to: stop)
        }
    }
}
