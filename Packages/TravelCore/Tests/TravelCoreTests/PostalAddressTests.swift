import Testing
import TravelCore

struct PostalAddressTests {
    private let home = PostalAddress(street: "Storgatan 1", postcode: "591 30", city: "Motala")

    @Test func acceptsTheSameHouse() {
        #expect(home.isSame(street: "Storgatan 1", postcode: "591 38", towns: ["Motala"]))
        #expect(home.isSame(street: "storgatan 1", postcode: "59130", towns: []))
        let flat = PostalAddress(street: "Storgatan 1 lgh 1102", postcode: "", city: "MOTALA")
        #expect(flat.isSame(street: "Storgatan 1", postcode: nil, towns: ["Motala"]))
        let letter = PostalAddress(street: "Åvägen 12B", postcode: "", city: "Motala")
        #expect(letter.isSame(street: "Åvägen 12 b", postcode: nil, towns: ["Motala"]))
    }

    @Test func refusesSimilarAddresses() {
        #expect(!home.isSame(street: "Storgatan 1", postcode: "443 61", towns: ["Stenkullen"]))
        #expect(!home.isSame(street: "Storgatan 12", postcode: "591 30", towns: ["Motala"]))
        #expect(!home.isSame(street: "Storgatan", postcode: "591 30", towns: ["Motala"]))
        let letter = PostalAddress(street: "Storgatan 1 B", postcode: "591 30", city: "Motala")
        #expect(!letter.isSame(street: "Storgatan 1", postcode: "591 30", towns: ["Motala"]))
        // Answered by Mapbox for a made-up address in Borghamn, 250 km away.
        let cabin = PostalAddress(street: "Hunstugan 3", postcode: "592 93", city: "Borghamn")
        #expect(!cabin.isSame(street: "Hunstugans Hagväg 3", postcode: "443 61", towns: ["Stenkullen"]))
        let noTown = PostalAddress(street: "Storgatan 1", postcode: "", city: "")
        #expect(!noTown.isSame(street: "Storgatan 1", postcode: nil, towns: ["Motala"]))
    }

    @Test func usesTheLineWithTheHouseNumber() {
        let address = PostalAddress(street: "c/o Berg\nStorgatan 1", postcode: "591 30", city: "Motala")
        #expect(address.searchText == "Storgatan 1, 591 30 Motala")
        #expect(address.shortText == "Storgatan 1, Motala")
        #expect(PostalAddress(street: "", postcode: "", city: "Motala").searchText == "Motala")
    }
}
