# Travel Friend

- App texts are in Swedish and live in the String Catalog. Never hard-code visible text in views.
- `TravelCore` must stay free of Mapbox, UIKit and SwiftUI so it can be tested on the Mac. Only `App/Navigation` talks to Mapbox navigation.
- All values for when and what to suggest are in `SuggestionConfig`.
- The Xcode project is generated: edit `project.yml`, then run `xcodegen`.
- Never commit Mapbox tokens. The place score is not a rating; don't present it as one.
- Sync new texts to the catalog with `Tools/sync-strings.sh` after a build.
- Try screens without Mapbox using the launch argument `-demo` (see README).
- Tests: `swift test --package-path Packages/TravelCore`
