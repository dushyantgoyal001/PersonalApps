import SwiftUI

enum T {
    static let bg = Color.black
    static let card = Color(red: 0.067, green: 0.067, blue: 0.075)
    static let card2 = Color(red: 0.11, green: 0.11, blue: 0.118)
    static let line = Color(white: 0.16)
    static let mute = Color(white: 0.42)
    static let blue = Color(red: 0.039, green: 0.518, blue: 1)
    static let green = Color(red: 0.188, green: 0.82, blue: 0.345)
    static let flame = Color(red: 1, green: 0.416, blue: 0.169)
}

extension Font {
    static func lt(_ s: CGFloat, _ w: Font.Weight = .light) -> Font { .system(size: s, weight: w) }
}

struct FlameChip: View {
    var n: Int
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "flame.fill").font(.lt(14, .regular)).foregroundStyle(T.flame)
            Text("\(n)").font(.lt(15, .regular)).monospacedDigit()
        }
    }
}
