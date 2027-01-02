# Travel Friend

iPhone car navigation in Swedish that suggests places worth stopping for, along a planned route or while just driving.

## Set up

1. Xcode 27 with its license accepted: `sudo xcodebuild -license`
2. `brew install xcodegen osmium-tool`
3. Copy `Config/Secrets.example.xcconfig` to `Config/Secrets.xcconfig` and paste your public Mapbox token (`pk.…`) from
   <https://console.mapbox.com/account/access-tokens/>. No secret token is needed.
   To run on an iPhone, also set `DEVELOPMENT_TEAM` there. A team or build setting chosen in Xcode is lost the next time
   `xcodegen` runs; settings for everyone belong in `project.yml`.
4. For road temperature, incidents, speed cameras and road cameras: a free key from <https://data.trafikverket.se>, as
   `TRAFIKVERKET_KEY` in the same file. Without it the app works but leaves these out, and also rest areas and ferries.
5. `xcodegen && open TravelFriend.xcodeproj`

## Layout

| Path | Contents |
|---|---|
| `App/` | The SwiftUI app. `App/Road/` downloads and shows road information |
| `App/Navigation/` | Everything from the supplier of maps, routes and search. `NavigationEngine` chooses it when the app starts |
| `Packages/TravelCore/` | Search, ranking, suggestion timing, turn times, road information and reading of routes from Valhalla (not used by the app yet). No Mapbox or UI |
| `Tools/trip-log.py` | Fetches and summarises trip logs, see below |
| `Tools/places/` | Builds the place database, see its README |
| `Tools/icon/` | Drawings of the app icon. The pictures in `Assets.xcassets` are made from them, 1024 × 1024 |
| `project.yml` | Xcode project definition; the `.xcodeproj` is generated |

## Test

- Core logic: `swift test --package-path Packages/TravelCore`
- Trip logic: `xcodebuild test -project TravelFriend.xcodeproj -scheme TravelFriend -destination 'platform=iOS Simulator,name=iPhone 18 Pro'`

Launch arguments in debug builds: `-demo` runs a scripted drive without Mapbox, with `-screen plan|detail|drive|explore`,
`-pace <times faster>`, `-demoSpeed <km/h>` (the limit is 80) and `-landscape YES`. `-simulateFrom <lat,lon>` uses Mapbox with a simulated car, with `-goal <lat,lon>`
and `-goalName <name>` for the destination. `-deadZone <from,to>` takes away the connection between those seconds of a trip, or from the start of the app when `<from>` is 0.
`-engine stadia` tries MapLibre and Stadia Maps instead of Mapbox, with `STADIA_KEY` in `Config/Secrets.xcconfig`. Everything but the search works, with the phone's own position
(in the simulator `xcrun simctl location`) and guidance by `RouteFollower` in TravelCore. The choice is remembered until `-engine mapbox`. The trip log then has the number
of map tiles and routes asked for as `mapTraffic`, each route as `routeRequest`, and how far the position is from the route as `match`.
`-clock <12:30>` decides which places are open. `-pauseAfter <seconds>` suggests a pause early, and `-ferry YES` puts a ferry on the demo road. `-roadOffline YES` makes the road information of the demo unreachable.

Preview suggestions along a rough route:

```
swift run -c release --package-path Packages/TravelCore places-preview App/Resources/places.sqlite 15 8 59.33,18.07 58.75,17.0 58.41,15.62
```

Compare routes from Stadia Maps and Mapbox between public places (the keys are in `Config/Secrets.xcconfig`; without `MAPBOX_TOKEN` only Stadia Maps is described):

```
STADIA_KEY=… MAPBOX_TOKEN=… swift run -c release --package-path Packages/TravelCore route-compare <folder for the answers> [-texts]
```

## Road information

Downloaded for the whole country and matched to the trip on the phone, so the route is never sent to Trafikverket or SMHI.
Only pictures from road cameras are fetched one by one. Data that is too old is left out, and the app says when something is missing.
Incidents are shown but not avoided: the route is not changed because of them.

The key is part of the app and can be extracted from it. Put a small server in between before publishing in the App Store.

Rest areas, ferries and their departures come from Trafikverket too. Departures are only asked for when the route has a ferry, and then
for all ferries, so the question does not tell where the car is going. The data does not say which direction a rest area is for: those to
the left of a road with separated directions are marked in the list, and a pause is only suggested when Mapbox confirms a short detour.

Borders of municipalities and counties, fast chargers and the positions of the ferry harbors are in `App/Resources/roadside.json`, made from
OpenStreetMap by `Tools/places/build_borders.py`. Chargers are as complete as OpenStreetMap, and nothing tells whether one is free or broken.

## Contacts and recent destinations

The app asks for contacts the first time someone taps "Sök bland dina kontakter" in the search. Contacts are searched on the
phone and not copied; only one chosen as a destination is kept, in the recent destinations. The address of a chosen contact is sent to Mapbox, but not the name (`Stop.publicName`); what is typed
in the search box is sent as in any search. Mapbox may answer with a similar address far away, so `PostalAddress.isSame` checks
it and lets the user choose when it differs. The latest 20 destinations are kept on the phone.

## Trip log

Debug builds write each trip to a file on the phone: battery, heat, processor, memory, hangs, connection, positions, turns,
speech, suggestions, warnings and downloads. Nothing is sent anywhere, and released apps write no log. The last 30 trips are kept.
Connect the phone and run `Tools/trip-log.py` to fetch the logs to `TripLogs/`, which git ignores, and summarise the newest trip.
The files hold the whole journey, including where it began and ended. The battery can only be judged when the phone is not charging.

## Data credits

Places © OpenStreetMap contributors (ODbL). Facts from Wikidata (CC0). Texts from Swedish Wikipedia (CC BY-SA).
Borders and chargers © OpenStreetMap contributors (ODbL). Pictures from Wikimedia Commons, credited one by one in the app.
Road information from Trafikverket (CC0). Weather warnings from SMHI (CC BY 4.0).
