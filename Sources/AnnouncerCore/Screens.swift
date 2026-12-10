import CoreGraphics
import Foundation

/// Which screens a message shows on.
public enum ScreenChoice: String, Sendable, CaseIterable {
    /// Every connected screen at once.
    case all
    /// The screen the pointer is on.
    case pointer
    /// The screen with the menu bar.
    case main

    /// Also takes the words people tend to write.
    public init?(word: String) {
        switch word.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: " ", with: "_") {
        case "all", "all_screens", "every", "everywhere": self = .all
        case "pointer", "screen_with_the_pointer", "mouse", "cursor", "active": self = .pointer
        case "main", "main_screen", "primary": self = .main
        default: return nil
        }
    }
}

/// A connected screen, as AppKit describes it, without AppKit.
public struct ScreenInfo: Sendable, Equatable {
    public var id: UInt32
    /// In global points, with the main screen's origin at zero.
    public var frame: CGRect
    public var scale: Double

    public init(id: UInt32, frame: CGRect, scale: Double = 2) {
        self.id = id
        self.frame = frame
        self.scale = scale
    }
}

public enum ScreenPicker {
    /// The screens to cover, in the order given. The main screen is the first, as in NSScreen.screens.
    /// The pointer falls back to the main screen when it's in a gap between screens.
    public static func select(_ choice: ScreenChoice, screens: [ScreenInfo], pointer: CGPoint) -> [ScreenInfo] {
        guard let main = screens.first else { return [] }
        switch choice {
        case .all: return screens
        case .main: return [main]
        case .pointer: return [screens.first { contains($0.frame, pointer) } ?? main]
        }
    }

    /// After screens come or go while a message shows: which panels to close, which to add, which to move.
    /// For one-screen choices the screen keeps its place while it stays connected, so a message doesn't jump.
    public static func update(_ choice: ScreenChoice, showing: [ScreenInfo], screens: [ScreenInfo], pointer: CGPoint)
        -> (remove: [UInt32], add: [ScreenInfo], move: [ScreenInfo]) {
        let target: [ScreenInfo]
        if choice != .all, let kept = showing.first, let now = screens.first(where: { $0.id == kept.id }) {
            target = [now]
        } else {
            target = select(choice, screens: screens, pointer: pointer)
        }
        let targetIDs = Set(target.map(\.id)), showingIDs = Set(showing.map(\.id))
        let remove = showing.map(\.id).filter { !targetIDs.contains($0) }
        let add = target.filter { !showingIDs.contains($0.id) }
        let move = target.filter { t in showing.contains { $0.id == t.id && ($0.frame != t.frame || $0.scale != t.scale) } }
        return (remove, add, move)
    }

    /// AppKit's rule: the bottom and left edges are inside, the top and right edges are not.
    static func contains(_ r: CGRect, _ p: CGPoint) -> Bool {
        p.x >= r.minX && p.x < r.maxX && p.y >= r.minY && p.y < r.maxY
    }
}
