import Foundation

struct ZenithApproach: Identifiable, Hashable, Sendable {
    let firstID: String
    let secondID: String
    let date: Date
    let distance: Double
    let relativeSpeed: Double
    let firstPosition: ZenithVector
    let secondPosition: ZenithVector
    let altitude: Double
    let separationRate: Double

    var id: String { "\(firstID)-\(secondID)-\(date.timeIntervalSinceReferenceDate)" }
    var timeToCrossPerKilometer: Double? { relativeSpeed > 0 ? 1 / relativeSpeed : nil }

    func isWithin(_ threshold: Double) -> Bool { distance <= max(0, threshold) }
    func timeUntil(from date: Date) -> TimeInterval { self.date.timeIntervalSince(date) }
}

struct ZenithCollision: Identifiable, Hashable, Sendable {
    let approach: ZenithApproach
    let objectName: String
    let targetName: String
    let threshold: Double

    var id: String { approach.id }
    var targetID: String { approach.secondID }
    var withinThreshold: Bool { approach.isWithin(threshold) }
    var margin: Double { approach.distance - threshold }

    func energy(firstMass: Double, secondMass: Double) -> Double? {
        ZenithImpact.reducedKineticEnergy(firstMass: firstMass, secondMass: secondMass, relativeSpeed: approach.relativeSpeed)
    }

    func overlaps(firstRadiusMeters: Double, secondRadiusMeters: Double) -> Bool {
        approach.isWithin(ZenithImpact.contactDistance(firstRadiusMeters: firstRadiusMeters, secondRadiusMeters: secondRadiusMeters))
    }
}

struct ZenithPass: Identifiable, Hashable, Sendable {
    let rise: Date
    let peak: Date
    let set: Date
    let maximumElevation: Double
    let minimumRange: Double
    let riseAzimuth: Double
    let peakAzimuth: Double
    let setAzimuth: Double
    let beganBeforeWindow: Bool
    let endsAfterWindow: Bool

    var id: Date { rise }
    var duration: TimeInterval { max(0, set.timeIntervalSince(rise)) }

    func contains(_ date: Date) -> Bool { rise <= date && date <= set }
    func begins(in seconds: TimeInterval, from date: Date) -> Bool {
        (0...max(0, seconds)).contains(rise.timeIntervalSince(date))
    }
}

struct ZenithObserverSite: Identifiable, Hashable, Sendable {
    let name: String
    let location: ZenithLocation

    var id: String { name }

    static let presets: [Self] = [
        Self(name: "Greenwich", location: ZenithLocation(latitude: 51.4779, longitude: 0, altitude: 0.046)),
        Self(name: "Cape Canaveral", location: ZenithLocation(latitude: 28.3968, longitude: -80.6057, altitude: 0.003)),
        Self(name: "Goldstone", location: ZenithLocation(latitude: 35.4267, longitude: -116.89, altitude: 0.983)),
        Self(name: "Canberra", location: ZenithLocation(latitude: -35.3983, longitude: 148.9819, altitude: 0.691)),
        Self(name: "Tokyo", location: ZenithLocation(latitude: 35.6762, longitude: 139.6503, altitude: 0.04)),
        Self(name: "São Paulo", location: ZenithLocation(latitude: -23.55, longitude: -46.6333, altitude: 0.76)),
        Self(name: "Cape Town", location: ZenithLocation(latitude: -33.9249, longitude: 18.4241, altitude: 0.025)),
        Self(name: "Madrid", location: ZenithLocation(latitude: 40.4272, longitude: -4.2507, altitude: 0.731))
    ]

    func distance(to location: ZenithLocation) -> Double { self.location.surfaceDistance(to: location) }

    static func nearest(to location: ZenithLocation) -> Self? {
        presets.min { $0.distance(to: location) < $1.distance(to: location) }
    }
}

private struct ZenithSearchWindow {
    let origin: Date
    let duration: Double
    let segments: Int

    init(origin: Date, duration: Double, idealStep: Double) {
        self.origin = origin
        self.duration = duration.isFinite ? max(0, duration) : 0
        let step = idealStep.isFinite ? max(1, idealStep) : 30
        segments = Int(ZenithUnits.limit(ceil(self.duration / step), to: 1...24_000))
    }

    func offset(at index: Int) -> Double { duration * (Double(index) / Double(segments)) }
    func date(at offset: Double) -> Date { origin.addingTimeInterval(offset) }
}

