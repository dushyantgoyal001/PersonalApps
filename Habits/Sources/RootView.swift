import SwiftUI

struct RootView: View {
    @Environment(\.modelContext) private var context

    var body: some View {
        content
            .task {
                StarterHabits.setUpOnce(context)
                SyncService.sync(context)
            }
    }

    @ViewBuilder
    private var content: some View {
        #if os(macOS)
        MacRoot()
        #else
        TabView {
            TodayView().tabItem { Label("Today", systemImage: "checkmark.circle") }
            HabitsListView().tabItem { Label("Habits", systemImage: "list.bullet") }
            StatsView().tabItem { Label("Stats", systemImage: "chart.bar") }
            SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .tint(Theme.ink)
        #endif
    }
}

#if os(macOS)
private enum MacSection: String, CaseIterable, Identifiable {
    case today = "Today", habits = "Habits", stats = "Stats", analysis = "Analysis", settings = "Settings"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .today: return "checkmark.circle"
        case .habits: return "list.bullet"
        case .stats: return "chart.bar"
        case .analysis: return "chart.xyaxis.line"
        case .settings: return "gearshape"
        }
    }
}

private struct MacRoot: View {
    @State private var selection: MacSection? = .today

    var body: some View {
        NavigationSplitView {
            List(MacSection.allCases, selection: $selection) { s in
                Label(s.rawValue, systemImage: s.icon).tag(s)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 190)
        } detail: {
            switch selection ?? .today {
            case .today: TodayView()
            case .habits: HabitsListView()
            case .stats: StatsView()
            case .analysis: AnalysisView()
            case .settings: SettingsView()
            }
        }
        .frame(minWidth: 720, minHeight: 560)
    }
}
#endif
