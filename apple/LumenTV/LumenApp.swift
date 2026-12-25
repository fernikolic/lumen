import SwiftUI
import LumenCore

@main
struct LumenApp: App {
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                // Ivory, never pure white: the default for every text that doesn't choose its own.
                .foregroundStyle(Theme.text)
                .font(.system(size: Theme.Size.body))
                .tint(Theme.accent)
                .onAppear { PerfMonitor.shared.start() } // PERF
        }
    }
}
