import SwiftUI

enum Theme {
    static let bg = Color(red: 0.039, green: 0.039, blue: 0.043)
    static let surface = Color(red: 0.075, green: 0.075, blue: 0.078)
    static let surface2 = Color(red: 0.106, green: 0.106, blue: 0.114)
    static let line = Color(red: 0.149, green: 0.149, blue: 0.157)
    static let ink = Color(red: 0.945, green: 0.929, blue: 0.902)
    static let mute = Color(red: 0.522, green: 0.506, blue: 0.478)
    static let faint = Color(red: 0.333, green: 0.322, blue: 0.302)
    static let done = Color(red: 0.608, green: 0.890, blue: 0.690)
    static let flame = Color(red: 1.0, green: 0.416, blue: 0.169)
    static let ice = Color(red: 0.424, green: 0.706, blue: 1.0)
    static let warn = Color(red: 1.0, green: 0.706, blue: 0.329)
}

extension Font {
    static func serif(_ size: CGFloat) -> Font {
        .system(size: size, weight: .medium, design: .serif)
    }
}

struct FlameBadge: View {
    var count: Int
    var unit: String
    var ice: Bool = false

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "flame.fill")
                .font(.system(size: 13))
                .foregroundStyle(ice ? Theme.ice : Theme.flame)
            Text("\(count)")
                .font(.system(size: 14).monospacedDigit())
                .foregroundStyle(Theme.ink)
            Text(unit)
                .font(.system(size: 11))
                .foregroundStyle(Theme.mute)
        }
    }
}

/// White ring. Fills light green when done, blue for an exception, partly filled while in progress.
struct CheckCircle: View {
    var status: PeriodStatus
    var fraction: Double = 0
    var crossed = false
    var minimal = false
    var skipped = false

    var body: some View {
        ZStack {
            if crossed {
                Circle().stroke(Theme.warn, lineWidth: 1.5)
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.warn)
            } else if skipped {
                Circle().stroke(Theme.mute, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                Image(systemName: "forward.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.mute)
            } else {
            switch status {
            case .met:
                Circle().fill(Theme.done.opacity(minimal ? 0.55 : 1))
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.bg)
            case .exception:
                Circle().fill(Theme.ice)
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.bg)
            default:
                Circle().stroke(Theme.ink, lineWidth: 1.5)
                if fraction > 0 {
                    Circle()
                        .trim(from: 0, to: min(fraction, 1))
                        .stroke(Theme.done, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
            }
        }
        .frame(width: 26, height: 26)
        .contentShape(Circle())
    }
}

struct SectionLabel: View {
    var text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .medium))
            .tracking(1.4)
            .foregroundStyle(Theme.faint)
    }
}
