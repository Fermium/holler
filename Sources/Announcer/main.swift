import AppKit

MainActor.assumeIsolated {
    // --snapshots <dir> renders the overlay and Settings offscreen to PNGs, then quits.
    if Snapshots.run(args: CommandLine.arguments) { exit(0) }
    // --demo-clips <dir> renders the demo videos offscreen, sound included, without playing anything.
    if DemoClips.run(args: CommandLine.arguments) { exit(0) }
    if KokoroBench.run(args: CommandLine.arguments) { exit(0) }
    if ChimeBench.run(args: CommandLine.arguments) { exit(0) }
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
