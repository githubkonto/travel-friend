import SwiftUI
import TravelCore

struct PlaceDetailView: View {
    @Environment(TripModel.self) private var trip
    @Environment(\.dismiss) private var dismiss
    var candidate: PlaceCandidate

    var body: some View {
        let place = candidate.place, style = PlaceKindStyle(place)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PlacePicture(place: place).frame(maxWidth: .infinity).frame(height: 250).clipped()
                VStack(alignment: .leading, spacing: 12) {
                    Label { Text(style.title) } icon: { Image(systemName: style.symbol) }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.muted)
                    Text(place.name).font(.largeTitle.bold())
                    if trip.mayReadDetails {
                        if let summary = place.summary { Text(summary).font(.body) }
                        if let hours = place.openingHours {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Öppettider enligt OpenStreetMap").font(.subheadline.weight(.semibold))
                                Text(hours).font(.subheadline).foregroundStyle(Theme.muted)
                            }
                        }
                        links
                        credits
                    } else {
                        Button("Jag är passagerare, visa mer") { trip.isPassenger = true }.font(.headline).frame(minHeight: Theme.driveTarget)
                    }
                }
                .padding(.horizontal, 18)
            }
            .padding(.bottom, 20)
        }
        .safeAreaInset(edge: .bottom) { action.padding(.horizontal, 18).padding(.vertical, 10).background(.bar) }
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder private var action: some View {
        switch trip.phase {
        case .planning:
            PrimaryButton(trip.isAdded(candidate.place) ? "Ta bort stopp" : "Lägg till stopp") {
                dismiss()
                Task { await trip.toggleStop(candidate) }
            }
        case .driving where !trip.isAdded(candidate.place):
            PrimaryButton("Lägg till stopp") { dismiss(); Task { await trip.add(candidate) } }
        case .exploring:
            PrimaryButton("Kör hit") { dismiss(); Task { await trip.add(candidate) } }
        default:
            PrimaryButton("Klar") { dismiss() }
        }
    }

    @ViewBuilder private var links: some View {
        HStack(spacing: 20) {
            if let website = candidate.place.website.flatMap(URL.init(string:)) { Link("Webbplats", destination: website) }
            if let title = candidate.place.wikipediaTitle, let url = URL(string: "https://sv.wikipedia.org/wiki")?.appending(path: title) {
                Link("Läs mer på Wikipedia", destination: url)
            }
        }
        .font(.headline)
    }

    private var credits: some View {
        VStack(alignment: .leading, spacing: 2) {
            if candidate.place.imageFile != nil, let author = candidate.place.imageAuthor {
                Text("Bild: \(author), \(candidate.place.imageLicense ?? ""), via Wikimedia Commons")
            }
            if candidate.place.wikipediaTitle != nil { Text("Text: Wikipedia (CC BY-SA) och Wikidata") }
            Text("Plats: © OpenStreetMaps bidragsgivare")
        }
        .font(.caption)
        .foregroundStyle(Theme.muted)
    }
}
