import Contacts
import Observation
import TravelCore

/// An address of a contact. A contact with two addresses gives two.
struct ContactHit: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    /// "hem" or "arbete", or what the user has called it.
    var label: String?
    /// nil when no address is saved for the contact.
    var address: PostalAddress?
}

/// Finds addresses in the phone's contacts, when the user has allowed it. Contacts are read when needed and never stored.
@MainActor @Observable
final class ContactBook {
    private(set) var access = CNContactStore.authorizationStatus(for: .contacts)

    var isReadable: Bool { access == .authorized || access == .limited }

    /// Shows the system's question the first time.
    func ask() async {
        _ = try? await CNContactStore().requestAccess(for: .contacts)
        access = CNContactStore.authorizationStatus(for: .contacts)
    }

    func hits(for text: String) async -> [ContactHit] {
        guard isReadable else { return [] }
        return await Task.detached(priority: .userInitiated) { Self.find(text) }.value
    }

    nonisolated private static func find(_ text: String) -> [ContactHit] {
        let keys = [CNContactFormatter.descriptorForRequiredKeys(for: .fullName), CNContactOrganizationNameKey as CNKeyDescriptor,
                    CNContactPostalAddressesKey as CNKeyDescriptor]
        let contacts = (try? CNContactStore().unifiedContacts(matching: CNContact.predicateForContacts(matchingName: text), keysToFetch: keys)) ?? []
        return choose(contacts.flatMap { contact -> [ContactHit] in
            let name = CNContactFormatter.string(from: contact, style: .fullName) ?? contact.organizationName
            let addresses = contact.postalAddresses.compactMap { item -> ContactHit? in
                let value = item.value
                let address = PostalAddress(street: value.street, postcode: value.postalCode, city: value.city, countryCode: value.isoCountryCode)
                guard !address.searchText.isEmpty else { return nil }
                return ContactHit(id: contact.identifier + item.identifier, name: name,
                                  label: item.label.map { CNLabeledValue<CNPostalAddress>.localizedString(forLabel: $0) }, address: address)
            }
            return addresses.isEmpty ? [ContactHit(id: contact.identifier, name: name)] : addresses
        })
    }

    /// Contacts without an address explain why nothing was found, but must not push real answers away.
    nonisolated static func choose(_ hits: [ContactHit]) -> [ContactHit] {
        let usable = hits.filter { $0.address != nil }
        return usable.isEmpty ? Array(hits.prefix(2)) : Array(usable.prefix(5))
    }
}
