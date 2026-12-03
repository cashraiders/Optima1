import Foundation
import Observation

enum VesperTab: String, CaseIterable, Identifiable {
    case explore = "Explore"
    case catalog = "Catalog"
    case lab = "Lab"
    case settings = "Settings"

    var id: Self { self }

    var icon: String {
        switch self {
        case .explore: "globe.americas"
        case .catalog: "square.stack"
        case .lab: "waveform.path.ecg"
        case .settings: "gearshape"
        }
    }
}

enum VesperUnits: String, CaseIterable, Identifiable, Codable {
    case metric = "Metric"
    case imperial = "Imperial"

    var id: Self { self }
    var distanceSymbol: String { self == .metric ? "km" : "mi" }
    var speedSymbol: String { self == .metric ? "km/s" : "mi/s" }

    func distanceValue(_ kilometers: Double) -> Double {
        self == .metric ? kilometers : kilometers / 1.609344
    }

    func speedValue(_ kilometersPerSecond: Double) -> Double {
        distanceValue(kilometersPerSecond)
    }

    func distance(_ kilometers: Double, digits: Int = 0) -> String {
        "\(VesperFormat.number(distanceValue(kilometers), digits: digits)) \(distanceSymbol)"
    }

    func speed(_ kilometersPerSecond: Double, digits: Int = 2) -> String {
        "\(VesperFormat.number(speedValue(kilometersPerSecond), digits: digits)) \(speedSymbol)"
    }

    func physicalKeyDistance(_ kilometers: Double) -> String {
        if abs(kilometers) < 1 {
            let multiplier = self == .metric ? 1000.0 : 3280.839895
            let symbol = self == .metric ? "m" : "ft"
            return "\(VesperFormat.number(kilometers * multiplier, digits: 1)) \(symbol)"
        }
        return distance(kilometers, digits: abs(distanceValue(kilometers)) < 100 ? 2 : 0)
    }
}

enum VesperFormat {
    static let utc = TimeZone(secondsFromGMT: 0)!
    static let english = Locale(identifier: "en_US")

    static func number(_ value: Double, digits: Int = 0) -> String {
        guard value.isFinite else { return "—" }
        return value.formatted(.number.locale(english).precision(.fractionLength(digits)))
    }

    static func ungrouped(_ value: Double, digits: Int = 0) -> String {
        guard value.isFinite else { return "" }
        return value.formatted(.number.locale(english).grouping(.never).precision(.fractionLength(digits)))
    }

    static func degrees(_ value: Double, digits: Int = 1) -> String {
        "\(number(value, digits: digits))°"
    }

    static func latitude(_ value: Double) -> String {
        "\(degrees(abs(value))) \(value >= 0 ? "N" : "S")"
    }

    static func longitude(_ value: Double) -> String {
        "\(degrees(abs(value))) \(value >= 0 ? "E" : "W")"
    }

    static func minutes(_ seconds: Double) -> String {
        "\(number(seconds / 60, digits: 1)) min"
    }

    static func duration(_ interval: TimeInterval) -> String {
        guard interval.isFinite, abs(interval) < Double(Int.max / 2) else { return "—" }
        let seconds = Int(abs(interval).rounded())
        let hours = seconds / 3600
        let minutes = seconds % 3600 / 60
        if hours > 0 { return "\(hours)h \(minutes)m" }
        if minutes > 0 { return "\(minutes)m \(seconds % 60)s" }
        return "\(seconds)s"
    }

    static func elapsed(_ interval: TimeInterval) -> String {
        if abs(interval) < 1 { return "LIVE" }
        return (interval < 0 ? "−" : "+") + duration(interval)
    }

    static func date(_ date: Date, style: String) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = utc
        formatter.locale = english
        formatter.dateFormat = style
        return formatter.string(from: date)
    }

    static func timestamp(_ value: Date) -> String { date(value, style: "MMM d, HH:mm 'UTC'") }
    static func fullDate(_ value: Date) -> String { date(value, style: "MMM d, yyyy · HH:mm 'UTC'") }
    static func day(_ value: Date) -> String { date(value, style: "EEE, MMM d") }
    static func clock(_ value: Date) -> String { date(value, style: "HH:mm:ss") }
    static func shortClock(_ value: Date) -> String { date(value, style: "HH:mm") }

    static func relative(_ value: Date, to reference: Date = .now) -> String {
        let delta = value.timeIntervalSince(reference)
        if abs(delta) < 45 { return "just now" }
        if delta < 0 { return "\(duration(delta)) ago" }
        return "in \(duration(delta))"
    }

    static func decimal(_ input: String) -> Double? {
        let cleaned = input.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }
}

struct VesperObserver: Codable, Equatable, Identifiable, Sendable {
    let name: String
    let latitude: Double
    let longitude: Double
    let elevation: Double
    var id: String { name }

