import FermiumCore
import FermiumUI
import FermiumUpdates
import Foundation
import SwiftUI

@MainActor
enum Services {
    static let updater = SparkleUpdater(live: Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil)
    static let loginItem = LoginItem()

    struct Pane {
        let title: String
        let symbol: String
        let view: () -> AnyView
    }

    static let panes: [Pane] = [
        Pane(title: "General", symbol: "gearshape") { AnyView(GeneralPane()) },
        Pane(title: "Sound", symbol: "speaker.wave.2") { AnyView(SoundPane()) },
        Pane(title: "Voice", symbol: "waveform") { AnyView(VoicePane()) },
        Pane(title: "API", symbol: "point.3.connected.trianglepath.dotted") { AnyView(APIPane()) },
        Pane(title: "About", symbol: "info.circle") { AnyView(AboutPane()) },
    ]

    static let settings = SettingsWindow(panes: panes.map { p in SettingsPane(title: p.title, symbol: p.symbol) { p.view() } })
}
