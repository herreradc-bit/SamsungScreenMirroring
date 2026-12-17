import AppKit
import SwiftUI

struct MirrorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var controller = MirrorController.shared

    var body: some Scene {
        WindowGroup("Samsung Mirror") {
            ContentView()
                .environmentObject(controller)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 940, height: 720)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Necesario cuando se ejecuta como binario suelto (swift run), sin .app.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Al salir, detiene la reproducción en la tele antes de cerrar.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let c = MirrorController.shared
        guard c.isActive else { return .terminateNow }
        Task { @MainActor in
            await c.stopAsync()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
