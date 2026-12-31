import SwiftUI
import TravelCore

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Bindable var settings: AppSettings
    @State private var contacts = ContactBook()

    @State private var deniesNotifications = false

    private func turnNotifications(_ on: Bool) {
        settings.notifications = on
        deniesNotifications = false
        guard on else { return }
        Task {
            if await !RoadNotifier.ask() { settings.notifications = false; deniesNotifications = true }
        }
    }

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
                    Toggle("Ljudsignal vid för hög fart", isOn: $settings.speedSignal).disabled(!settings.speedCameraWarnings)
                    Toggle("Läs upp varningar", isOn: $settings.spokenWarnings)
                        .disabled(!settings.voice || !(settings.roadWarnings || settings.speedCameraWarnings))
                    Picker("Bilder från vägkameror", selection: $settings.cameraPictures) {
                        Text("Alltid").tag(AppSettings.CameraPictures.always)
                        Text("Vid behov").tag(AppSettings.CameraPictures.whenNeeded)
                    }
                    Toggle("Notis när appen inte syns", isOn: Binding(get: { settings.notifications }, set: { turnNotifications($0) })).disabled(!settings.roadWarnings)
                    if deniesNotifications {
                        Button("Tillåt notiser i Inställningar") { URL(string: UIApplication.openNotificationSettingsURLString).map { openURL($0) } }
                    }
                } header: { Text("Läget på vägen") } footer: {
                    Text("Ljudsignalen hörs vid fartkameror, även när rösten är av. Vid behov visar bilder där vägen är kall eller hal, eller där något har hänt. Notisen kommer vid allvarliga händelser, när skärmen är släckt eller en annan app visas.")
                }
                Section {
                    Toggle("Skylt vid kommun- och länsgräns", isOn: $settings.showsBorders)
                    Toggle("Föreslå paus", isOn: $settings.suggestsPause)
                    Toggle("Jag kör elbil", isOn: $settings.electricCar)
                } header: { Text("Längs vägen") } footer: {
                    Text("Efter knappt två timmar utan paus föreslås nästa rastplats. Med elbil visas snabbladdare på minst 50 kW nära vägen.")
                }
                Section {
                    ForEach(PlaceCategory.allCases) { category in
                        Toggle(isOn: Binding(get: { settings.categories.contains(category) },
                                             set: { if $0 { settings.categories.insert(category) } else { settings.categories.remove(category) } })) {
                            Text(category.title)
                        }
                    }
                    Toggle("Ta med snabbmat", isOn: $settings.fastFood).disabled(!settings.categories.contains(.food))
                } header: { Text("Visa platser inom") } footer: {
                    Text("Snabbmat är pizzerior, grillar, sushi och liknande. Hamburgerkedjor och vägkrogar visas alltid när mat är valt.")
                }
                Section {
                    LabeledContent("Sök bland kontakter") {
                        switch contacts.access {
                        case .authorized: Text("På")
                        case .limited: Text("Utvalda")
                        default: Text("Av")
                        }
                    }
                    if contacts.access == .notDetermined {
                        Button("Ge tillgång till kontakter") { Task { await contacts.ask() } }
                    } else {
                        Button("Ändra i Inställningar") { URL(string: UIApplication.openSettingsURLString).map { openURL($0) } }
                    }
                } header: { Text("Kontakter") } footer: {
                    Text("Kontaktlistan skickas aldrig från telefonen. När du väljer en kontakt skickas adressen, men inte namnet, till Mapbox för att hitta vägen. Det du skriver i sökrutan skickas också dit.")
                }
                Section("Källor") {
                    Text("Platser, kommungränser och snabbladdare: © OpenStreetMaps bidragsgivare (ODbL). Fakta: Wikidata. Texter: svenska Wikipedia (CC BY-SA). Bilder: Wikimedia Commons, med upphovsperson på varje plats. Läget på vägen, rastplatser och färjor: Trafikverket. Vädervarningar: SMHI (CC BY). Karta och vägledning: Mapbox.")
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
