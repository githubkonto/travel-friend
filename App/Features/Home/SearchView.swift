import ContactsUI
import SwiftUI
import TravelCore

/// Chooses a destination among recent ones, contacts and everything the search service knows.
struct SearchView: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var hits: [SearchHit] = []
    @State private var contactHits: [ContactHit] = []
    @State private var contacts = ContactBook()
    @State private var failed = false
    @State private var isChoosing = false
    @State private var asksToClear = false
    /// The contact whose address was not found, so the search shows what is similar.
    @State private var unclear: ContactHit?
    @State private var search: any DestinationSearch
    @FocusState private var focused: Bool

    init(search: any DestinationSearch) { _search = State(initialValue: search) }

    private var query: String { text.trimmingCharacters(in: .whitespaces) }
    private var recents: [Stop] {
        query.isEmpty ? trip.settings.recents.stops : Array(trip.settings.recents.matching(query).prefix(3))
    }

    private var hasAnswers: Bool { !recents.isEmpty || !contactHits.isEmpty || !hits.isEmpty }

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty, contacts.access == .notDetermined { askRow }
                if failed, hasAnswers {
                    // Recent destinations and contacts are still there without a connection.
                    Label("Sökningen misslyckades. Kontrollera uppkopplingen och försök igen.", systemImage: "wifi.slash")
                        .font(.subheadline).foregroundStyle(Theme.muted)
                }
                if let unclear {
                    Text("Vi hittade inte exakt den adressen för \(unclear.name). Välj rätt träff eller ändra sökningen.")
                        .font(.subheadline).foregroundStyle(Theme.muted)
                }
                if !recents.isEmpty { recentSection }
                if query.count >= 2 {
                    contactRows
                    ForEach(hits) { hit in
                        row(hit.name, detail: hit.detail, symbol: "mappin.circle.fill") { choose { try await search.stop(for: hit) } }
                    }
                }
            }
            .listStyle(.plain)
            .disabled(isChoosing)
            .overlay {
                if isChoosing {
                    ProgressView().controlSize(.large)
                } else if failed, !hasAnswers {
                    ContentUnavailableView("Sökningen misslyckades", systemImage: "wifi.slash", description: Text("Kontrollera uppkopplingen och försök igen."))
                }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: contacts.isReadable ? "Adress, plats eller kontakt" : "Adress eller plats")
            .searchFocused($focused)
            .navigationTitle("Resmål")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Avbryt") { dismiss() } } }
            .onAppear { focused = true }
            .task(id: text) { await update() }
        }
    }

    private var askRow: some View {
        row(String(localized: "Sök bland dina kontakter"), detail: String(localized: "Åk till en adress du har sparat"), symbol: "person.crop.circle.badge.plus") {
            Task { await contacts.ask(); focused = true }
        }
    }

    private var recentSection: some View {
        Section {
            ForEach(recents) { stop in
                row(stop.name, detail: stop.detail, symbol: "clock.fill") { choose { stop } }
                    .swipeActions {
                        Button("Ta bort", systemImage: "trash", role: .destructive) { trip.settings.recents.remove(stop) }
                    }
            }
        } header: {
            if query.isEmpty {
                HStack {
                    Text("Senaste")
                    Spacer()
                    Button("Rensa") { asksToClear = true }
                        .confirmationDialog("Rensa alla senaste resmål?", isPresented: $asksToClear, titleVisibility: .visible) {
                            Button("Rensa", role: .destructive) { trip.settings.recents.clear() }
                        }
                }
            }
        }
    }

    @ViewBuilder private var contactRows: some View {
        ForEach(contactHits) { hit in
            if let address = hit.address {
                row(hit.name, detail: [hit.label, address.shortText].compactMap { $0 }.joined(separator: " · "), symbol: "person.crop.circle.fill") { choose(hit, address) }
            } else {
                row(hit.name, detail: String(localized: "Ingen adress sparad"), symbol: "person.crop.circle") {}.disabled(true)
            }
        }
        if contacts.access == .limited {
            // The user has shared only some contacts: offers matching ones among the rest, without the app seeing them.
            ContactAccessButton(queryString: query) { _ in Task { contactHits = await contacts.hits(for: query) } }
        }
    }

    private func row(_ name: String, detail: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.title2).foregroundStyle(Theme.muted).frame(width: 30).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name).font(.headline)
                    if !detail.isEmpty { Text(verbatim: detail).font(.subheadline).foregroundStyle(Theme.muted) }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func update() async {
        let query = query
        if query != unclear?.address?.searchText { unclear = nil }
        guard query.count >= 2 else { hits = []; contactHits = []; failed = false; return }
        let found = await contacts.hits(for: query)
        guard !Task.isCancelled else { return }
        contactHits = found
        do {
            try await Task.sleep(for: .milliseconds(200))
            hits = try await search.suggestions(for: query, near: trip.vehicle?.coordinate)
            failed = false
        } catch {
            if !Task.isCancelled { failed = true; hits = [] }
        }
    }

    private func choose(_ hit: ContactHit, _ address: PostalAddress) {
        choose {
            if let coordinate = try await search.coordinate(of: address) {
                return Stop(name: hit.name, detail: address.shortText, coordinate: coordinate, isContact: true)
            }
            unclear = hit
            text = address.searchText
            return nil
        }
    }

    /// Plans the trip, or stays here when there is no answer.
    private func choose(_ find: @escaping () async throws -> Stop?) {
        guard !isChoosing else { return }
        isChoosing = true
        failed = false
        Task {
            defer { isChoosing = false }
            do {
                guard let stop = try await find() else { return }
                dismiss()
                await trip.plan(to: stop)
            } catch {
                failed = true
            }
        }
    }
}
