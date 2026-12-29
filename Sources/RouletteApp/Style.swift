import SwiftUI

/// The house style for everything drawn over the 3D view.
///
/// The room carries the brass and the colour; the interface stays out of its way: one typeface
/// (Avenir Next) in sentence case, ivory text held off the room by a soft shadow, no panels, and a
/// single solid ivory button for the action that matters. No gradients, no outlines, no glow, no
/// letter-spaced capitals.
enum UI {
    static let family = "Avenir Next"
    /// Fingers instead of a pointer: larger targets, and a way back that is not a key.
    #if os(macOS)
    static let touch = Review.tablet != nil
    #else
    static let touch = true
    #endif
    /// Words that name a key belong to the Mac; the iPad has a button for each.
    static func key(_ s: String) -> String { touch ? "" : s }

    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Font.custom(family, size: touch ? max(size + 1, 14) : max(size, 11)).weight(weight)
    }

    static let ink = Color(red: 0.93, green: 0.91, blue: 0.87)
    static let dim = ink.opacity(0.58)
    static let faint = ink.opacity(0.32)
    static let panel = Color(red: 0.055, green: 0.06, blue: 0.058).opacity(0.86)
    static let solid = Color(red: 0.055, green: 0.06, blue: 0.058)
    static let well = Color(red: 0.055, green: 0.06, blue: 0.058).opacity(0.78)
    static let wellHover = Color(red: 0.16, green: 0.165, blue: 0.16).opacity(0.9)
    static let primary = Color(red: 0.93, green: 0.91, blue: 0.87)
    static let onPrimary = Color(red: 0.07, green: 0.07, blue: 0.07)
    /// The one colour the interface uses for news: a win, the player to act.
    static let signal = Color(red: 0.86, green: 0.33, blue: 0.22)
    static let radius: CGFloat = 3

    /// "RAISE TO 30" -> "Raise to 30". Labels arrive in capitals from older code and the games.
    static func sentence(_ s: String) -> String {
        guard s == s.uppercased(), s.contains(where: \.isLetter) else { return s }
        let lower = s.lowercased()
        guard let i = lower.firstIndex(where: \.isLetter) else { return lower }
        return lower.replacingCharacters(in: i...i, with: lower[i...i].uppercased())
    }
}

/// Small pieces every table's control bar shares.
enum HUDStyle {
    static func figure(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(UI.sentence(label)).font(UI.font(12)).foregroundStyle(UI.dim)
            Text(value).font(UI.font(19, .medium)).monospacedDigit()
        }
    }

    static func button(_ title: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(UI.sentence(title)) }
            .buttonStyle(HouseButton(prominent: prominent))
    }

    static func label(_ s: String) -> some View {
        Text(UI.sentence(s)).font(UI.font(11, .medium)).foregroundStyle(UI.dim)
    }
}

struct HouseButton: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    /// Secondary actions are words over the room, held off it by a soft shadow; only the one action that
    /// matters is a solid ivory button.
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(UI.font(14, .medium))
            .lineLimit(1)
            .foregroundStyle(prominent ? UI.onPrimary : UI.ink.opacity(configuration.isPressed ? 0.6 : (hovering ? 1 : 0.88)))
            .padding(.horizontal, prominent ? (UI.touch ? 16 : 14) : (UI.touch ? 10 : 6))
            .frame(minWidth: UI.touch ? 48 : 0, minHeight: UI.touch ? 46 : 32)
            .background { if prominent { RoundedRectangle(cornerRadius: UI.radius).fill(UI.primary.opacity(configuration.isPressed ? 0.8 : (hovering ? 1 : 0.92))) } }
            .shadow(color: .black.opacity(prominent ? 0 : 1), radius: 1.5).shadow(color: .black.opacity(prominent ? 0 : 0.85), radius: 6)
            .opacity(enabled ? 1 : 0.4)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}
