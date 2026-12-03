import Charts
import SwiftUI

enum VesperComparisonField: String, CaseIterable, Identifiable {
    case altitude = "Altitude"
    case speed = "Speed"
    case latitude = "Latitude"

    var id: Self { self }

    func value(for state: ZenithState, units: VesperUnits) -> Double {
        switch self {
        case .altitude: units.distanceValue(state.altitude)
        case .speed: units.speedValue(state.speed)
        case .latitude: state.location.latitude
        }
    }

    func formatted(_ value: Double, units: VesperUnits) -> String {
        switch self {
        case .altitude: "\(VesperFormat.number(value, digits: 1)) \(units.distanceSymbol)"
        case .speed: "\(VesperFormat.number(value, digits: 2)) \(units.speedSymbol)"
        case .latitude: VesperFormat.latitude(value)
        }
    }
}

enum VesperComparisonWindow: String, CaseIterable, Identifiable {
    case oneHour = "1h"
    case threeHours = "3h"
    case twelveHours = "12h"
    case oneDay = "24h"

    var id: Self { self }

    var seconds: TimeInterval {
        switch self {
        case .oneHour: 3600
        case .threeHours: 10_800
        case .twelveHours: 43_200
        case .oneDay: 86_400
        }
    }
}

struct VesperComparisonPoint: Identifiable {
    let index: Int
    let offset: Double
    let first: Double
    let second: Double
    var id: Int { index }
}

struct VesperComparisonData {
    let first: ZenithObject
    let second: ZenithObject
    let date: Date
    let window: VesperComparisonWindow
    let units: VesperUnits

    func points(_ metric: VesperComparisonField, count: Int = 150) -> [VesperComparisonPoint] {
        let firstOrbit = ZenithPropagator(elements: first.elements)
        let secondOrbit = ZenithPropagator(elements: second.elements)
        let samples = max(count, 2)
        return (0..<samples).map { index in
            let offset = window.seconds * Double(index) / Double(samples - 1)
            let at = date.addingTimeInterval(offset)
            return VesperComparisonPoint(
                index: index, offset: offset / 3600,
                first: metric.value(for: firstOrbit.state(at: at), units: units),
                second: metric.value(for: secondOrbit.state(at: at), units: units)
            )
        }
    }

    func closest(_ offset: Double?, in points: [VesperComparisonPoint]) -> VesperComparisonPoint? {
        guard let offset else { return points.first }
        return points.min { abs($0.offset - offset) < abs($1.offset - offset) }
    }

    func date(at point: VesperComparisonPoint) -> Date {
        date.addingTimeInterval(point.offset * 3600)
    }

    func rows(at instant: Date) -> [VesperComparisonRow] {
        let lhs = ZenithOrbit.metrics(for: first, at: instant)
        let rhs = ZenithOrbit.metrics(for: second, at: instant)
        return [
            .init(label: "Period", first: VesperFormat.minutes(lhs.period), second: VesperFormat.minutes(rhs.period)),
            .init(label: "Perigee", first: units.distance(lhs.perigee), second: units.distance(rhs.perigee)),
            .init(label: "Apogee", first: units.distance(lhs.apogee), second: units.distance(rhs.apogee)),
            .init(label: "Inclination", first: VesperFormat.degrees(lhs.inclination), second: VesperFormat.degrees(rhs.inclination)),
            .init(label: "Altitude", first: units.distance(lhs.altitude), second: units.distance(rhs.altitude)),
            .init(label: "Speed", first: units.speed(lhs.speed), second: units.speed(rhs.speed)),
            .init(label: "Eccentricity", first: VesperFormat.number(lhs.eccentricity, digits: 5), second: VesperFormat.number(rhs.eccentricity, digits: 5))
        ]
    }

    func report(at instant: Date) -> String {
        let title = "\(first.name) · \(second.name) · \(VesperFormat.timestamp(instant))"
        let rows = rows(at: instant).map { "\($0.label): \($0.first) / \($0.second)" }
        return ([title] + rows).joined(separator: "\n")
    }
}

struct VesperComparisonRow: Identifiable {
    let label: String
    let first: String
    let second: String
    var id: String { label }
}

struct VesperComparison: View {
    let workspace: VesperWorkspace
    let catalog: ApogeeCatalog
    @State private var selection = VesperPairSelection()
    @State private var selectedField = VesperComparisonField.altitude
    @State private var window = VesperComparisonWindow.threeHours
    @State private var offset: Double?
    @State private var refreshDate: Date?

