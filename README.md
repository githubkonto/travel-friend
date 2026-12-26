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
   `TRAFIKVERKET_KEY` in the same file. Without it the app works but leaves these out.
5. `xcodegen && open TravelFriend.xcodeproj`

## Layout

| Path | Contents |
|---|---|
| `App/` | The SwiftUI app. `App/Road/` downloads and shows road information |
| `Packages/TravelCore/` | Search, ranking, suggestion timing, turn times and road information. No Mapbox or UI |
| `Tools/places/` | Builds the place database, see its README |
| `project.yml` | Xcode project definition; the `.xcodeproj` is generated |

## Test

- Core logic: `swift test --package-path Packages/TravelCore`
- Trip logic: `xcodebuild test -project TravelFriend.xcodeproj -scheme TravelFriend -destination 'platform=iOS Simulator,name=iPhone 18 Pro'`

Launch arguments in debug builds: `-demo` runs a scripted drive without Mapbox, with `-screen plan|detail|drive|explore`,
`-pace <times faster>` and `-landscape YES`. `-simulateFrom <lat,lon>` uses Mapbox with a simulated car, with `-goal <lat,lon>`
and `-goalName <name>` for the destination. `-deadZone <from,to>` takes away the connection between those seconds of a trip, or from the start of the app when `<from>` is 0.
`-roadOffline YES` makes the road information of the demo unreachable.

Preview suggestions along a rough route:

```
swift run -c release --package-path Packages/TravelCore places-preview App/Resources/places.sqlite 15 8 59.33,18.07 58.75,17.0 58.41,15.62
```

## Road information

Downloaded for the whole country and matched to the trip on the phone, so the route is never sent to Trafikverket or SMHI.
Only pictures from road cameras are fetched one by one. Data that is too old is left out, and the app says when something is missing.
Incidents are shown but not avoided: the route is not changed because of them.

The key is part of the app and can be extracted from it. Put a small server in between before publishing in the App Store.

## Contacts and recent destinations

The app asks for contacts the first time someone taps "Sök bland dina kontakter" in the search. Contacts are searched on the
phone and not copied; only one chosen as a destination is kept, in the recent destinations. The address of a chosen contact is sent to Mapbox, but not the name (`Stop.publicName`); what is typed
in the search box is sent as in any search. Mapbox may answer with a similar address far away, so `PostalAddress.isSame` checks
it and lets the user choose when it differs. The latest 20 destinations are kept on the phone.

## Data credits

Places © OpenStreetMap contributors (ODbL). Facts from Wikidata (CC0). Texts from Swedish Wikipedia (CC BY-SA).
Pictures from Wikimedia Commons, credited one by one in the app.
Road information from Trafikverket (CC0). Weather warnings from SMHI (CC BY 4.0).
