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
                Section {
                    Toggle("Varna för händelser och halka", isOn: $settings.roadWarnings)
                    Toggle("Varna för fartkameror", isOn: $settings.speedCameraWarnings)
                    Toggle("Läs upp varningar", isOn: $settings.spokenWarnings)
                        .disabled(!settings.voice || !(settings.roadWarnings || settings.speedCameraWarnings))
                    Picker("Bilder från vägkameror", selection: $settings.cameraPictures) {
                        Text("Alltid").tag(AppSettings.CameraPictures.always)
                        Text("Vid behov").tag(AppSettings.CameraPictures.whenNeeded)
                    }
                } header: { Text("Läget på vägen") } footer: {
                    Text("Vid behov visar bilder där vägen är kall eller hal, eller där något har hänt.")
                }
                Section("Visa platser inom") {
                    ForEach(PlaceCategory.allCases) { category in
                        Toggle(isOn: Binding(get: { settings.categories.contains(category) },
                                             set: { if $0 { settings.categories.insert(category) } else { settings.categories.remove(category) } })) {
                            Text(category.title)
                        }
                    }
                }
                Section("Källor") {
                    Text("Platser: © OpenStreetMaps bidragsgivare (ODbL). Fakta: Wikidata. Texter: svenska Wikipedia (CC BY-SA). Bilder: Wikimedia Commons, med upphovsperson på varje plats. Läget på vägen: Trafikverket. Vädervarningar: SMHI (CC BY). Karta och vägledning: Mapbox.")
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
