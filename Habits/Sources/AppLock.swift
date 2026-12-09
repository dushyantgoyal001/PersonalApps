import SwiftUI
import LocalAuthentication

/// Covers the app until Face ID / Touch ID / passcode succeeds.
struct LockOverlay: View {
    var onUnlock: () -> Void
    @State private var failed = false

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "lock")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(Theme.mute)
                if failed {
                    Button("Unlock") { Task { await unlock() } }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.ink)
                }
            }
        }
        .task { await unlock() }
    }

    private func unlock() async {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // No passcode set on this device: nothing to check against.
            onUnlock()
            return
        }
        do {
            let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Open Habits")
            if ok { onUnlock() } else { failed = true }
        } catch {
            failed = true
        }
    }
}
