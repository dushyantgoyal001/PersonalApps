import SwiftUI

@main
struct FitnessApp: App {
    @State private var store = Store()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(T.blue)
                .onAppear { if Sync.isOn { Sync.run(store) } }
                .onChange(of: phase) { _, p in
                    if p == .background { store.saveActive(); store.save(); if Sync.isOn { Sync.run(store) } }
                    if p == .active, Sync.isOn { Sync.run(store) }
                }
        }
    }
}
