import AppKit

MainActor.assumeIsolated {
    // Zaštita od duple instance: ako aplikacija sa istim Bundle ID-jem već radi, odmah se zatvori
    if let bundleId = Bundle.main.bundleIdentifier {
        let currentPid = ProcessInfo.processInfo.processIdentifier
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
        if running.contains(where: { $0.processIdentifier != currentPid }) {
            exit(0)
        }
    }

    let app = NSApplication.shared

    // Pozadinska Menu Bar aplikacija — bez ikone u Docku i bez pojave u Cmd+Tab
    app.setActivationPolicy(.accessory)

    // Držimo jaku referencu na delegate jer je NSApplication.delegate weak
    let delegate = AppDelegate()
    app.delegate = delegate

    app.run()
}
