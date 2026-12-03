import SwiftUI

struct VesperCoordinateDraft {
    var name: String
    var latitude: String
    var longitude: String
    var elevation: String

    init(_ observer: VesperObserver) {
        name = observer.name
        latitude = VesperFormat.ungrouped(observer.latitude, digits: 4)
        longitude = VesperFormat.ungrouped(observer.longitude, digits: 4)
        elevation = VesperFormat.ungrouped(observer.elevation * 1000, digits: 1)
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    func build() -> VesperObserver? {
        guard !trimmedName.isEmpty, trimmedName.count <= 45,
              let lat = VesperFormat.decimal(latitude), (-90...90).contains(lat),
              let lon = VesperFormat.decimal(longitude), (-180...180).contains(lon),
              let meters = VesperFormat.decimal(elevation), (-500...9000).contains(meters)
        else { return nil }
        return VesperObserver(name: trimmedName, latitude: lat, longitude: lon, elevation: meters / 1000)
    }

    func error() -> String? {
        if trimmedName.isEmpty || trimmedName.count > 45 { return "Enter a name of 1 to 45 characters." }
        if VesperFormat.decimal(latitude).map({ (-90...90).contains($0) }) != true { return "Latitude must be between −90° and 90°." }
        if VesperFormat.decimal(longitude).map({ (-180...180).contains($0) }) != true { return "Longitude must be between −180° and 180°." }
        if VesperFormat.decimal(elevation).map({ (-500...9000).contains($0) }) != true { return "Elevation must be between −500 m and 9,000 m." }
        return nil
    }
}

struct VesperInput: View {
    let title: String
    @Binding var text: String
    var placeholder = ""
    var keyboard = UIKeyboardType.default
    var symbol: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(LumenType.label(13)).foregroundStyle(LumenColor.secondary)
            HStack {
                TextField(placeholder.isEmpty ? title : placeholder, text: $text)
                    .keyboardType(keyboard)
                    .font(LumenType.body())
                    .foregroundStyle(LumenColor.primary)
                    .accessibilityLabel(title)
                if let symbol {
                    Text(symbol)
                        .font(LumenType.mono(11))
                        .foregroundStyle(LumenColor.muted)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .lumenPanel(radius: 11)
        }
    }
}

struct VesperObserverEditor: View {
    let onSave: (VesperObserver) -> Void
    @State private var draft: VesperCoordinateDraft
    @State private var attemptedSave = false
    @Environment(\.dismiss) private var dismiss

    init(observer: VesperObserver, onSave: @escaping (VesperObserver) -> Void) {
        self.onSave = onSave
        _draft = State(initialValue: VesperCoordinateDraft(observer))
    }

    var body: some View {
        VStack(spacing: 0) {
            LumenSheetHeader(title: "Ground observer", closeTitle: "Cancel")
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    presets
                    coordinateFields
                    if attemptedSave, let error = draft.error() { validation(error) }
                    LumenButton(title: "Save observer", icon: "checkmark", action: save)
                }
                .padding(17)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.hidden)
        }
    }

    private var presets: some View {
        Menu {
            ForEach(VesperObserver.samples) { item in
                Button(item.name) { use(item) }
            }
        } label: {
            HStack {
                Label("Choose a city", systemImage: "mappin.and.ellipse")
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
            }
            .font(LumenType.label(14))
            .foregroundStyle(LumenColor.cyan)
            .frame(minHeight: 46)
            .padding(.horizontal, 13)
            .lumenPanel(radius: 13)
        }
    }

    private var coordinateFields: some View {
        VStack(spacing: 12) {
            VesperInput(title: "Observer name", text: $draft.name, placeholder: "My observation site")
            HStack(spacing: 10) {
                VesperInput(title: "Latitude", text: $draft.latitude, keyboard: .numbersAndPunctuation, symbol: "°")
                VesperInput(title: "Longitude", text: $draft.longitude, keyboard: .numbersAndPunctuation, symbol: "°")
            }
            VesperInput(title: "Elevation above sea level", text: $draft.elevation, keyboard: .numbersAndPunctuation, symbol: "m")
        }
    }

    private func validation(_ error: String) -> some View {
        Label(error, systemImage: "exclamationmark.circle")
            .font(LumenType.body(13))
            .foregroundStyle(LumenColor.rose)
    }

    private func use(_ city: VesperObserver) { draft = VesperCoordinateDraft(city) }

    private func save() {
        attemptedSave = true
        guard let observer = draft.build() else { return }
        onSave(observer)
        dismiss()
    }
}
