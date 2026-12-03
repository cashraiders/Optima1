import Foundation

enum ZenithCategory: String, CaseIterable, Codable, Hashable, Sendable {
    case station
    case satellite
    case debris
    case custom

    var title: String {
        switch self {
        case .station: "Station"
        case .satellite: "Satellite"
        case .debris: "Debris"
        case .custom: "Virtual"
        }
    }

    var symbol: String {
        switch self {
        case .station: "building.2"
        case .satellite: "antenna.radiowaves.left.and.right"
        case .debris: "sparkles"
        case .custom: "cube"
        }
    }
}

struct ZenithElements: Codable, Hashable, Sendable {
    var epoch: Date
    var semiMajorAxis: Double
    var eccentricity: Double
    var inclination: Double
    var ascendingNode: Double
    var periapsisArgument: Double
    var meanAnomaly: Double

    var period: Double { ZenithOrbit.period(semiMajorAxis: semiMajorAxis) }
    var semiMinorAxis: Double { semiMajorAxis * eccentricityFactor }
    var eccentricityFactor: Double { sqrt(1 - eccentricity * eccentricity) }
    var semiLatusRectum: Double { semiMajorAxis * (1 - eccentricity * eccentricity) }
    var perigeeRadius: Double { semiMajorAxis * (1 - eccentricity) }
    var apogeeRadius: Double { semiMajorAxis * (1 + eccentricity) }
    var perigeeAltitude: Double { perigeeRadius - ZenithEarth.meanRadius }
    var apogeeAltitude: Double { apogeeRadius - ZenithEarth.meanRadius }
    var specificEnergy: Double { -ZenithEarth.gravitationalParameter / (2 * semiMajorAxis) }
    var specificAngularMomentum: Double { sqrt(ZenithEarth.gravitationalParameter * semiLatusRectum) }
    var meanMotion: Double { ZenithUnits.twoPi / period }
    var revolutionsPerDay: Double { ZenithUnits.revolutionsPerDay(period) }
    var isRetrograde: Bool { inclination > 90 }
    var isCircular: Bool { eccentricity < 1e-5 }

    var isValid: Bool {
        epoch.timeIntervalSinceReferenceDate.isFinite &&
            semiMajorAxis.isFinite && semiMajorAxis >= ZenithEarth.meanRadius && period.isFinite &&
            eccentricity.isFinite && (0..<1).contains(eccentricity) &&
            inclination.isFinite && (0...180).contains(inclination) &&
            ascendingNode.isFinite && periapsisArgument.isFinite && meanAnomaly.isFinite &&
            perigeeRadius >= ZenithEarth.polarRadius
    }

    func withEpoch(_ epoch: Date) -> Self {
        var copy = self
        copy.meanAnomaly = ZenithUnits.degreesWrapped(ZenithUnits.degrees(anomaly(at: epoch)))
        copy.epoch = epoch
        return copy
    }

    func anomaly(at date: Date) -> Double {
        ZenithUnits.radiansWrapped(ZenithUnits.radians(meanAnomaly) + date.timeIntervalSince(epoch) * meanMotion)
    }

    func trueAnomaly(at date: Date) -> Double {
        let eccentric = ZenithOrbit.eccentricAnomaly(meanAnomaly: anomaly(at: date), eccentricity: eccentricity)
        return ZenithOrbit.trueAnomaly(eccentricAnomaly: eccentric, eccentricity: eccentricity)
    }

    func radius(atTrueAnomaly radians: Double) -> Double { semiLatusRectum / (1 + eccentricity * cos(radians)) }

    func forecastStep() -> TimeInterval {
        let perigeeAngularRate = specificAngularMomentum / ZenithUnits.square(perigeeRadius)
        return min(period / 160, ZenithUnits.twoPi / (120 * perigeeAngularRate), 60)
    }
    func epochAge(at date: Date) -> TimeInterval { date.timeIntervalSince(epoch) }

