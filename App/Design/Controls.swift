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

extension View {
    func panel(_ scheme: ColorScheme) -> some View {
        background(Theme.surface(scheme))
            .clipShape(.rect(cornerRadius: Theme.corner, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 12, y: 3)
    }
}
