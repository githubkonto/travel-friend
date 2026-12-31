# Travel Friend – förslag till stegvis byte från Mapbox

**Status 2026-12-31 · Förslag att prova på iPhone.** Behåll Mapbox som standard tills den nya lösningen klarar körproven och kostnaden per resa är känd.

## Varför byta?

Travel Friend föreslår spontana stopp även när föraren saknar resmål. Med [Mapbox Navigation v3](https://docs.mapbox.com/ios/navigation/v3/guides/pricing/) räknas fri körning i entimmespass. Vid aktiv vägledning räknas varje påbörjad etapp som en resa. Ett nytt stopp under färd kan också starta en ny debiteringsbar resa.

[TripModel.swift](App/TripModel.swift) beräknar dessutom exakt omväg för upp till fem platser vid planering. Ruttanrop utanför en navigeringssession kan debiteras separat. Mapbox erbjuder [förbrukningsvarningar men inget hårt kostnadstak](https://docs.mapbox.com/accounts/guides/invoices/).

## Föreslagen lösning

| Del | Första versionen |
|---|---|
| Karta | [MapLibre Native för iOS](https://maplibre.org/maplibre-native/ios/latest/documentation/maplibre-native-for-ios/gettingstarted/) med vektorkartor från Stadia Maps |
| Vägledning och omdirigering | [Ferrostar](https://stadiamaps.github.io/ferrostar/) bakom befintligt [NavigationBackend](App/Navigation/NavigationBackend.swift) |
| Rutter och omvägstider | [Valhalla](https://github.com/valhalla/valhalla) via Stadia Maps standardprofil för bil, med svenska instruktioner |
| Adressökning | Stadia Maps bakom ett eget sökprotokoll |
| Fri körning | Core Location och befintlig `AheadSearch`. Dölj vägnamn och hastighetsgräns när tillförlitliga uppgifter saknas. |
| Platstips och tal | Behåll `TravelCore`, lokal SQLite, `SuggestionScheduler` och `SpeechService`. Låt bara en komponent läsa upp instruktioner. |

Ferrostar har BSD-licens och är fortfarande i beta. Lås en testad version. Egen drift av Valhalla med svenska OpenStreetMap-data kan utvärderas senare. Kartor och adressökning behöver då fortfarande egna lösningar.

## Arbetsordning för Claude Code

Följ [CLAUDE.md](CLAUDE.md). Håll leverantörernas SDK:er utanför `TravelCore`. Ändra beroenden i [project.yml](project.yml), kör `xcodegen` och håll API-nycklar utanför Git.

1. **Första ändringen – isolera leverantörsvalet.** Flytta typkontrollerna för Mapbox och demo från [TripMap.swift](App/Features/TripMap.swift) till ett gemensamt val av motor och kartvy vid appstart. Inför ett protokoll för [DestinationSearch.swift](App/Navigation/DestinationSearch.swift). Behåll dagens beteende och verifiera både `-demo` och `-simulate` innan nya SDK:er läggs till.
2. **Prova fri körning.** Lägg till ett val i debugbygget för MapLibre och Core Location. Visa position, färdriktning och lokala tips. Kontrollera att läget fungerar utan Mapbox-token och att inga Mapbox-sessioner startas.
3. **Implementera `App/Navigation/FerrostarBackend.swift`.** Börja med en rutt till ett mål. Översätt position, rutt, återstående tid till nästa sväng, tal och ankomst till befintliga `NavigationEvent`. Lägg sedan till alternativa rutter, omdirigering och ändrade stopp. Verifiera att `travelTime(to:)` lämnar aktiv vägledning orörd.
4. **Hantera avbrott.** Vid nätfel eller HTTP 429 ska appen visa vilka funktioner som saknas, behålla lokala tips och undvika upprepade anrop. Markera uppskattade omvägstider som ungefärliga. Testa särskilt vad som händer vid felkörning utan nät.

## Kostnad och licenser

- [Stadia Maps priser](https://stadiamaps.com/pricing/) vid genomgången var 20 USD/månad för Starter med en miljon krediter. En standardrutt kostar 20 krediter och en vanlig vektorkartplatta en kredit. Gratisnivån gäller för utveckling och icke-kommersiell användning. Separat vägmatchning kräver minst Standard.
- Behåll [kostnadstaket](https://docs.stadiamaps.com/limits) genom att lämna extra förbrukning avstängd. Mät kartplattor, sökningar och ruttanrop per resa och per timme fri körning, utan att logga koordinater. Räkna även med omvägar och omdirigeringar.
- **Använd standardrouting utan trafikprofil för talad vägledning.** [Stadias villkor § 30.2](https://stadiamaps.com/terms-of-service/) förbjuder användning av deras trafikprodukter för sådan navigering. Kontrollera aktuella villkor, [källangivelser](https://docs.stadiamaps.com/attribution/) och [ODbL](https://www.openstreetmap.org/copyright) före publicering.

## När kan Mapbox fasas ut?

- [ ] Kör `swift test --package-path Packages/TravelCore` och appens tester enligt [README](README.md). Testa händelseföljden vid nytt stopp, omdirigering och ankomst.
- [ ] Provkör på iPhone i Sverige med rondeller, parallella vägar, avfarter och låst skärm. Kontrollera svensk röst, GPS-matchning och att platstips lämnar plats för svänginstruktioner.
- [ ] Lägg till ett föreslaget stopp under färd. Kontrollera stoppordning, omvägstid, fortsatt vägledning till slutmålet och att gamla instruktioner försvinner.
- [ ] Dokumentera kostnad vid normal och hög användning samt kvarstående skillnader i trafikdata, hastighetsgränser och fri körning. Besluta därefter om byte.
