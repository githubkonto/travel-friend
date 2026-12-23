import SwiftUI
import TravelCore

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var settings: AppSettings

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $settings.upcomingTurns, in: 0...AppSettings.maximumUpcomingTurns) {
                        LabeledContent("Kommande svängar") {
                            if settings.upcomingTurns == 0 { Text("Av") } else { Text(verbatim: "\(settings.upcomingTurns)") }
                        }
                    }
                    Toggle("Röstvägledning", isOn: $settings.voice)
                } header: { Text("Vägledning") } footer: { Text("Visar avstånd och tid till de närmaste svängarna under resan.") }
                Section {
                    Toggle("Förslag under resan", isOn: $settings.liveSuggestions)
                    Toggle("Läs upp förslag", isOn: $settings.spokenSuggestions).disabled(!settings.liveSuggestions || !settings.voice)
                } header: { Text("Förslag") }
                Section("Visa platser inom") {
                    ForEach(PlaceCategory.allCases) { category in
                        Toggle(isOn: Binding(get: { settings.categories.contains(category) },
                                             set: { if $0 { settings.categories.insert(category) } else { settings.categories.remove(category) } })) {
                            Text(category.title)
                        }
                    }
                }
                Section("Källor") {
                    Text("Platser: © OpenStreetMaps bidragsgivare (ODbL). Fakta: Wikidata. Texter: svenska Wikipedia (CC BY-SA). Bilder: Wikimedia Commons, med upphovsperson på varje plats. Karta och vägledning: Mapbox.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Inställningar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Klar") { dismiss() } } }
        }
        .tint(Color(red: 0.13, green: 0.47, blue: 0.34))
    }
}
