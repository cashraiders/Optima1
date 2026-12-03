import Foundation

struct ZenithExerciseScenario: Hashable, Sendable {
    let date: Date
    let objects: [ZenithObject]
    let notes: String

    func shortestPeriod() -> Double? { objects.map(\.elements.period).min() }
    func longestPeriod() -> Double? { objects.map(\.elements.period).max() }
}

enum ZenithExercise: String, CaseIterable, Identifiable, Sendable {
    case debris = "Debris encounter"
    case coverage = "Polar and equatorial"
    case ellipse = "Highly elliptical orbit"
    case navigation = "Navigation constellation"

    var id: Self { self }

    var icon: String {
        switch self {
        case .debris: "scope"
        case .coverage: "globe.americas"
        case .ellipse: "oval"
        case .navigation: "dot.radiowaves.left.and.right"
        }
    }

    var summary: String {
        switch self {
        case .debris: "Two low orbits pass about 400 meters apart in about 20 minutes."
        case .coverage: "Compare where a polar spacecraft and a geostationary spacecraft can see Earth."
        case .ellipse: "Follow the speed change of a spacecraft on a long, inclined orbit."
        case .navigation: "Inspect four spacecraft in two circular navigation planes."
        }
    }

    func scenario(at date: Date) -> ZenithExerciseScenario {
        let objects: [ZenithObject]
        switch self {
        case .debris: objects = debrisEncounter(at: date)
        case .coverage: objects = coveragePair(at: date)
        case .ellipse: objects = ellipticalPair(at: date)
        case .navigation: objects = constellation(at: date)
        }
        return ZenithExerciseScenario(date: date, objects: objects, notes: summary)
    }

    private func debrisEncounter(at date: Date) -> [ZenithObject] {
        let craft = crossingOrbit(name: "Survey vehicle", altitude: 440, inclination: 46, at: date)
        var debris = crossingOrbit(name: "Practice fragment", altitude: 440.4, inclination: 72, at: date)
        debris.category = .debris
        debris.source = "Simulated debris"
        return [craft, debris]
    }

    private func crossingOrbit(name: String, altitude: Double, inclination: Double, at date: Date) -> ZenithObject {
        var elements = ZenithElements.apsides(
            perigee: altitude, apogee: altitude, inclination: inclination,
            ascendingNode: 0, periapsisArgument: 0, meanAnomaly: 0, epoch: date
        )
        elements.meanAnomaly = ZenithUnits.degreesWrapped(-ZenithUnits.degrees(1_200 * elements.meanMotion))
        return .virtual(name: name, elements: elements)
    }

    private func coveragePair(at date: Date) -> [ZenithObject] {
        let polar = ZenithObject.virtual(name: "Polar mapper", elements: ZenithPreset.polar.elements(at: date))
        var stationary = ZenithPreset.geostationary.elements(at: date)
        stationary.ascendingNode = 0
        stationary.meanAnomaly = ZenithUnits.degreesWrapped(ZenithUnits.degrees(ZenithEarth.siderealAngle(at: date)))
        return [polar, .virtual(name: "Equatorial relay", elements: stationary)]
    }

    private func ellipticalPair(at date: Date) -> [ZenithObject] {
        let elliptical = ZenithObject.virtual(name: "Molniya demonstrator", elements: ZenithPreset.elliptical.elements(at: date))
        return [elliptical, .virtual(name: "Circular reference", elements: ZenithPreset.low.elements(at: date))]
    }

    private func constellation(at date: Date) -> [ZenithObject] {
        (0..<4).map { index in
            var elements = ZenithPreset.navigation.elements(at: date)
            elements.ascendingNode = index < 2 ? 30 : 145
            elements.meanAnomaly = Double(index) * 105
            return .virtual(name: "Navigation \(index + 1)", elements: elements)
        }
    }
}
