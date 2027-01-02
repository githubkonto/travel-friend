import SwiftUI
import TravelCore

/// Something marked on the map, the same for every engine.
struct MapPin {
    var id: String
    var coordinate: Coordinate
    /// The same name always has the same picture.
    var imageName: String
    var image: UIImage
    /// The place, when it can be opened.
    var candidate: PlaceCandidate?
    /// A stop of the trip, which must be seen also where it is crowded.
    var isStop = false
}

extension MapPin {
    /// A stop on the route, or the destination.
    @MainActor static func stop(_ coordinate: Coordinate, isDestination: Bool) -> MapPin {
        let name = isDestination ? "destination" : "stop"
        return MapPin(id: "\(name)\(coordinate.latitude),\(coordinate.longitude)", coordinate: coordinate, imageName: name,
                      image: PinImage.image(name, symbol: isDestination ? "flag.checkered" : "mappin", color: Color(red: 0.19, green: 0.42, blue: 0.97)), isStop: true)
    }
}

extension TripMapContent {
    /// The places come last, so that they are drawn on top.
    @MainActor var pins: [MapPin] {
        restAreas.map { MapPin(id: "rest" + $0.id, coordinate: $0.coordinate, imageName: "rest",
                               image: PinImage.image("rest", symbol: "parkingsign", color: RoadsideStyle.rest, size: 24)) }
            + chargers.map { MapPin(id: "charger" + $0.id, coordinate: $0.coordinate, imageName: "charger",
                                    image: PinImage.image("charger", symbol: "bolt.fill", color: RoadsideStyle.charger, size: 24)) }
            + places.map { candidate in
                let place = candidate.place, name = "place-\(place.category.rawValue)-\(place.kind)"
                return MapPin(id: String(candidate.id), coordinate: place.coordinate, imageName: name,
                              image: PinImage.image(name, symbol: PlaceKindStyle(place).symbol, color: place.category.color), candidate: candidate)
            }
            + incidents.compactMap { incident in
                guard let start = incident.line.first else { return nil }
                let name = "incident-\(incident.kind.rawValue)"
                return MapPin(id: incident.id, coordinate: start, imageName: name,
                              image: PinImage.image(name, symbol: RoadTexts.symbol(incident.kind), color: RoadTexts.color(incident.kind)))
            }
    }

    /// Room for the line that shows how far the trip has come.
    var lineSpace: CGFloat { overview == .line ? 18 : 0 }
    /// What covers the bottom of the map on a phone held upright.
    var bottomSpace: CGFloat { follows ? (cardSpace ?? 130) + lineSpace : 580 }

    /// Keeps the car clear of the banner, the trip bar and the suggestion, and routes clear of the list.
    func padding(isWide: Bool) -> UIEdgeInsets {
        if isWide {
            return cardSpace != nil ? UIEdgeInsets(top: 110, left: 20, bottom: 110, right: 390) : UIEdgeInsets(top: 30, left: 400, bottom: 40, right: 40)
        }
        return UIEdgeInsets(top: follows ? 190 : 110, left: follows ? 20 : 40, bottom: bottomSpace, right: follows ? 20 : 40)
    }
}

@MainActor private enum PinImage {
    static var cache: [String: UIImage] = [:]

    static func image(_ key: String, symbol: String, color: Color, size: CGFloat = 34) -> UIImage {
        if let known = cache[key] { return known }
        let pin = Image(systemName: symbol)
            .font(.system(size: size * 0.47, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color, in: .circle)
            .overlay { Circle().strokeBorder(.white, lineWidth: size > 30 ? 2.5 : 2) }
        let renderer = ImageRenderer(content: pin)
        renderer.scale = 3
        let image = renderer.uiImage ?? UIImage()
        cache[key] = image
        return image
    }
}