    var location: ZenithLocation {
        ZenithLocation(latitude: latitude, longitude: longitude, altitude: elevation)
    }

    var coordinates: String {
        "\(VesperFormat.latitude(latitude)) · \(VesperFormat.longitude(longitude))"
    }

    static let samples: [Self] = [
        .init(name: "London", latitude: 51.5074, longitude: -0.1278, elevation: 0.011),
        .init(name: "New York", latitude: 40.7128, longitude: -74.0060, elevation: 0.010),
        .init(name: "Cape Canaveral", latitude: 28.5729, longitude: -80.6490, elevation: 0.003),
        .init(name: "Tokyo", latitude: 35.6762, longitude: 139.6503, elevation: 0.040),
        .init(name: "Sydney", latitude: -33.8688, longitude: 151.2093, elevation: 0.058),
        .init(name: "Cape Town", latitude: -33.9249, longitude: 18.4241, elevation: 0.025),
        .init(name: "Quito", latitude: -0.1807, longitude: -78.4678, elevation: 2.850),
        .init(name: "Reykjavík", latitude: 64.1466, longitude: -21.9426, elevation: 0.061)
    ]

    static let initial = samples[0]
}

struct VesperDisplay: Codable, Equatable, Sendable {
    var units = VesperUnits.metric
    var grid = true
    var labels = true
    var atmosphere = true
    var rotation = false
}

struct VesperScenario: Identifiable, Codable, Hashable, Sendable {
    var id: String = UUID().uuidString
    var name: String
    var objects: [ZenithObject]
    var date: Date
    var notes: String = ""

    var objectIDs: [String] { objects.map(\.id) }
}

struct VesperSnapshot: Codable {
    var trackedIDs = ["tle-25544"]
    var selection = "tle-25544"
    var favorites: Set<String> = []
    var custom: [ZenithObject] = []
    var scenarios: [VesperScenario] = []
    var observer = VesperObserver.initial
    var display = VesperDisplay()
    var scenarioObjects: [ZenithObject]?
    var scenarioTime: Date?
}

enum VesperTimelineRate: Int, CaseIterable, Identifiable {
    case realtime = 1
    case minute = 60
    case fiveMinutes = 300
    case hour = 3600

    var id: Self { self }
    var title: String { "\(rawValue)×" }

    func elapsed(for time: TimeInterval) -> TimeInterval { time * Double(rawValue) }
}

@MainActor
@Observable
final class VesperWorkspace {
    nonisolated static let maxTracks = 8
    private static let storageKey = "Vesper.Workspace.v1"
    private static let missionLimit = 50

