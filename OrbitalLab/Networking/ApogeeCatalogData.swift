import Foundation

enum ApogeeCatalogStatus: String, Equatable, Sendable {
    case snapshot
    case cached
    case connecting
    case live
    case hosted
    case publicCatalog

    var title: String {
        switch self {
        case .snapshot: "Offline snapshot"
        case .cached: "Saved catalog"
        case .connecting: "Connecting"
        case .live: "WebSocket connected"
        case .hosted: "Hosted catalog"
        case .publicCatalog: "Public catalog"
        }
    }

    var detail: String {
        switch self {
        case .snapshot: "Explore the orbital elements included with Orbital Lab."
        case .cached: "Using orbital elements saved from an earlier sync."
        case .connecting: "Checking for orbital element updates."
        case .live: "Receiving orbital element updates over WebSocket."
        case .hosted: "Updated through the catalog’s HTTPS endpoint."
        case .publicCatalog: "Updated directly from the CelesTrak public catalog."
        }
    }

    var isOnline: Bool {
        switch self {
        case .live, .hosted, .publicCatalog: true
        case .snapshot, .cached, .connecting: false
        }
    }
}

enum ApogeeCatalogQuality: String, Equatable, Sendable {
    case current
    case mixed
    case archive

    var title: String {
        switch self {
        case .current: "Recently retrieved"
        case .mixed: "Some archived feeds"
        case .archive: "Archived data"
        }
    }
}

struct ApogeeCatalogDocument: Codable, Equatable, Sendable {
    let version: Int
    let revision: String
    let generatedAt: String
    let feeds: [ApogeeCatalogFeed]

    var effectiveDate: Date? {
        feeds.compactMap(\.retrievalDate).max()
    }

    var objects: [ZenithObject] {
        var identifiers: Set<Int> = []
        return feeds.flatMap { feed in
            feed.objects.filter { object in
                guard let number = object.catalogNumber else { return false }
                return identifiers.insert(number).inserted
            }
        }
    }

    var isValid: Bool {
        version == 1 && !revision.isEmpty && !feeds.isEmpty && feeds.count <= 8
            && Set(feeds.map(\.key)).count == feeds.count && feeds.allSatisfy(\.isValid)
    }

    func quality(at date: Date) -> ApogeeCatalogQuality {
        let current = feeds.filter { $0.isCurrent(at: date) }.count
        guard current > 0 else { return .archive }
        return current == feeds.count ? .current : .mixed
    }

    func merging(_ replacement: Self) -> Self {
        var merged = feeds
        for feed in replacement.feeds {
            if let index = merged.firstIndex(where: { $0.key == feed.key }) {
                if feed.isNewer(than: merged[index]) { merged[index] = feed.preservingNewerElements(from: merged[index]) }
            } else {
                merged.append(feed)
            }
        }
        let changed = merged != feeds
        let mergedDate = merged.compactMap(\.retrievalDate).max().map(ApogeeCatalogDates.string)
        return Self(
            version: 1,
            revision: changed ? replacement.revision : revision,
            generatedAt: changed ? mergedDate ?? generatedAt : generatedAt,
            feeds: merged
        )
    }

    static func fromPublicFeeds(_ feeds: [ApogeeCatalogFeed]) -> Self? {
        guard let latest = feeds.map(\.fetchedAt).max() else { return nil }
        return Self(version: 1, revision: "public-\(latest)", generatedAt: latest, feeds: feeds)
    }
}

struct ApogeeCatalogFeed: Codable, Equatable, Sendable {
    let key: String
    let category: String
    let provider: String
    let fetchedAt: String
    let kind: Kind
    let records: [ApogeeCatalogRecord]

    enum Kind: String, Codable, Sendable {
        case fresh
        case archived
    }

    var retrievalDate: Date? { ApogeeCatalogDates.parse(fetchedAt) }

    var orbitalCategory: ZenithCategory? {
        switch category {
        case "station": .station
        case "satellite": .satellite
        case "debris": .debris
        default: nil
        }
    }

    var objects: [ZenithObject] {
        guard let orbitalCategory else { return [] }
        return records.compactMap { $0.orbitalObject(category: orbitalCategory, source: provider) }
    }

    var isValid: Bool {
        !key.isEmpty && !provider.isEmpty && provider.count <= 80 && orbitalCategory != nil
            && retrievalDate != nil && records.count <= 500 && records.contains { $0.isValid && $0.elementEpoch != nil }
    }

    func isCurrent(at date: Date) -> Bool {
        guard kind == .fresh, let retrievalDate else { return false }
        return (-120 ... 21_600).contains(date.timeIntervalSince(retrievalDate))
    }

    func isNewer(than previous: Self) -> Bool {
        guard let retrievalDate, let olderDate = previous.retrievalDate else { return false }
        if kind == .archived, previous.kind == .fresh { return retrievalDate > olderDate }
        return retrievalDate >= olderDate || (kind == .fresh && previous.kind == .archived)
    }

    func preservingNewerElements(from previous: Self) -> Self {
        let oldRecords = Dictionary(previous.records.map { ($0.catalogNumber, $0) }, uniquingKeysWith: { first, _ in first })
        let mergedRecords = records.map { incoming in
            guard let earlier = oldRecords[incoming.catalogNumber], earlier.isValid,
                  let savedEpoch = earlier.elementEpoch else { return incoming }
            if incoming.isValid, let incomingEpoch = incoming.elementEpoch, incomingEpoch >= savedEpoch { return incoming }
            return earlier
        }
        return Self(key: key, category: category, provider: provider, fetchedAt: fetchedAt, kind: kind, records: mergedRecords)
    }
}

struct ApogeeCatalogRecord: Codable, Equatable, Sendable {
    let catalogNumber: Int
    let name: String
    let internationalDesignator: String?
    let epoch: String
    let meanMotion: Double
    let eccentricity: Double
    let inclination: Double
    let ascendingNode: Double
    let periapsisArgument: Double
    let meanAnomaly: Double

    var elementEpoch: Date? { ApogeeCatalogDates.parse(epoch) }

    var isValid: Bool {
        catalogNumber > 0 && !name.isEmpty && name.count <= 120 && meanMotion.isFinite && meanMotion > 0
            && (0 ..< 1).contains(eccentricity) && (0 ... 180).contains(inclination)
            && ascendingNode.isFinite && periapsisArgument.isFinite && meanAnomaly.isFinite
    }

    func orbitalObject(category: ZenithCategory, source: String) -> ZenithObject? {
        guard isValid, let epoch = elementEpoch else { return nil }
        let elements = ZenithElements(
            epoch: epoch,
            semiMajorAxis: ZenithOrbit.semiMajorAxis(revolutionsPerDay: meanMotion),
            eccentricity: eccentricity,
            inclination: inclination,
            ascendingNode: ascendingNode,
            periapsisArgument: periapsisArgument,
            meanAnomaly: meanAnomaly
        )
        return ZenithObject(id: "tle-\(catalogNumber)", name: name, category: category, elements: elements, source: source, catalogNumber: catalogNumber)
    }
}

enum ApogeeCatalogDates {
    static func parse(_ value: String) -> Date? {
        let time = value.contains("T") ? value.split(separator: "T", maxSplits: 1).last ?? "" : ""
        let zoned = time.contains("Z") || time.contains("+") || time.contains("-") ? value : value + "Z"
        let format = Date.ISO8601FormatStyle(includingFractionalSeconds: zoned.contains("."), timeZone: .gmt)
        return try? format.parse(zoned)
    }

    static func string(_ date: Date) -> String {
        Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .gmt).format(date)
    }
}
