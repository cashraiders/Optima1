import Foundation

enum ApogeeLookupFailure: LocalizedError, Equatable {
    case invalidNumber
    case missing
    case offline
    case tryLater

    var errorDescription: String? {
        switch self {
        case .invalidNumber: "Enter a NORAD catalog number with one to nine digits."
        case .missing: "CelesTrak has no public orbital elements for this number."
        case .offline: "CelesTrak could not be reached. Try again when your connection is available."
        case .tryLater: "No public elements were found on the recent check. Try again after the next source update."
        }
    }
}

enum ApogeeNoradIdentifier {
    static let examples = [25544, 20580, 48274]

    static func parse(_ value: String) -> Int? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf8.allSatisfy({ (48 ... 57).contains($0) }),
              let number = Int(trimmed), isSupported(number) else { return nil }
        return number
    }

    static func isSupported(_ number: Int) -> Bool {
        (1 ... 999_999_999).contains(number)
    }

    static func category(for record: ApogeeCatalogRecord) -> ZenithCategory {
        if [25544, 48274].contains(record.catalogNumber) { return .station }
        let name = record.name.uppercased()
        if name.contains(" DEB") || name.contains(" R/B") { return .debris }
        return .satellite
    }

    static func searchableExample(_ number: Int) -> String {
        "NORAD \(number)"
    }
}

struct ApogeeFeedReport: Identifiable, Equatable {
    let id: String
    let provider: String
    let recordCount: Int
    let retrieval: Date?
    let firstEpoch: Date?
    let lastEpoch: Date?
    let kind: ApogeeCatalogFeed.Kind

    init(_ feed: ApogeeCatalogFeed) {
        id = feed.key
        provider = feed.provider
        recordCount = feed.records.count
        retrieval = feed.retrievalDate
        let epochs = feed.records.compactMap { ApogeeCatalogDates.parse($0.epoch) }
        firstEpoch = epochs.min()
        lastEpoch = epochs.max()
        kind = feed.kind
    }

    var name: String {
        switch id {
        case "stations": "Space stations"
        case "hubble": "Hubble Space Telescope"
        case "weather": "Weather satellites"
        case "gps": "GPS satellites"
        case "debris": "COSMOS 2251 debris"
        default: id.replacingOccurrences(of: "-", with: " ").capitalized
        }
    }

    var symbol: String {
        switch id {
        case "stations": "satellite.fill"
        case "hubble": "sparkle.magnifyingglass"
        case "weather": "cloud.sun"
        case "gps": "location.circle"
        case "debris": "sparkles"
        default: "antenna.radiowaves.left.and.right"
        }
    }

    func quality(at date: Date) -> ApogeeCatalogQuality {
        guard kind == .fresh, let retrieval, (-120 ... 21_600).contains(date.timeIntervalSince(retrieval)) else { return .archive }
        return .current
    }

    func exportedLine(at date: Date) -> String {
        let retrieved = retrieval.map(ApogeeCatalogDates.string) ?? "unavailable"
        return "\(name) · \(provider) · \(recordCount) objects · \(quality(at: date).title) · retrieved \(retrieved)"
    }
}