    private let defaults: UserDefaults
    private var stored: VesperSnapshot
    private(set) var scenarioLibrary: [ZenithObject] = []
    var tab = VesperTab.explore
    var labSelection: VesperTool?
    var labObjectID: String?
    private(set) var date: Date = .now
    private(set) var isLive = true
    private(set) var isPlaying = false
    var rate = VesperTimelineRate.minute
    var banner: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = Self.restore(defaults)
        self.stored = saved
        scenarioLibrary = saved.scenarioObjects ?? []
        if let time = saved.scenarioTime {
            date = time
            isLive = false
        }
    }

    var observer: VesperObserver { stored.observer }
    var display: VesperDisplay { stored.display }
    var selection: String { stored.selection }
    var trackedIDs: [String] { stored.trackedIDs }
    var customObjects: [ZenithObject] { stored.custom }
    var favoriteIDs: Set<String> { stored.favorites }
    var scenarios: [VesperScenario] { stored.scenarios }
    var canAddTrack: Bool { trackedIDs.count < Self.maxTracks }
    var referenceDate: Date { isLive ? .now : date }

    private static func restore(_ defaults: UserDefaults) -> VesperSnapshot {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(VesperSnapshot.self, from: data) else { return VesperSnapshot() }
        return decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(stored) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    func allObjects(_ catalog: [ZenithObject]) -> [ZenithObject] {
        var seen = Set<String>()
        let available = stored.custom + catalog
        let combined = stored.scenarioTime == nil ? available + scenarioLibrary : scenarioLibrary + available
        return combined.filter { seen.insert($0.id).inserted }
    }

    func tracked(in catalog: [ZenithObject]) -> [ZenithObject] {
        let lookup = Dictionary(uniqueKeysWithValues: allObjects(catalog).map { ($0.id, $0) })
        return trackedIDs.compactMap { lookup[$0] }
    }

    func selected(in catalog: [ZenithObject]) -> ZenithObject? {
        tracked(in: catalog).first { $0.id == selection } ?? tracked(in: catalog).first
    }

    func isTracked(_ id: String) -> Bool { trackedIDs.contains(id) }
    func isFavorite(_ id: String) -> Bool { stored.favorites.contains(id) }

    func toggleFavorite(_ id: String) {
        if isFavorite(id) { stored.favorites.remove(id) } else { stored.favorites.insert(id) }
        save()
    }

    @discardableResult
    func track(_ id: String) -> Bool {
        if !isTracked(id) {
            guard canAddTrack else {
                banner = "Your globe is full. Remove a track to add another."
                return false
            }
            stored.trackedIDs.append(id)
        }
        stored.selection = id
        save()
        return true
    }

    func showOnGlobe(_ id: String) {
        guard track(id) else { return }
        tab = .explore
    }

    func select(_ id: String) {
        guard isTracked(id) else { return }
        stored.selection = id
        save()
    }

    func removeTrack(_ id: String) {
        stored.trackedIDs.removeAll { $0 == id }
        if selection == id { stored.selection = stored.trackedIDs.first ?? "" }
        save()
    }

    func addObject(_ object: ZenithObject, track shouldTrack: Bool = true) {
        if let index = stored.custom.firstIndex(where: { $0.id == object.id }) {
            stored.custom[index] = object
        } else {
            stored.custom.insert(object, at: 0)
        }
        if let index = scenarioLibrary.firstIndex(where: { $0.id == object.id }) {
            scenarioLibrary[index] = object
            stored.scenarioObjects = scenarioLibrary
        }
        if shouldTrack && (canAddTrack || isTracked(object.id)) {
            _ = track(object.id)
        } else {
            save()
        }
    }

    func removeObject(_ id: String) {
        stored.custom.removeAll { $0.id == id }
        scenarioLibrary.removeAll { $0.id == id }
        stored.scenarioObjects = scenarioLibrary
        stored.favorites.remove(id)
        removeTrack(id)
    }

    @discardableResult
    func saveScenario(_ scenario: VesperScenario) -> Bool {
        if let index = stored.scenarios.firstIndex(where: { $0.id == scenario.id }) {
            stored.scenarios[index] = scenario
        } else {
            guard stored.scenarios.count < Self.missionLimit else {
                banner = "Delete a saved scenario before adding another."
                return false
            }
            stored.scenarios.insert(scenario, at: 0)
        }
        save()
        return true
    }

    func removeScenario(_ id: String) {
        stored.scenarios.removeAll { $0.id == id }
        save()
    }

    func openScenario(_ scenario: VesperScenario) {
        scenarioLibrary = scenario.objects
        stored.scenarioObjects = scenario.objects
        stored.scenarioTime = scenario.date
        stored.trackedIDs = Array(scenario.objectIDs.prefix(Self.maxTracks))
        stored.selection = stored.trackedIDs.first ?? ""
        setDate(scenario.date)
        tab = .explore
        save()
    }

    func setObserver(_ value: VesperObserver) {
        stored.observer = value
        save()
    }

    func setDisplay<Value>(_ key: WritableKeyPath<VesperDisplay, Value>, to value: Value) {
        stored.display[keyPath: key] = value
        save()
    }

    func displayBinding<Value>(_ key: WritableKeyPath<VesperDisplay, Value>) -> Value {
        stored.display[keyPath: key]
    }

    func setDate(_ value: Date) {
        date = value
        isLive = false
        isPlaying = false
    }

    func jump(_ seconds: TimeInterval) {
        setDate(date.addingTimeInterval(seconds))
    }

    func goLive(at now: Date = .now) {
        if stored.scenarioTime != nil {
            stored.scenarioTime = nil
            save()
        }
        date = now
        isLive = true
        isPlaying = false
    }

    func togglePlayback() {
        if isPlaying {
            isPlaying = false
        } else {
            isLive = false
            isPlaying = true
        }
    }

    func updateClock(at now: Date, delta: TimeInterval) {
        if isLive { date = now }
        if isPlaying { date = date.addingTimeInterval(rate.elapsed(for: delta)) }
    }

    func showEncounter(first: ZenithObject, second: ZenithObject, at date: Date) {
        let pair = [first.id, second.id]
        let additions = pair.filter { !isTracked($0) }
        guard stored.trackedIDs.count + additions.count <= Self.maxTracks else {
            banner = "Remove a track to make room for both encounter objects."
            return
        }
        stored.trackedIDs.append(contentsOf: additions)
        stored.selection = first.id
        setDate(date)
        tab = .explore
        save()
    }

    func openTool(_ tool: VesperTool, for objectID: String? = nil) {
        tab = .lab
        labSelection = tool
        labObjectID = objectID
    }

    func dismissBanner() { banner = nil }
}

extension ZenithCategory {
    var vesperTitle: String {
        switch self {
        case .station: "Station"
        case .satellite: "Satellite"
        case .debris: "Debris"
        case .custom: "Virtual"
        @unknown default: "Object"
        }
    }

    var vesperIcon: String {
        switch self {
        case .station: "satellite.fill"
        case .satellite: "satellite"
        case .debris: "sparkle"
        case .custom: "cube.transparent"
        @unknown default: "circle.dashed"
        }
    }
}