    func normalized() -> Self {
        let eccentricity = ZenithUnits.limit(eccentricity.isFinite ? eccentricity : 0, to: 0...0.999)
        let minimumAxis = ZenithEarth.meanRadius / (1 - eccentricity)
        let resolvedAxis = semiMajorAxis.isFinite && period.isFinite ? max(minimumAxis, semiMajorAxis) : minimumAxis + 400
        return Self(
            epoch: epoch.timeIntervalSinceReferenceDate.isFinite ? epoch : ZenithCatalog.exampleEpoch,
            semiMajorAxis: resolvedAxis,
            eccentricity: eccentricity,
            inclination: ZenithUnits.limit(inclination.isFinite ? inclination : 0, to: 0...180),
            ascendingNode: ZenithUnits.degreesWrapped(ascendingNode.isFinite ? ascendingNode : 0),
            periapsisArgument: ZenithUnits.degreesWrapped(periapsisArgument.isFinite ? periapsisArgument : 0),
            meanAnomaly: ZenithUnits.degreesWrapped(meanAnomaly.isFinite ? meanAnomaly : 0)
        )
    }

    static func apsides(
        perigee: Double, apogee: Double, inclination: Double, ascendingNode: Double,
        periapsisArgument: Double, meanAnomaly: Double, epoch: Date
    ) -> Self {
        let lowerRadius = ZenithEarth.meanRadius + perigee
        let upperRadius = ZenithEarth.meanRadius + apogee
        return Self(
            epoch: epoch,
            semiMajorAxis: (lowerRadius + upperRadius) / 2,
            eccentricity: (upperRadius - lowerRadius) / (upperRadius + lowerRadius),
            inclination: inclination,
            ascendingNode: ascendingNode,
            periapsisArgument: periapsisArgument,
            meanAnomaly: meanAnomaly
        )
    }
}

struct ZenithObject: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var name: String
    var category: ZenithCategory
    var elements: ZenithElements
    var source: String
    var catalogNumber: Int?

    var catalogLabel: String? { catalogNumber.map { "NORAD \($0)" } }
    var regime: ZenithRegime { ZenithRegime.classify(elements) }

    static func virtual(name: String, elements: ZenithElements, id: String = UUID().uuidString) -> Self {
        Self(id: id, name: name.trimmingCharacters(in: .whitespacesAndNewlines), category: .custom,
             elements: elements, source: "Virtual spacecraft", catalogNumber: nil)
    }

    func matching(_ query: String) -> Bool {
        let terms = query.split(whereSeparator: \.isWhitespace)
        let text = [name, source, category.title, catalogLabel ?? "", catalogAliases()]
            .joined(separator: " ")
        return terms.allSatisfy { text.localizedStandardContains($0) }
    }

    private func catalogAliases() -> String {
        switch catalogNumber {
        case 25_544: "International Space Station ISS Zarya"
        case 20_580: "Hubble Space Telescope HST"
        case 48_274: "Tiangong Tianhe Chinese Space Station CSS"
        case 37_849: "Suomi National Polar-orbiting Partnership"
        case 43_013: "NOAA 20 JPSS-1"
        case 49_260: "Landsat 9"
        default: ""
        }
    }

    func renamed(_ name: String) -> Self {
        var copy = self
        copy.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return copy
    }

    func updating(_ elements: ZenithElements) -> Self {
        var copy = self
        copy.elements = elements
        return copy
    }

    func virtualCopy(named name: String, at date: Date) -> Self {
        .virtual(name: name, elements: elements.withEpoch(date))
    }
}

enum ZenithRegime: String, Codable, Hashable, Sendable {
    case low = "Low Earth orbit"
    case medium = "Medium Earth orbit"
    case geosynchronous = "Geosynchronous orbit"
    case high = "High Earth orbit"
    case elliptical = "Highly elliptical orbit"

    static func classify(_ elements: ZenithElements) -> Self {
        if elements.eccentricity >= 0.25 && elements.apogeeAltitude > 2_000 { return .elliptical }
        if abs(elements.period - ZenithEarth.siderealDay) < 1_200 { return .geosynchronous }
        if elements.apogeeAltitude < 2_000 { return .low }
        if elements.semiMajorAxis < 42_000 { return .medium }
        return .high
    }
}

enum ZenithPreset: String, CaseIterable, Identifiable, Sendable {
    case low = "Low Earth orbit"
    case polar = "Polar coverage"
    case navigation = "Navigation orbit"
    case geostationary = "Geostationary"
    case elliptical = "Molniya orbit"
    case retrograde = "Retrograde orbit"

    var id: String { rawValue }

    func elements(at date: Date) -> ZenithElements {
        let shape = apsides()
        return .apsides(perigee: shape.perigee, apogee: shape.apogee, inclination: shape.inclination,
                        ascendingNode: 30, periapsisArgument: shape.argument, meanAnomaly: 0, epoch: date)
    }

