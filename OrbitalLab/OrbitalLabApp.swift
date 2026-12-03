import SwiftUI

@main
struct OrbitalLabApp: App {
    init() {
        LumenType.install()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
                .environment(\.locale, Locale(identifier: "en_US"))
        }
    }
}
