import Foundation

struct ApogeePublicFeed: Sendable {
    let key: String
    let category: String
    let parameter: String
    let value: String
    let limit: Int

    static let curated = [
        Self(key: "stations", category: "station", parameter: "GROUP", value: "stations", limit: 30),
        Self(key: "hubble", category: "satellite", parameter: "CATNR", value: "20580", limit: 1),
        Self(key: "weather", category: "satellite", parameter: "GROUP", value: "weather", limit: 90),
        Self(key: "gps", category: "satellite", parameter: "GROUP", value: "gps-ops", limit: 40),
        Self(key: "debris", category: "debris", parameter: "GROUP", value: "cosmos-2251-debris", limit: 100)
    ]

    static func lookup(_ number: Int) -> Self {
        Self(key: "norad-\(number)", category: "satellite", parameter: "CATNR", value: String(number), limit: 1)
    }

    var url: URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "celestrak.org"
        components.path = "/NORAD/elements/gp.php"
        components.queryItems = [URLQueryItem(name: parameter, value: value), URLQueryItem(name: "FORMAT", value: "csv")]
        return components.url
    }

    func request() throws -> URLRequest {
        guard let url else { throw ApogeeNetworkError.invalidURL }
        var request = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 10)
        request.setValue("text/csv", forHTTPHeaderField: "Accept")
        request.setValue("OrbitalLab-iOS/1.0", forHTTPHeaderField: "User-Agent")
        return request
    }

    func decode(_ data: Data, at date: Date) throws -> ApogeeCatalogFeed {
        guard let text = String(data: data, encoding: .utf8) else { throw ApogeeNetworkError.unexpectedPayload }
        var parser = ApogeeCSVReader()
        let rows = try parser.parse(text)
        guard let header = rows.first else { throw ApogeeNetworkError.unexpectedPayload }
        let columns = ApogeeCSVColumns(header)
        var ids: Set<Int> = []
        let records = rows.dropFirst().compactMap { row -> ApogeeCatalogRecord? in
            guard let record = columns.record(in: row), accepts(record), ids.insert(record.catalogNumber).inserted else { return nil }
            return record
        }
        guard !records.isEmpty else { throw ApogeeNetworkError.unexpectedPayload }
        return ApogeeCatalogFeed(
            key: key,
            category: category,
            provider: "CelesTrak",
            fetchedAt: ApogeeCatalogDates.string(date),
            kind: .fresh,
            records: sampled(records)
        )
    }

    private func accepts(_ record: ApogeeCatalogRecord) -> Bool {
        category != "debris" || record.name.contains(" DEB")
    }

    private func sampled(_ records: [ApogeeCatalogRecord]) -> [ApogeeCatalogRecord] {
        guard records.count > limit else { return records }
        guard limit > 1 else { return Array(records.prefix(limit)) }
        return (0 ..< limit).map { index in
            records[index * (records.count - 1) / (limit - 1)]
        }
    }
}

struct ApogeeCSVColumns {
    private let indices: [String: Int]

    init(_ header: [String]) {
        indices = Dictionary(header.enumerated().map { offset, name in
            (name.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\u{FEFF}", with: ""), offset)
        }, uniquingKeysWith: { first, _ in first })
    }

    func string(_ key: String, in row: [String]) -> String? {
        guard let index = indices[key], row.indices.contains(index) else { return nil }
        let value = row[index].trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    func number(_ key: String, in row: [String]) -> Double? {
        guard let field = string(key, in: row), let number = Double(field), number.isFinite else { return nil }
        return number
    }

    func record(in row: [String]) -> ApogeeCatalogRecord? {
        guard let idString = string("NORAD_CAT_ID", in: row), let id = Int(idString),
              let name = string("OBJECT_NAME", in: row), let epoch = string("EPOCH", in: row),
              let meanMotion = number("MEAN_MOTION", in: row), let eccentricity = number("ECCENTRICITY", in: row),
              let inclination = number("INCLINATION", in: row), let ascendingNode = number("RA_OF_ASC_NODE", in: row),
              let periapsisArgument = number("ARG_OF_PERICENTER", in: row), let meanAnomaly = number("MEAN_ANOMALY", in: row)
        else { return nil }
        let record = ApogeeCatalogRecord(
            catalogNumber: id, name: name, internationalDesignator: string("OBJECT_ID", in: row), epoch: epoch,
            meanMotion: meanMotion, eccentricity: eccentricity, inclination: inclination,
            ascendingNode: ascendingNode, periapsisArgument: periapsisArgument, meanAnomaly: meanAnomaly
        )
        return record.isValid ? record : nil
    }
}

struct ApogeeCSVReader {
    private var rows: [[String]] = []
    private var row: [String] = []
    private var field: [UInt8] = []
    private var quoted = false

    mutating func parse(_ text: String) throws -> [[String]] {
        let bytes = Array(text.utf8)
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            switch (byte, quoted) {
            case (34, true) where index + 1 < bytes.count && bytes[index + 1] == 34:
                field.append(34)
                index += 1
            case (34, _):
                quoted.toggle()
            case (44, false):
                commitField()
            case (13, false), (10, false):
                commitRow()
                if byte == 13 && index + 1 < bytes.count && bytes[index + 1] == 10 { index += 1 }
            default:
                field.append(byte)
            }
            index += 1
        }
        guard !quoted else { throw ApogeeNetworkError.unexpectedPayload }
        commitRow()
        return rows
    }

    private mutating func commitField() {
        row.append(String(decoding: field, as: UTF8.self))
        field.removeAll(keepingCapacity: true)
    }

    private mutating func commitRow() {
        commitField()
        if row.contains(where: { !$0.isEmpty }) { rows.append(row) }
        row.removeAll(keepingCapacity: true)
    }
}
