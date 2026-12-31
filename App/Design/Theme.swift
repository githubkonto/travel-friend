import SwiftUI
import TravelCore

/// Colours, sizes and type. Driving views use the large sizes so they can be read at a glance.
enum Theme {
    static let corner: CGFloat = 22
    static let spacing: CGFloat = 12
    /// Smallest height for anything tapped while driving.
    static let driveTarget: CGFloat = 56

    /// The turn banner keeps the same dark blue day and night, so it is always found at once.
    static let banner = Color(red: 0.05, green: 0.16, blue: 0.27)
    static let bannerSecondary = Color(red: 0.09, green: 0.22, blue: 0.35)
    static let accent = Color(red: 0.98, green: 0.76, blue: 0.18)
    static let onAccent = Color(red: 0.10, green: 0.12, blue: 0.16)

    static func surface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.10, green: 0.12, blue: 0.15) : .white
    }
    /// The opening hours of a place that is open on arrival.
    static let open = Color(red: 0.10, green: 0.44, blue: 0.30), openAtNight = Color(red: 0.45, green: 0.82, blue: 0.62)

    /// The line for the whole trip, and the part of it that is driven.
    static func track(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.27, green: 0.31, blue: 0.36) : Color(red: 0.85, green: 0.87, blue: 0.90)
    }
    static func driven(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.45, green: 0.72, blue: 0.98) : Color(red: 0.10, green: 0.42, blue: 0.72)
    }
    /// Labels and details. Clearer than the grey of the system, which is hard to read in sunlight.
    static let muted = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark ? UIColor(red: 0.70, green: 0.73, blue: 0.78, alpha: 1) : UIColor(red: 0.35, green: 0.38, blue: 0.43, alpha: 1)
    })
    static func subtle(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.19, green: 0.22, blue: 0.26) : Color(red: 0.92, green: 0.94, blue: 0.96)
    }
}

extension PlaceCategory {
    var color: Color {
        switch self {
        case .culture: Color(red: 0.62, green: 0.24, blue: 0.24)
        case .nature: Color(red: 0.13, green: 0.47, blue: 0.34)
        case .food: Color(red: 0.72, green: 0.40, blue: 0.10)
        case .family: Color(red: 0.36, green: 0.31, blue: 0.67)
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .culture: "Historia och kultur"
        case .nature: "Natur och utsikt"
        case .food: "Mat och fika"
        case .family: "Familj och aktiviteter"
        }
    }
}

/// Swedish name and symbol for each kind in the place database.
struct PlaceKindStyle {
    var title: LocalizedStringResource
    var symbol: String

    init(_ place: Place) {
        switch place.kind {
        case "castle": (title, symbol) = ("Slott", "crown.fill")
        case "manor": (title, symbol) = ("Herrgård", "house.lodge.fill")
        case "fort": (title, symbol) = ("Fästning", "shield.fill")
        case "ruins": (title, symbol) = ("Ruin", "building.columns.fill")
        case "rune_stone": (title, symbol) = ("Runsten", "character.textbox")
        case "shieling": (title, symbol) = ("Fäbod", "house.lodge.fill")
        case "museum": (title, symbol) = ("Museum", "building.columns.fill")
        case "gallery": (title, symbol) = ("Konstgalleri", "photo.artframe")
        case "lighthouse": (title, symbol) = ("Fyr", "light.beacon.max.fill")
        case "mill": (title, symbol) = ("Kvarn", "fanblades.fill")
        case "mine": (title, symbol) = ("Gruva", "hammer.fill")
        case "ship": (title, symbol) = ("Fartyg", "ferry.fill")
        case "industrial": (title, symbol) = ("Industriminne", "gearshape.2.fill")
        case "church": (title, symbol) = ("Kyrka", "building.columns.fill")
        case "archaeological_site": (title, symbol) = ("Fornlämning", "mountain.2.fill")
        case "monument": (title, symbol) = ("Monument", "building.columns.fill")
        case "historic_building": (title, symbol) = ("Historisk byggnad", "house.fill")
        case "attraction": (title, symbol) = ("Sevärdhet", "star.fill")
        case "national_park": (title, symbol) = ("Nationalpark", "tree.fill")
        case "nature_reserve": (title, symbol) = ("Naturreservat", "leaf.fill")
        case "waterfall": (title, symbol) = ("Vattenfall", "water.waves")
        case "cave": (title, symbol) = ("Grotta", "mountain.2.fill")
        case "rock_formation": (title, symbol) = ("Klippformation", "mountain.2.fill")
        case "viewpoint": (title, symbol) = ("Utsikt", "binoculars.fill")
        case "beach": (title, symbol) = ("Badplats", "figure.pool.swim")
        case "farm_shop": (title, symbol) = ("Gårdsbutik", "basket.fill")
        case "cafe": (title, symbol) = ("Kafé", "cup.and.saucer.fill")
        case "ice_cream": (title, symbol) = ("Glass", "birthday.cake.fill")
        case "restaurant": (title, symbol) = ("Restaurang", "fork.knife")
        case "fast_food": (title, symbol) = ("Snabbmat", "takeoutbag.and.cup.and.straw.fill")
        case "zoo": (title, symbol) = ("Djurpark", "pawprint.fill")
        case "theme_park": (title, symbol) = ("Nöjespark", "ticket.fill")
        case "aquarium": (title, symbol) = ("Akvarium", "fish.fill")
        case "water_park": (title, symbol) = ("Bad", "drop.fill")
        case "adventure_park": (title, symbol) = ("Äventyrspark", "figure.climbing")
        case "miniature_golf": (title, symbol) = ("Minigolf", "figure.golf")
        case "playground": (title, symbol) = ("Lekplats", "figure.play")
        default: (title, symbol) = (place.category.title, "mappin")
        }
    }
}
