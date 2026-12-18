import SwiftUI

enum ShiftStyle {
    // Twilight: the cool blue-violet of the sky just before sunrise.
    static let accent = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.62, green: 0.65, blue: 1.0, alpha: 1) : UIColor(red: 0.33, green: 0.35, blue: 0.86, alpha: 1) })
    static let background = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.04, green: 0.05, blue: 0.1, alpha: 1) : UIColor(red: 0.96, green: 0.96, blue: 0.99, alpha: 1) })
    /// Deeper indigo for filled buttons so white labels stay readable in both modes.
    static let buttonTint = Color(red: 0.36, green: 0.38, blue: 0.9)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let dawn = LinearGradient(colors: [accent.opacity(0.16), background], startPoint: .top, endPoint: .center)
}

/// The one big call-to-action on a screen: a full-width tinted glass capsule.
struct PrimaryButton: View {
    let title: String
    var isBusy = false
    let action: () -> Void

    init(_ title: String, isBusy: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.isBusy = isBusy
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                Text(title).opacity(isBusy ? 0 : 1)
                if isBusy { ProgressView() }
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(ShiftStyle.buttonTint)
        .disabled(isBusy)
    }
}

/// A large, tappable choice row with a checkmark when selected.
struct ChoiceRow: View {
    let icon: String?
    let title: String
    var detail: String? = nil
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if let icon {
                    Image(systemName: icon).font(.title3).foregroundStyle(ShiftStyle.accent).frame(width: 28)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.medium)).foregroundStyle(.primary)
                    if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 8)
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(ShiftStyle.accent)
                    .opacity(isSelected ? 1 : 0)
            }
            .padding(.horizontal, 18).padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? ShiftStyle.accent.opacity(0.12) : ShiftStyle.surface,
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct DawnIllustration: View {
    var size: CGFloat = 158
    var body: some View {
        ZStack {
            Circle().fill(ShiftStyle.accent.opacity(0.07)).frame(width: size, height: size)
            Circle().fill(ShiftStyle.accent.opacity(0.1)).frame(width: size * 0.73, height: size * 0.73)
            Image(systemName: "sun.horizon.fill").font(.system(size: size * 0.4, weight: .ultraLight)).foregroundStyle(ShiftStyle.accent)
        }
        .frame(maxWidth: .infinity).accessibilityHidden(true)
    }
}
