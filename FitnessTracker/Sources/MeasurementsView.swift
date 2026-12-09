import SwiftUI
import Charts

struct MeasurementsView: View {
    @Environment(Store.self) var store

    var body: some View {
        List(MeasureKind.all, id: \.self) { k in
            NavigationLink(destination: MeasureDetail(kind: k)) {
                HStack {
                    Text(k).font(.lt(16, .regular))
                    Spacer()
                    Text(store.series(k).last.map { "\(fmtKg($0.value)) \(MeasureKind.unit(k))" } ?? "—")
                        .font(.lt(14)).foregroundStyle(T.mute)
                }.padding(.vertical, 4)
            }.listRowBackground(Color.clear).listRowSeparatorTint(T.line)
        }
        .listStyle(.plain).scrollContentBackground(.hidden)
        .navigationTitle("Body")
    }
}

struct MeasureDetail: View {
    @Environment(Store.self) var store
    let kind: String
    @State private var adding = false
    @State private var text = ""
    @State private var range = 3          // 0 = 1M, 1 = 3M, 2 = 6M, 3 = All
    private let days = [30, 90, 182, 0]

    func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.lt(11)).foregroundStyle(T.mute)
            Text(value).font(.lt(16, .regular)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        let all = store.series(kind)
        let cut = days[range] == 0 ? Date.distantPast : Date().addingTimeInterval(-Double(days[range]) * 86400)
        let data = all.filter { $0.date >= cut }
        let u = MeasureKind.unit(kind)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if all.count > 1 {
                    Picker("", selection: $range) {
                        Text("1M").tag(0); Text("3M").tag(1); Text("6M").tag(2); Text("All").tag(3)
                    }.pickerStyle(.segmented)
                }
                if let f = data.first, let l = data.last {
                    let d = l.value - f.value
                    HStack(alignment: .top) {
                        stat("Latest", "\(fmtKg(l.value)) \(u)")
                        stat("Change", data.count < 2 ? "—" : "\(d >= 0 ? "+" : "−")\(fmtKg(abs((d * 10).rounded() / 10))) \(u)")
                        stat("Low", fmtKg(data.map(\.value).min()!))
                        stat("High", fmtKg(data.map(\.value).max()!))
                    }
                }
                if data.count > 1 {
                    Chart(data) { m in
                        LineMark(x: .value("Date", m.date), y: .value(kind, m.value)).foregroundStyle(T.blue)
                        PointMark(x: .value("Date", m.date), y: .value(kind, m.value)).foregroundStyle(T.blue)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 160)
                }
                if data.isEmpty { Text("No entries yet").font(.lt(14)).foregroundStyle(T.mute) }
                ForEach(data.reversed()) { m in
                    HStack {
                        Text(m.date.formatted(.dateTime.month(.abbreviated).day().year())).foregroundStyle(T.mute)
                        Spacer()
                        Text("\(fmtKg(m.value)) \(MeasureKind.unit(kind))")
                    }.font(.lt(15, .regular)).padding(.vertical, 6)
                    Divider()
                }
            }.padding(20)
        }
        .navigationTitle(kind)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Add") { text = data.last.map { fmtKg($0.value) } ?? ""; adding = true } } }
        .alert("\(kind) (\(MeasureKind.unit(kind)))", isPresented: $adding) {
            TextField("Value", text: $text).keyboardType(.decimalPad)
            Button("Save") { if let v = Double(text.replacingOccurrences(of: ",", with: ".")) { store.logMeasurement(kind, v) } }
            Button("Cancel", role: .cancel) {}
        }
    }
}
