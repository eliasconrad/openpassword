import SwiftUI

@main
struct OpenPasswordApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store: VaultStore

    init() {
        let store = VaultStore()
        _store = State(initialValue: store)
        AppLifecycle.shared.store = store
    }

    var body: some Scene {
        WindowGroup {
            WebAppView()
                .environment(store)
                .preferredColorScheme(.dark)
                .background(Color(hex: 0x080808))
                .ignoresSafeArea()
                .frame(minWidth: 1180, minHeight: 760)
                .task {
                    AppLifecycle.shared.store = store
                    store.onLaunch()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1672, height: 980)
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}
