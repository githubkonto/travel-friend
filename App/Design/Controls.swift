import SwiftUI

struct PrimaryButton: View {
    var title: LocalizedStringKey
    var symbol: String?
    var action: () -> Void

    init(_ title: LocalizedStringKey, symbol: String? = nil, action: @escaping () -> Void) {
        self.title = title; self.symbol = symbol; self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.system(size: 20, weight: .bold))
            .foregroundStyle(Theme.onAccent)
            .frame(maxWidth: .infinity, minHeight: Theme.driveTarget)
            .background(Theme.accent, in: .rect(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct RoundButton: View {
    @Environment(\.colorScheme) private var scheme
    var symbol: String
    var label: LocalizedStringKey
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: Theme.driveTarget, height: Theme.driveTarget)
                .background(Theme.surface(scheme), in: .circle)
                .shadow(color: .black.opacity(0.2), radius: 8, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Appears when the user has moved the map, and brings it back to the car or the route.
struct MapResetButton: View {
    var title: LocalizedStringKey
    var symbol: String
    var action: () -> Void

    init(_ title: LocalizedStringKey, symbol: String, action: @escaping () -> Void) {
        self.title = title; self.symbol = symbol; self.action = action
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 22)
                .frame(minHeight: Theme.driveTarget)
                .background(Theme.banner, in: .capsule)
                .overlay { Capsule().strokeBorder(.white.opacity(0.25)) }
                .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
        }
        .buttonStyle(.plain)
        .transition(.scale(scale: 0.9).combined(with: .opacity))
    }
}

extension View {
    func panel(_ scheme: ColorScheme) -> some View {
        background(Theme.surface(scheme))
            .clipShape(.rect(cornerRadius: Theme.corner, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 12, y: 3)
    }
}

struct SpeedLimitSign: View {
    var limit: Int
    var size: CGFloat

    var body: some View {
        Text(verbatim: "\(limit)")
            .font(.system(size: size * 0.43, weight: .bold))
            .foregroundStyle(.black)
            .frame(width: size, height: size)
            .background(Color(red: 1, green: 0.85, blue: 0.1), in: .circle)
            .overlay { Circle().strokeBorder(.red, lineWidth: size * 0.11) }
            .accessibilityLabel("Hastighetsgräns \(limit)")
    }
}
