import SwiftUI

#if os(iOS)
/// Free-account installs die after 7 days. Shows time left; turns red under 5 hours.
/// Resets by itself after a reinstall (reads the new profile's expiry date).
enum InstallExpiry {
    static let warnHours = 5.0

    static var date: Date? {
        // embedded.mobileprovision is a signed blob with a plain XML plist inside.
        if let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
           let data = try? Data(contentsOf: url),
           let text = String(data: data, encoding: .isoLatin1),
           let start = text.range(of: "<?xml"),
           let end = text.range(of: "</plist>"),
           let xml = String(text[start.lowerBound..<end.upperBound]).data(using: .utf8),
           let plist = try? PropertyListSerialization.propertyList(from: xml, format: nil) as? [String: Any],
           let expiry = plist["ExpirationDate"] as? Date {
            return expiry
        }
        // shortcut: no profile found (simulator), guess install time + 7 days.
        let attrs = try? FileManager.default.attributesOfItem(atPath: Bundle.main.bundlePath)
        return (attrs?[.creationDate] as? Date)?.addingTimeInterval(7 * 86400)
    }
}

struct ExpiryTimerView: View {
    var body: some View {
        if let expiry = InstallExpiry.date {
            TimelineView(.periodic(from: .now, by: 60)) { ctx in
                let left = expiry.timeIntervalSince(ctx.date)
                let hours = left / 3600
                let low = hours < InstallExpiry.warnHours
                HStack(spacing: 5) {
                    Image(systemName: "clock")
                    Text(label(left))
                }
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(low ? Color.red : Theme.mute)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 6)
        }
    }

    private func label(_ left: TimeInterval) -> String {
        if left <= 0 { return "Install expired. Reinstall now" }
        let h = Int(left) / 3600
        let m = Int(left) % 3600 / 60
        return "\(h)h \(m)m until reinstall"
    }
}
#else
struct ExpiryTimerView: View {
    var body: some View { EmptyView() }
}
#endif