private enum ZenithSearch {
    static func minimize(from lower: Double, to upper: Double, evaluate: (Double) -> Double) -> Double {
        let precision = 1e-7
        guard upper - lower > precision else { return (lower + upper) / 2 }
        let ratio = (sqrt(5.0) - 1) / 2
        var left = lower
        var right = upper
        var first = right - (right - left) * ratio
        var second = left + (right - left) * ratio
        var firstValue = evaluate(first)
        var secondValue = evaluate(second)
        for _ in 0..<64 {
            if right - left <= precision { break }
            if firstValue <= secondValue {
                right = second
                second = first
                secondValue = firstValue
                first = right - (right - left) * ratio
                firstValue = evaluate(first)
            } else {
                left = first
                first = second
                firstValue = secondValue
                second = left + (right - left) * ratio
                secondValue = evaluate(second)
            }
        }
        return firstValue <= secondValue ? first : second
    }

    static func crossing(from lower: Double, to upper: Double, evaluate: (Double) -> Double) -> Double {
        var left = lower
        var right = upper
        let initialValue = evaluate(left)
        if initialValue == 0 { return left }
        if evaluate(right) == 0 { return right }
        for _ in 0..<32 {
            if right - left < 0.1 { break }
            let midpoint = (left + right) / 2
            if (evaluate(midpoint) > 0) == (initialValue > 0) {
                left = midpoint
            } else {
                right = midpoint
            }
        }
        return (left + right) / 2
    }

    static func minima(in window: ZenithSearchWindow, evaluate: (Double) -> Double) -> [Double] {
        guard window.duration > 0 else { return [0] }
        var results = [0.0]
        var previous = evaluate(0)
        var current = evaluate(window.offset(at: 1))
        appendInteriorMinimum(from: 0, to: window.offset(at: 1), evaluate: evaluate, results: &results)
        for index in 1..<window.segments {
            let next = evaluate(window.offset(at: index + 1))
            if current <= previous, current <= next, current < previous || current < next {
                let refined = minimize(from: window.offset(at: index - 1), to: window.offset(at: index + 1), evaluate: evaluate)
                results.append(refined)
            }
            previous = current
            current = next
        }
        if window.segments > 1 {
            appendInteriorMinimum(from: window.offset(at: window.segments - 1), to: window.duration,
                                  evaluate: evaluate, results: &results)
        }
        return distinctMinima(results, evaluate: evaluate) + [window.duration]
    }

    private static func appendInteriorMinimum(from lower: Double, to upper: Double, evaluate: (Double) -> Double,
                                              results: inout [Double]) {
        let candidate = minimize(from: lower, to: upper, evaluate: evaluate)
        if candidate - lower > 1e-5, upper - candidate > 1e-5, evaluate(candidate) < min(evaluate(lower), evaluate(upper)) {
            results.append(candidate)
        }
    }

    private static func distinctMinima(_ candidates: [Double], evaluate: (Double) -> Double) -> [Double] {
        var result: [Double] = []
        for offset in candidates.sorted() {
            if let previous = result.last, previous > 0, offset - previous < 1e-5 {
                if evaluate(offset) < evaluate(previous) { result[result.count - 1] = offset }
            } else {
                result.append(offset)
            }
        }
        return result
    }
}

private struct ZenithPair {
    let first: ZenithObject
    let second: ZenithObject
    let a: ZenithPropagator
    let b: ZenithPropagator

    init(first: ZenithObject, second: ZenithObject) {
        self.first = first
        self.second = second
        a = ZenithPropagator(elements: first.elements)
        b = ZenithPropagator(elements: second.elements)
    }

    func distanceSquared(at date: Date) -> Double { a.position(at: date).distanceSquared(to: b.position(at: date)) }

    func result(at date: Date) -> ZenithApproach {
        let firstState = a.cartesian(at: date)
        let secondState = b.cartesian(at: date)
        let separation = firstState.relative(to: secondState)
        let midpoint = firstState.position.linearlyInterpolated(to: secondState.position, fraction: 0.5)
        return ZenithApproach(
            firstID: first.id, secondID: second.id, date: date, distance: separation.radius,
            relativeSpeed: separation.speed, firstPosition: firstState.position, secondPosition: secondState.position,
            altitude: midpoint.magnitude - ZenithEarth.meanRadius,
            separationRate: separation.radius > 0 ? separation.radialSpeed() : 0
        )
    }

