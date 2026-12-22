// Created by Amirali Yazdani on 10/16/26.
import Foundation
import MPWinCore

#if canImport(SwiftUI)
import AppKit
import SwiftUI

/// Forces the app to behave like a normal, frontmost, keyboard-focused macOS
/// application. This matters because this target is a Swift Package
/// executable: when it's launched straight from Xcode's default scheme for a
/// SwiftPM product (rather than as a proper double-clicked .app bundle), macOS
/// sometimes does not treat the process as a standard foreground GUI app.
/// The window can appear without ever becoming key, which makes text views
/// such as the source editor look "frozen" — clicking into them does nothing
/// because the window never actually has keyboard focus.
final class MultiPascalMacAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--capture-screenshots") {
            captureScreenshots()
            return
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    @MainActor
    private func captureScreenshots() {
        let dir = URL(fileURLWithPath: "docs/screenshots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let model = MPWinAppModel()
        let sample = MPWinAppModel.samples.first { $0.id == "matrix" } ?? MPWinAppModel.samples[0]
        let size = CGSize(width: 1100, height: 780)

        // 1. Workspace
        model.openSample(sample)
        _ = model.compile()
        renderScreenshot(ContentView(model: model), size: size, to: dir.appendingPathComponent("01-workspace.png").path)

        // 2. Debugger (paused at breakpoint inside FORALL)
        model.openSample(sample)
        model.runSynchronously(breakpoints: [24])
        model.selectedTab = .output
        renderScreenshot(ContentView(model: model), size: size, to: dir.appendingPathComponent("02-debugger.png").path)

        // 3. Processes
        model.selectedTab = .processes
        renderScreenshot(ContentView(model: model), size: size, to: dir.appendingPathComponent("03-processes.png").path)

        // 4. Activity
        model.openSample(sample)
        model.runSynchronously()
        model.selectedTab = .activity
        renderScreenshot(ContentView(model: model), size: size, to: dir.appendingPathComponent("04-activity.png").path)

        // 5. Settings
        let settingsSize = CGSize(width: 580, height: 620)
        renderScreenshot(SettingsView(preferences: MPPreferences.shared), size: settingsSize, to: dir.appendingPathComponent("05-settings.png").path)

        print("Captured all screenshots into docs/screenshots/")
        exit(0)
    }

    @MainActor
    private func renderScreenshot<V: View>(_ view: V, size: CGSize, to path: String) {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .resizable],
                              backing: .buffered, defer: false)
        switch MPPreferences.shared.appearance {
        case .light: window.appearance = NSAppearance(named: .aqua)
        case .dark: window.appearance = NSAppearance(named: .darkAqua)
        case .system: break
        }
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        window.contentView = hosting
        window.orderBack(nil)
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        ensureTextLayout(in: hosting)
        window.displayIfNeeded()
        guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        window.orderOut(nil)
        if let data = bitmap.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }

    @MainActor
    private func ensureTextLayout(in view: NSView) {
        if let textView = view as? NSTextView,
           let layoutManager = textView.layoutManager,
           let container = textView.textContainer {
            layoutManager.ensureLayout(for: container)
            textView.needsDisplay = true
        }
        for subview in view.subviews {
            ensureTextLayout(in: subview)
        }
    }
}

@main
struct MultiPascalMacApp: App {
    @NSApplicationDelegateAdaptor(MultiPascalMacAppDelegate.self) private var appDelegate
    @StateObject private var model = MPWinAppModel()

    var body: some Scene {
        WindowGroup("Multi-Pascal Mac") {
            ContentView(model: model)
                .frame(minWidth: 900, minHeight: 720)
                .onOpenURL { url in
                    guard url.pathExtension.lowercased() == "mpf" else { return }
                    model.loadSource(url: url)
                }
        }
        .commands {
            MultiPascalCommands(model: model)
        }
        .windowToolbarStyle(.unified)
    }
}
#else

@main
struct MultiPascalMacFallback {
    static func main() {
        print("Multi-Pascal Mac is a macOS SwiftUI application. Build this target on macOS.")
    }
}
#endif