    func makeObject(at date: Date) -> ZenithObject { .virtual(name: rawValue, elements: elements(at: date)) }

    private func apsides() -> (perigee: Double, apogee: Double, inclination: Double, argument: Double) {
        switch self {
        case .low: (420, 430, 51.6, 12)
        case .polar: (700, 720, 90, 0)
        case .navigation: (20_180, 20_220, 55, 0)
        case .geostationary: (35_793, 35_793, 0, 0)
        case .elliptical: (600, 39_710, 63.4, 270)
        case .retrograde: (500, 510, 150, 120)
        }
    }
}

enum ZenithCatalog {
    static let exampleEpoch = Date(timeIntervalSince1970: 1_767_225_600)
    static let defaultID = "tle-25544"

    static let bundled: [ZenithObject] = [
        sample(25544, "ISS (ZARYA)", .station, 6_792, 0.0007, 51.64, 92, 174, 18),
        sample(48274, "TIANGONG", .station, 6_767, 0.0006, 41.47, 31, 113, 117),
        sample(20580, "HUBBLE", .satellite, 6_896, 0.0003, 28.47, 183, 94, 47),
        sample(33591, "NOAA 19", .satellite, 7_230, 0.0015, 99.12, 278, 62, 275),
        sample(49260, "LANDSAT 9", .satellite, 7_086, 0.0002, 98.21, 164, 93, 30),
        sample(44713, "STARLINK-1007", .satellite, 6_920, 0.0004, 53.05, 42, 81, 199),
        sample(43013, "NOAA 20", .satellite, 7_198, 0.0002, 98.74, 206, 180, 39),
        sample(37849, "SUOMI NPP", .satellite, 7_199, 0.0001, 98.72, 243, 16, 261),
        sample(28654, "NOAA 18", .satellite, 7_230, 0.0014, 98.98, 125, 147, 13),
        sample(39166, "GPS BIIF-4", .satellite, 26_560, 0.003, 55, 207, 81, 245),
        sample(41866, "GOES 16", .satellite, 42_164, 0.0002, 0.06, 72, 18, 230),
        sample(43226, "GOES 17", .satellite, 42_165, 0.0003, 0.48, 341, 201, 150),
        sample(31698, "FENGYUN 1C DEB", .debris, 7_240, 0.013, 99.15, 59, 238, 122),
        sample(33757, "COSMOS 2251 DEB", .debris, 7_170, 0.009, 74.06, 145, 302, 41),
        sample(33884, "IRIDIUM 33 DEB", .debris, 7_146, 0.006, 86.36, 229, 13, 156),
        sample(35120, "SL-16 DEB", .debris, 7_215, 0.003, 71.01, 20, 131, 217)
    ]

    static var defaultObject: ZenithObject { bundled.first { $0.id == defaultID } ?? bundled[0] }

    static func identifier(for catalogNumber: Int) -> String { "tle-\(catalogNumber)" }

    static func filtered(_ objects: [ZenithObject], query: String, category: ZenithCategory?) -> [ZenithObject] {
        objects.filter { object in
            (category == nil || object.category == category) && object.matching(query)
        }
    }

    static func merged(primary: [ZenithObject], fallback: [ZenithObject]) -> [ZenithObject] {
        var seen: Set<String> = []
        return (primary + fallback).filter { seen.insert($0.id).inserted }
    }

    static func grouped(_ objects: [ZenithObject]) -> [ZenithCategory: [ZenithObject]] {
        Dictionary(grouping: objects, by: \.category)
    }

    static func sortedByName(_ objects: [ZenithObject]) -> [ZenithObject] {
        objects.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func sample(
        _ number: Int, _ name: String, _ category: ZenithCategory, _ axis: Double,
        _ eccentricity: Double, _ inclination: Double, _ node: Double, _ periapsis: Double, _ anomaly: Double
    ) -> ZenithObject {
        ZenithObject(
            id: identifier(for: number), name: name, category: category,
            elements: ZenithElements(epoch: exampleEpoch, semiMajorAxis: axis, eccentricity: eccentricity,
                                     inclination: inclination, ascendingNode: node,
                                     periapsisArgument: periapsis, meanAnomaly: anomaly),
            source: "Offline example", catalogNumber: number
        )
    }
}

enum ZenithTLE {
    private static let alpha5 = "ABCDEFGHJKLMNPQRSTUVWXYZ"