    func search(from date: Date, duration: Double) -> (window: ZenithSearchWindow, offsets: [Double]) {
        let step = min(a.elements.forecastStep(), b.elements.forecastStep())
        let window = ZenithSearchWindow(origin: date, duration: duration, idealStep: step)
        let offsets = ZenithSearch.minima(in: window) { offset in distanceSquared(at: window.date(at: offset)) }
        return (window, offsets)
    }
}

private struct ZenithObserverTracker {
    let propagator: ZenithPropagator
    let observerPosition: ZenithVector
    let basis: ZenithHorizonBasis

    init(object: ZenithObject, observer: ZenithLocation) {
        let observer = observer.normalized()
        propagator = ZenithPropagator(elements: object.elements)
        observerPosition = ZenithEarth.observerPosition(at: observer)
        basis = ZenithEarth.horizonBasis(at: observer)
    }

    func elevation(at date: Date) -> Double {
        let relative = ZenithEarth.fixedPosition(propagator.position(at: date), at: date) - observerPosition
        let local = basis.horizontalComponents(of: relative)
        return ZenithUnits.degrees(atan2(local.z, local.horizontalMagnitude))
    }

    func look(at date: Date) -> ZenithHorizon {
        let inertial = propagator.cartesian(at: date)
        let relative = ZenithEarth.fixedPosition(inertial.position, at: date) - observerPosition
        let velocity = ZenithEarth.fixedVelocity(inertial.velocity, position: inertial.position, at: date)
        return basis.look(at: relative, moving: velocity)
    }

    func detectablePeaks(in window: ZenithSearchWindow, mask: Double) -> [Double] {
        ZenithSearch.minima(in: window) { -elevation(at: window.date(at: $0)) }
            .filter { elevation(at: window.date(at: $0)) >= mask }
    }

    func passes(in window: ZenithSearchWindow, mask: Double) -> [ZenithPass] {
        let peakOffsets = detectablePeaks(in: window, mask: mask)
        guard !peakOffsets.isEmpty else { return [] }
        let baseOffsets = (0...window.segments).map { window.offset(at: $0) }
        let offsets = Set(baseOffsets + peakOffsets).sorted()
        let elevationAboveMask: (Double) -> Double = { elevation(at: window.date(at: $0)) - mask }
        var output: [ZenithPass] = []
        var activeStart: Double? = elevationAboveMask(0) >= 0 ? 0 : nil
        var previous = 0.0
        var wasVisible = activeStart != nil
        for offset in offsets.dropFirst() {
            let isVisible = elevationAboveMask(offset) >= 0
            if wasVisible != isVisible {
                let crossing = ZenithSearch.crossing(from: previous, to: offset, evaluate: elevationAboveMask)
                if isVisible {
                    activeStart = crossing
                } else if let start = activeStart {
                    output.append(makePass(from: start, to: crossing, in: window, peaks: peakOffsets, endsAfterWindow: false))
                    activeStart = nil
                }
            }
            previous = offset
            wasVisible = isVisible
        }
        if let activeStart {
            output.append(makePass(from: activeStart, to: window.duration, in: window, peaks: peakOffsets, endsAfterWindow: true))
        }
        return output
    }

    func makePass(from rise: Double, to set: Double, in window: ZenithSearchWindow, peaks: [Double],
                  endsAfterWindow: Bool) -> ZenithPass {
        let peakOptions = peaks.filter { rise <= $0 && $0 <= set } + [rise, set]
        let peak = peakOptions.max { elevation(at: window.date(at: $0)) < elevation(at: window.date(at: $1)) } ?? rise
        let nearest = ZenithSearch.minimize(from: rise, to: set) { look(at: window.date(at: $0)).range }
        let riseDate = window.date(at: rise)
        let peakDate = window.date(at: peak)
        let setDate = window.date(at: set)
        let riseLook = look(at: riseDate)
        let peakLook = look(at: peakDate)
        let setLook = look(at: setDate)
        return ZenithPass(
            rise: riseDate, peak: peakDate, set: setDate, maximumElevation: peakLook.elevation,
            minimumRange: min(look(at: window.date(at: nearest)).range, riseLook.range, setLook.range),
            riseAzimuth: riseLook.azimuth, peakAzimuth: peakLook.azimuth, setAzimuth: setLook.azimuth,
            beganBeforeWindow: rise == 0, endsAfterWindow: endsAfterWindow
        )
    }
}

