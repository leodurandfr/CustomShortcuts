import SwiftUI
import AppKit

@main
struct CustomShortcutsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    // Une seule instance partagée par la fenêtre, les menus et la barre des menus
    @StateObject private var shortcutManager = ShortcutManager.shared
    @StateObject private var appsViewModel = ApplicationsViewModel()

    init() {
        UserDefaults.standard.set(false, forKey: "NSFullScreenMenuItemEverywhere")
    }

    var body: some Scene {
        Window("Custom Shortcuts", id: MainWindow.id) {
            ContentView(shortcutManager: shortcutManager, appsViewModel: appsViewModel)
        }
        .defaultSize(width: 900, height: 620)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.presented)
        .commands {
            AppCommands(appsViewModel: appsViewModel, shortcutManager: shortcutManager)
        }

        Settings {
            SettingsView(shortcutManager: shortcutManager)
        }

        MenuBarExtra("Custom Shortcuts", image: "MenuBarIcon") {
            MenuBarMenu()
        }
    }
}

enum MainWindow {
    static let id = "main"

    // Passe en app « normale » avant d'activer : sinon la barre des menus de l'app précédente reste affichée
    @MainActor
    static func show(using openWindow: OpenWindowAction) {
        NSApp.setActivationPolicy(.regular)
        openWindow(id: id)
        NSApp.activate()
    }
}

struct MenuBarMenu: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button("Open Custom Shortcuts") {
            MainWindow.show(using: openWindow)
        }
        .keyboardShortcut("o")

        Button("Settings…") {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
            openSettings()
        }
        .keyboardShortcut(",")

        Divider()

        Button("Quit Custom Shortcuts") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    // Fournie par la fenêtre principale à sa première apparition (l'AppDelegate n'a pas accès à openWindow)
    var openMainWindow: OpenWindowAction?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        observeWindows()
        // Démarre la surveillance de la saisie sécurisée même si aucune fenêtre ne s'ouvre
        _ = SecureInputMonitor.shared
        // Réactive aussi les raccourcis enregistrés une fois l'autorisation confirmée
        ShortcutManager.shared.requestAccessibilityPermissions()
    }

    // L'app reste active dans la barre des menus une fois la fenêtre fermée
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    // Relancer l'app (Finder, Spotlight…) ramène toujours la fenêtre principale, même si les Réglages sont ouverts
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let openMainWindow {
            MainWindow.show(using: openMainWindow)
            return false
        }
        return true
    }

    // L'icône du Dock n'apparaît que tant qu'une fenêtre de l'app (principale ou Réglages) est ouverte
    private func observeWindows() {
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Self.updateActivationPolicy() }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { _ in
            // La fenêtre est encore visible pendant la notification : on attend qu'elle soit fermée
            DispatchQueue.main.async {
                Self.updateActivationPolicy()
            }
        }
    }

    private static func updateActivationPolicy() {
        let hasAppWindow = NSApp.windows.contains { window in
            window.isVisible && window.styleMask.contains(.titled) && !(window is NSPanel)
        }
        let policy: NSApplication.ActivationPolicy = hasAppWindow ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
        }
    }
}