    static func parse(_ text: String, category: ZenithCategory = .satellite, source: String = "CelesTrak") -> [ZenithObject] {
        let lines = text.replacingOccurrences(of: "\u{feff}", with: "")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var previousName: String?
        var firstLine: String?
        var parsed: [ZenithObject] = []
        for line in lines {
            if line.hasPrefix("1 ") {
                firstLine = line
            } else if line.hasPrefix("2 ") {
                if let firstLine, let object = decode(name: previousName, first: firstLine, second: line,
                                                      category: category, source: source) {
                    parsed.append(object)
                }
                previousName = nil
                firstLine = nil
            } else {
                previousName = line.hasPrefix("0 ") ? String(line.dropFirst(2)) : line
                firstLine = nil
            }
        }
        return ZenithCatalog.merged(primary: parsed, fallback: [])
    }

    static func checksum(for line: String) -> Int {
        line.utf8.prefix(68).reduce(0) { sum, byte in
            switch byte {
            case 45: sum + 1
            case 48...57: sum + Int(byte - 48)
            default: sum
            }
        } % 10
    }

    static func hasValidChecksum(_ line: String) -> Bool {
        let bytes = Array(line.utf8)
        guard bytes.count >= 69, (48...57).contains(bytes[68]) else { return false }
        return Int(bytes[68] - 48) == checksum(for: line)
    }

    static func catalogNumber(from field: String) -> Int? {
        if let number = Int(field) { return number > 0 ? number : nil }
        guard field.count == 5, let prefix = field.first,
              let index = alpha5.firstIndex(of: prefix), let remainder = Int(field.dropFirst()), remainder >= 0 else { return nil }
        return (10 + alpha5.distance(from: alpha5.startIndex, to: index)) * 10_000 + remainder
    }

    static func epoch(year: Int, day: Double) -> Date? {
        guard (0...99).contains(year), day.isFinite else { return nil }
        let fourDigitYear = year >= 57 ? 1900 + year : 2000 + year
        let leap = fourDigitYear.isMultiple(of: 4) &&
            (!fourDigitYear.isMultiple(of: 100) || fourDigitYear.isMultiple(of: 400))
        guard (1..<(leap ? 367 : 366)).contains(day) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let start = calendar.date(from: DateComponents(year: fourDigitYear, month: 1, day: 1))
        return start?.addingTimeInterval((day - 1) * ZenithUnits.secondsPerDay)
    }

    private static func decode(
        name: String?, first: String, second: String, category: ZenithCategory, source: String
    ) -> ZenithObject? {
        let firstBytes = Array(first.utf8)
        let secondBytes = Array(second.utf8)
        guard firstBytes.count >= 69, secondBytes.count >= 69,
              hasValidChecksum(first), hasValidChecksum(second),
              let number = catalogNumber(from: field(2..<7, in: firstBytes)),
              number == catalogNumber(from: field(2..<7, in: secondBytes)),
              let year = Int(field(18..<20, in: firstBytes)),
              let day = Double(field(20..<32, in: firstBytes)), let date = epoch(year: year, day: day),
              let inclination = Double(field(8..<16, in: secondBytes)),
              let node = Double(field(17..<25, in: secondBytes)),
              let eccentricity = Double("0." + field(26..<33, in: secondBytes)),
              let periapsis = Double(field(34..<42, in: secondBytes)),
              let anomaly = Double(field(43..<51, in: secondBytes)),
              let motion = Double(field(52..<63, in: secondBytes)), motion > 0 else { return nil }
        let elements = ZenithElements(
            epoch: date, semiMajorAxis: ZenithOrbit.semiMajorAxis(revolutionsPerDay: motion),
            eccentricity: eccentricity, inclination: inclination, ascendingNode: node,
            periapsisArgument: periapsis, meanAnomaly: anomaly
        )
        guard elements.isValid else { return nil }
        return ZenithObject(id: ZenithCatalog.identifier(for: number), name: name ?? "NORAD \(number)",
                            category: category, elements: elements, source: source, catalogNumber: number)
    }

    private static func field(_ range: Range<Int>, in line: [UInt8]) -> String {
        String(decoding: line[range], as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }
}