    private var inventory: [ZenithObject] { workspace.allObjects(catalog.objects) }
    private var preferred: ZenithObject? { workspace.selected(in: catalog.objects) }
    private var first: ZenithObject? { selection.first(in: inventory, preferred: preferred) }
    private var second: ZenithObject? { selection.second(in: inventory, excluding: first) }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            VesperPairPicker(objects: inventory, preferred: preferred, selection: $selection)
            if let first, let second {
                content(first: first, second: second)
            } else {
                LumenEmpty(icon: "arrow.left.arrow.right", title: "Choose two objects", message: "Compare distinct orbits from the catalog or your workspace.")
            }
        }
        .onChange(of: first) { _, _ in resetCursor() }
        .onChange(of: second) { _, _ in resetCursor() }
        .onChange(of: window) { _, _ in resetCursor() }
        .onAppear(perform: captureStart)
    }

    private func content(first: ZenithObject, second: ZenithObject) -> some View {
        let data = VesperComparisonData(first: first, second: second, date: refreshDate ?? workspace.referenceDate, window: window, units: workspace.display.units)
        let points = data.points(selectedField)
        let selected = data.closest(offset, in: points)
        let instant = selected.map(data.date) ?? data.date
        return VStack(alignment: .leading, spacing: 11) {
            plot(data, points: points, selected: selected)
            LumenSectionHeading(title: "Side by side")
            VesperComparisonTable(rows: data.rows(at: instant), first: data.first.name, second: data.second.name)
            VesperDataTable(entries: [
                .init(label: "Angle between orbital planes", value: VesperFormat.degrees(ZenithOrbit.planeSeparation(between: first, and: second)))
            ])
            LumenButton(title: "View both on globe", icon: "globe.americas", action: { show(data, at: instant) })
            ShareLink(item: data.report(at: instant)) {
                Label("Share comparison", systemImage: "square.and.arrow.up")
                    .font(LumenType.label(14))
                    .foregroundStyle(LumenColor.cyan)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .lumenPanel(radius: 12)
            }
        }
    }

    private func plot(_ data: VesperComparisonData, points: [VesperComparisonPoint], selected: VesperComparisonPoint?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Metric", selection: $selectedField) {
                    ForEach(VesperComparisonField.allCases) { item in Text(item.rawValue).tag(item) }
                }
                .labelsHidden()
                Spacer()
                Picker("Window", selection: $window) {
                    ForEach(VesperComparisonWindow.allCases) { item in Text(item.rawValue).tag(item) }
                }
                .labelsHidden()
            }
            chart(points, selected: selected)
            if let selected {
                selectionInfo(selected, data: data)
            }
            HStack {
                Text("From \(VesperFormat.timestamp(data.date))")
                    .font(LumenType.mono(10))
                    .foregroundStyle(LumenColor.muted)
                Spacer()
                Button("Start now", action: useNow)
                    .font(LumenType.label(12))
                    .foregroundStyle(LumenColor.cyan)
                    .frame(minHeight: 39)
            }
        }
        .padding(11)
        .lumenPanel(radius: 15)
    }

    private func chart(_ points: [VesperComparisonPoint], selected: VesperComparisonPoint?) -> some View {
        Chart {
            ForEach(points) { point in
                LineMark(x: .value("Hours", point.offset), y: .value(selectedField.rawValue, point.first), series: .value("Orbit", "Primary"))
                    .foregroundStyle(LumenColor.cyan)
                LineMark(x: .value("Hours", point.offset), y: .value(selectedField.rawValue, point.second), series: .value("Orbit", "Secondary"))
                    .foregroundStyle(LumenColor.lavender)
            }
            if let selected, offset != nil {
                RuleMark(x: .value("Selection", selected.offset))
                    .foregroundStyle(LumenColor.secondary.opacity(0.55))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                PointMark(x: .value("Hours", selected.offset), y: .value("Primary", selected.first))
                    .foregroundStyle(LumenColor.cyan)
                PointMark(x: .value("Hours", selected.offset), y: .value("Secondary", selected.second))
                    .foregroundStyle(LumenColor.lavender)
            }
        }
        .chartXAxisLabel("Hours from start")
        .chartXSelection(value: $offset)
        .chartYScale(domain: plotDomain(points))
        .frame(height: 171)
        .accessibilityLabel("\(selectedField.rawValue) comparison chart")
    }

    private func plotDomain(_ points: [VesperComparisonPoint]) -> ClosedRange<Double> {
        let values = points.flatMap { [$0.first, $0.second] }.filter(\.isFinite)
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let padding = max((high - low) * 0.1, abs(high) * 0.01, 0.001)
        return (low - padding)...(high + padding)
    }

    private func selectionInfo(_ point: VesperComparisonPoint, data: VesperComparisonData) -> some View {
        HStack(spacing: 9) {
            keyValue(selectedField.formatted(point.first, units: data.units), color: LumenColor.cyan)
            keyValue(selectedField.formatted(point.second, units: data.units), color: LumenColor.lavender)
            Spacer(minLength: 2)
            Text(VesperFormat.shortClock(data.date(at: point)) + " UTC")
                .font(LumenType.mono(10))
                .foregroundStyle(LumenColor.secondary)
        }
    }

    private func keyValue(_ value: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(value).font(LumenType.mono(10)).foregroundStyle(color)
        }
    }

    private func captureStart() { if refreshDate == nil { refreshDate = workspace.referenceDate } }

    private func resetCursor() { offset = nil }

    private func useNow() {
        refreshDate = .now
        resetCursor()
    }

    private func show(_ data: VesperComparisonData, at instant: Date) {
        workspace.showEncounter(first: data.first, second: data.second, at: instant)
    }
}

struct VesperComparisonTable: View {
    let rows: [VesperComparisonRow]
    let first: String
    let second: String

    var body: some View {
        VStack(spacing: 0) {
            values("", first, second, header: true)
            ForEach(rows) { row in
                LumenDivider()
                values(row.label, row.first, row.second, header: false)
            }
        }
        .padding(.horizontal, 10)
        .lumenPanel(radius: 14)
    }

    private func values(_ label: String, _ left: String, _ right: String, header: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(label)
                .font(LumenType.label(12))
                .foregroundStyle(LumenColor.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            value(left, color: LumenColor.cyan, header: header)
            value(right, color: LumenColor.lavender, header: header)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private func value(_ value: String, color: Color, header: Bool) -> some View {
        Text(value)
            .font(header ? LumenType.label(11) : LumenType.mono(11))
            .foregroundStyle(header ? color : LumenColor.primary)
            .lineLimit(header ? 2 : 1)
            .minimumScaleFactor(0.72)
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}