enum ZenithForecast {
    static func look(for object: ZenithObject, observer: ZenithLocation, at date: Date) -> ZenithHorizon {
        ZenithObserverTracker(object: object, observer: observer).look(at: date)
    }

    static func approach(_ first: ZenithObject, _ second: ZenithObject, from: Date,
                         duration: TimeInterval = 86_400) -> ZenithApproach {
        let pair = ZenithPair(first: first, second: second)
        let search = pair.search(from: from, duration: duration)
        let closest = search.offsets.min {
            pair.distanceSquared(at: search.window.date(at: $0)) < pair.distanceSquared(at: search.window.date(at: $1))
        } ?? 0
        return pair.result(at: search.window.date(at: closest))
    }

    static func approaches(_ first: ZenithObject, _ second: ZenithObject, from: Date,
                           duration: TimeInterval = 86_400, within threshold: Double? = nil) -> [ZenithApproach] {
        let pair = ZenithPair(first: first, second: second)
        let search = pair.search(from: from, duration: duration)
        let candidates = search.offsets.map { pair.result(at: search.window.date(at: $0)) }
        let localApproaches = candidates.enumerated().filter { index, result in
            if index == 0, candidates.count > 1 { return result.separationRate >= 0 }
            if index == candidates.count - 1, index > 0 { return result.separationRate <= 0 }
            return true
        }.map(\.element)
        let selected = threshold.map { threshold in localApproaches.filter { $0.isWithin(threshold) } } ?? localApproaches
        return selected.sorted { $0.distance < $1.distance }
    }

    static func passes(for object: ZenithObject, observer: ZenithLocation, from: Date,
                       duration: TimeInterval = 86_400, minimumElevation: Double = 10) -> [ZenithPass] {
        guard duration > 0 else { return [] }
        let tracker = ZenithObserverTracker(object: object, observer: observer)
        let window = ZenithSearchWindow(origin: from, duration: duration,
                                        idealStep: min(tracker.propagator.elements.forecastStep(),
                                                       tracker.propagator.elements.period / 180))
        let mask = ZenithUnits.limit(minimumElevation.isFinite ? minimumElevation : 10, to: -10...90)
        return tracker.passes(in: window, mask: mask)
    }

    static func collision(_ first: ZenithObject, _ second: ZenithObject, from: Date,
                          duration: TimeInterval = 86_400, threshold: Double = 10) -> ZenithCollision {
        ZenithCollision(approach: approach(first, second, from: from, duration: duration), objectName: first.name,
                        targetName: second.name, threshold: threshold.isFinite ? max(0, threshold) : 0)
    }

    static func debrisSweep(for object: ZenithObject, against targets: [ZenithObject], from: Date,
                            duration: TimeInterval = 86_400, threshold: Double = 10) -> [ZenithCollision] {
        targets.filter { $0.id != object.id }
            .map { collision(object, $0, from: from, duration: duration, threshold: threshold) }
            .sorted { $0.approach.distance < $1.approach.distance }
    }
}

enum ZenithImpact {
    static func contactDistance(firstRadiusMeters: Double, secondRadiusMeters: Double) -> Double {
        ZenithUnits.kilometers(max(0, firstRadiusMeters) + max(0, secondRadiusMeters))
    }

    static func reducedMass(_ firstMass: Double, _ secondMass: Double) -> Double? {
        guard firstMass.isFinite, secondMass.isFinite, firstMass > 0, secondMass > 0 else { return nil }
        let greater = max(firstMass, secondMass)
        let lesser = min(firstMass, secondMass)
        return lesser / (1 + lesser / greater)
    }

    static func reducedKineticEnergy(firstMass: Double, secondMass: Double, relativeSpeed: Double) -> Double? {
        guard let mass = reducedMass(firstMass, secondMass), relativeSpeed.isFinite, relativeSpeed >= 0 else { return nil }
        return 0.5 * mass * ZenithUnits.square(ZenithUnits.meters(relativeSpeed))
    }

    static func megajoules(_ joules: Double) -> Double { joules / 1_000_000 }

    static func combinedVelocity(firstMass: Double, firstVelocity: ZenithVector,
                                 secondMass: Double, secondVelocity: ZenithVector) -> ZenithVector? {
        guard let ratio = reducedMass(firstMass, secondMass).map({ $0 / firstMass }) else { return nil }
        return firstVelocity.linearlyInterpolated(to: secondVelocity, fraction: ratio)
    }
}
