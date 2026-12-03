import SwiftUI

struct VesperDatum: Identifiable {
    let label: String
    let value: String

    var id: String { label }
}

struct VesperDataTable: View {
    let entries: [VesperDatum]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                if index > 0 { LumenDivider() }
                row(entry)
            }
        }
        .padding(.horizontal, 13)
        .lumenPanel(radius: 15)
    }

    private func row(_ entry: VesperDatum) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(entry.label)
                .font(LumenType.body(13))
                .foregroundStyle(LumenColor.secondary)
            Spacer(minLength: 4)
            Text(entry.value)
                .font(LumenType.mono(12))
                .foregroundStyle(LumenColor.primary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

struct VesperObjectSheet: View {
    let object: ZenithObject
    let workspace: VesperWorkspace
    var onShow: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var confirmRemoval = false

    private var units: VesperUnits { workspace.display.units }
    private var asOf: Date { workspace.date }
    private var current: ZenithObject { workspace.customObjects.first { $0.id == object.id } ?? object }

    var body: some View {
        VStack(spacing: 0) {
            LumenSheetHeader(title: "Object details")
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    titleCard
                    currentState
                    orbitTable
                    elementsTable
                    actions
                }
                .padding(.horizontal, 17)
                .padding(.top, 7)
                .padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)
        }
        .sheet(isPresented: $editing) {
            VesperCraftEditor(workspace: workspace, object: current).lumenSheet()
        }
        .confirmationDialog("Delete \(current.name)?", isPresented: $confirmRemoval, titleVisibility: .visible) {
            Button("Delete spacecraft", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) {}
        }
    }

    private var titleCard: some View {
        HStack(alignment: .top, spacing: 11) {
            LumenTileIcon(icon: current.category.vesperIcon, color: LumenColor.forCategory(current.category), size: 48)
            VStack(alignment: .leading, spacing: 7) {
                Text(current.name)
                    .font(LumenType.heading(24))
                    .foregroundStyle(LumenColor.primary)
                    .accessibilityAddTraits(.isHeader)
                Text(sourceLine())
                    .font(LumenType.mono(10))
                    .foregroundStyle(LumenColor.secondary)
            }
            Spacer(minLength: 2)
            LumenIconButton(
                icon: workspace.isFavorite(object.id) ? "star.fill" : "star",
                title: workspace.isFavorite(object.id) ? "Remove from favorites" : "Add to favorites",
                color: LumenColor.amber,
                action: favorite
            )
        }
        .padding(13)
        .lumenPanel()
    }

    private var currentState: some View {
        let state = ZenithOrbit.state(for: current, at: asOf)
        return VStack(alignment: .leading, spacing: 7) {
            LumenSectionHeading(title: "Position")
            Text(VesperFormat.fullDate(asOf))
                .font(LumenType.mono())
                .foregroundStyle(LumenColor.muted)
            VesperDataTable(entries: [
                .init(label: "Latitude", value: VesperFormat.latitude(state.location.latitude)),
                .init(label: "Longitude", value: VesperFormat.longitude(state.location.longitude)),
                .init(label: "Altitude", value: units.distance(state.altitude, digits: 1)),
                .init(label: "Speed", value: units.speed(state.speed))
            ])
        }
    }

    private var orbitTable: some View {
        let metrics = ZenithOrbit.metrics(for: current, at: asOf)
        return VStack(alignment: .leading, spacing: 7) {
            LumenSectionHeading(title: "Orbit")
            VesperDataTable(entries: [
                .init(label: "Period", value: VesperFormat.minutes(metrics.period)),
                .init(label: "Perigee altitude", value: units.distance(metrics.perigee, digits: 1)),
                .init(label: "Apogee altitude", value: units.distance(metrics.apogee, digits: 1)),
                .init(label: "Inclination", value: VesperFormat.degrees(current.elements.inclination, digits: 2))
            ])
        }
    }

    private var elementsTable: some View {
        let element = current.elements
        return VStack(alignment: .leading, spacing: 7) {
            LumenSectionHeading(title: "Orbital elements")
            VesperDataTable(entries: [
                .init(label: "Epoch", value: VesperFormat.fullDate(element.epoch)),
                .init(label: "Semi-major axis", value: units.distance(element.semiMajorAxis, digits: 1)),
                .init(label: "Eccentricity", value: VesperFormat.number(element.eccentricity, digits: 6)),
                .init(label: "Ascending node", value: VesperFormat.degrees(element.ascendingNode, digits: 2)),
                .init(label: "Periapsis argument", value: VesperFormat.degrees(element.periapsisArgument, digits: 2)),
                .init(label: "Mean anomaly", value: VesperFormat.degrees(element.meanAnomaly, digits: 2))
            ])
        }
    }

    private var actions: some View {
        VStack(spacing: 8) {
            if let onShow {
                LumenButton(title: workspace.isTracked(object.id) ? "View on globe" : "Add to globe", icon: "globe.americas", action: onShow)
            }
            LumenButton(title: "View ground track", icon: "map", primary: false, action: groundTrack)
            ShareLink(item: report()) {
                Label("Share orbital elements", systemImage: "square.and.arrow.up")
                    .font(LumenType.label())
                    .foregroundStyle(LumenColor.cyan)
                    .frame(maxWidth: .infinity, minHeight: 45)
                    .lumenPanel(radius: 13)
            }
            if workspace.customObjects.contains(where: { $0.id == object.id }) {
                LumenButton(title: "Edit spacecraft", icon: "pencil", primary: false, action: edit)
                Button("Delete spacecraft", role: .destructive, action: confirmDelete)
                    .font(LumenType.label(13))
                    .foregroundStyle(LumenColor.rose)
                    .padding(.vertical, 8)
            }
        }
    }

    private func sourceLine() -> String {
        let parts = [current.category.vesperTitle, current.catalogNumber.map { "NORAD \($0)" }, current.source]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }

    private func report() -> String {
        let element = current.elements
        return [
            current.name, sourceLine(), "Epoch \(VesperFormat.fullDate(element.epoch))",
            "Semi-major axis \(units.distance(element.semiMajorAxis, digits: 3))",
            "Eccentricity \(VesperFormat.number(element.eccentricity, digits: 7))",
            "Inclination \(VesperFormat.degrees(element.inclination, digits: 4))",
            "Ascending node \(VesperFormat.degrees(element.ascendingNode, digits: 4))",
            "Periapsis argument \(VesperFormat.degrees(element.periapsisArgument, digits: 4))",
            "Mean anomaly \(VesperFormat.degrees(element.meanAnomaly, digits: 4))"
        ].joined(separator: "\n")
    }

    private func groundTrack() {
        workspace.openTool(.ground, for: object.id)
        dismiss()
    }

    private func favorite() { workspace.toggleFavorite(object.id) }
    private func edit() { editing = true }
    private func confirmDelete() { confirmRemoval = true }

    private func delete() {
        workspace.removeObject(object.id)
        dismiss()
    }
}
