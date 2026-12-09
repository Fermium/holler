import Foundation

/// Type sizes for the overlay: short messages read across the room, long ones still fit.
public enum TypeScale {
    /// Point size for the message on a card of this width.
    public static func message(characters: Int, width: Double) -> Double {
        let base: Double = switch characters {
        case ..<28: 104
        case ..<64: 80
        case ..<130: 62
        case ..<260: 46
        default: 34
        }
        return (base * widthFactor(width)).rounded()
    }

    /// The title sits above the message, smaller and quieter.
    public static func title(width: Double) -> Double {
        (30 * widthFactor(width)).rounded()
    }

    /// Cards are designed at 1200 points wide; narrower displays scale down, wider ones a little up.
    static func widthFactor(_ width: Double) -> Double {
        min(1.15, max(0.55, width / 1200))
    }

    /// The card's width on a display: most of it, but never a full-bleed line length.
    public static func cardWidth(screenWidth: Double) -> Double {
        min(1280, (screenWidth * 0.78).rounded())
    }
}
