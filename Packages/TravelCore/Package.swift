// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TravelCore",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [.library(name: "TravelCore", targets: ["TravelCore"])],
    targets: [
        .target(name: "TravelCore", linkerSettings: [.linkedLibrary("sqlite3")]),
        // Developer tool: shows what the app would suggest along a rough route.
        .executableTarget(name: "places-preview", dependencies: ["TravelCore"]),
        // Developer tool: compares routes from Stadia Maps and Mapbox.
        .executableTarget(name: "route-compare", dependencies: ["TravelCore"]),
        .testTarget(name: "TravelCoreTests", dependencies: ["TravelCore"], resources: [.copy("Answers")]),
    ]
)
