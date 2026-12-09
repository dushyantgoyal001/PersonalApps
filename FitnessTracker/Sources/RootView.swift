import SwiftUI

struct RootView: View {
    @Environment(Store.self) var store
    @State private var tab = 0

    var body: some View {
        ZStack {
            TabView(selection: $tab) {
                TemplatesView(tab: $tab)
                    .tabItem { Label("Templates", systemImage: "list.bullet.rectangle") }.tag(0)
                if store.active != nil {
                    WorkoutView()
                        .tabItem { Label("Workout", systemImage: "dumbbell.fill") }.tag(1)
                }
                HistoryView()
                    .tabItem { Label("History", systemImage: "calendar") }.tag(2)
                StatsView()
                    .tabItem { Label("Stats", systemImage: "chart.bar") }.tag(3)
            }
            .overlay(alignment: .bottom) { if tab == 0 { ExpiryTimerView().padding(.bottom, 52).allowsHitTesting(false) } }
            .onChange(of: store.active == nil) { _, none in tab = none ? 0 : 1 }

            if let t = store.toastText {
                VStack {
                    Text(t).font(.lt(14, .regular))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(T.card2, in: Capsule())
                        .foregroundStyle(store.toastGood ? T.green : .white)
                    Spacer()
                }.padding(.top, 54).transition(.move(edge: .top).combined(with: .opacity)).allowsHitTesting(false)
            }
            if store.showDone { DoneOverlay() }
            else if let p = store.pendingTemplate { TemplateUpdateView(pending: p).transition(.move(edge: .bottom)) }
        }
        .animation(.spring(duration: 0.3), value: store.toastText)
        .animation(.easeOut(duration: 0.3), value: store.pendingTemplate == nil)
        .background(T.bg)
    }
}

struct DoneOverlay: View {
    @State private var on = false
    @State private var ring = false
    private let colors: [Color] = [T.green, T.blue, T.flame, .yellow, .pink, .white]

    var body: some View {
        ZStack {
            Color.black.opacity(0.88).ignoresSafeArea()
            ForEach(0..<44, id: \.self) { i in
                let a = Double(i) / 44 * 2 * .pi + sin(Double(i) * 12.9898)
                let d = 120 + 150 * abs(sin(Double(i) * 78.233))
                RoundedRectangle(cornerRadius: 2).fill(colors[i % colors.count])
                    .frame(width: 7, height: 12)
                    .rotationEffect(.degrees(ring ? Double(i) * 70 : 0))
                    .offset(x: ring ? cos(a) * d : 0, y: ring ? sin(a) * d + 90 : 0)
                    .opacity(ring ? 0 : 1)
            }
            ForEach(0..<2, id: \.self) { k in
                Circle().stroke(T.green.opacity(ring ? 0 : 0.7), lineWidth: 3)
                    .frame(width: ring ? CGFloat(260 + k * 120) : 90)
                    .animation(.easeOut(duration: 1.0).delay(Double(k) * 0.18), value: ring)
            }
            ZStack {
                Circle().fill(T.green).frame(width: 110)
                Image(systemName: "checkmark").font(.system(size: 54, weight: .bold)).foregroundStyle(.black)
            }
            .scaleEffect(on ? 1 : 0.1)
            .rotationEffect(.degrees(on ? 0 : -25))
        }
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.4)) { on = true }
            withAnimation(.easeOut(duration: 1.5)) { ring = true }
        }
        .transition(.opacity)
    }
}

/// Shown after a workout is saved, when you changed sets, reps or weights.
struct TemplateUpdateView: View {
    @Environment(Store.self) var store
    let pending: PendingTemplate

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(T.green)
                Text("Workout saved").font(.lt(14, .regular)).foregroundStyle(T.mute)
            }.padding(.top, 70)
            Text("Update \(pending.name)?").font(.lt(30, .regular)).padding(.top, 10)
            Text("You changed these today.").font(.lt(15)).foregroundStyle(T.mute).padding(.top, 4)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(pending.changes) { c in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(c.name).font(.lt(16, .regular))
                            Text("Now   \(c.now)").font(.lt(13)).foregroundStyle(T.green)
                            Text("Was   \(c.was)").font(.lt(13)).foregroundStyle(T.mute)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 14)
                        Divider().overlay(T.line)
                    }
                }
            }.padding(.top, 16)
            VStack(spacing: 10) {
                Button { store.applyPendingTemplate(true) } label: {
                    Text("Update template").font(.lt(17, .regular)).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(T.blue, in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(.white)
                }.accessibilityIdentifier("update-template")
                Button { store.applyPendingTemplate(false) } label: {
                    Text("Keep template as is").font(.lt(16, .regular)).frame(maxWidth: .infinity).padding(.vertical, 12)
                        .foregroundStyle(T.mute)
                }.accessibilityIdentifier("keep-template")
            }.padding(.bottom, 24).padding(.top, 8)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(T.bg.ignoresSafeArea())
        .foregroundStyle(.white)
    }
}
