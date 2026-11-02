// CustomCommands.swift
import SwiftUI
import AppKit

struct AppCommands: Commands {
    @ObservedObject var appsViewModel: ApplicationsViewModel
    let shortcutManager: ShortcutManager

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Custom Shortcuts") {
                showAboutPanel()
            }
        }

        CommandGroup(replacing: .newItem) {
            Button("New Shortcut") {
                appsViewModel.addShortcut()
            }
            .keyboardShortcut("n")

            Button("Add Application…") {
                appsViewModel.addApplication()
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
        }

        CommandGroup(replacing: .importExport) {
            Button("Import Shortcuts…") {
                ShortcutsTransfer.importShortcuts(into: shortcutManager)
            }
            .keyboardShortcut("i")

            Button("Export Shortcuts…") {
                ShortcutsTransfer.exportShortcuts(from: shortcutManager)
            }
            .keyboardShortcut("e")
        }

        SidebarCommands()

        CommandGroup(replacing: .help) { }
    }

    private func showAboutPanel() {
        let credits = NSMutableAttributedString(
            string: String(format: NSLocalizedString("Application made by %@", comment: "About panel credits"), "Léo Durand") + "\n\n",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.labelColor
            ]
        )
        credits.append(NSAttributedString(
            string: "leodurand.com",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.linkColor,
                .link: URL(string: "https://www.leodurand.com/?ref=app")!
            ]
        ))

        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}

extension Notification.Name {
    static let shortcutsImported = Notification.Name("shortcutsImported")
}

// Import / export de la configuration en JSON (dossier Téléchargements par défaut)
@MainActor
enum ShortcutsTransfer {
    private static var downloadsDirectory: URL? {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    }

    static func exportShortcuts(from shortcutManager: ShortcutManager) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Custom-Shortcuts.json"
        panel.directoryURL = downloadsDirectory

        panel.begin { response in
            if response == .OK, let url = panel.url {
                shortcutManager.exportShortcuts(to: url)
            }
        }
    }

    static func importShortcuts(into shortcutManager: ShortcutManager) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.directoryURL = downloadsDirectory

        panel.begin { response in
            if response == .OK, let url = panel.url {
                Task { @MainActor in
                    shortcutManager.importShortcuts(from: url)
                    NotificationCenter.default.post(name: .shortcutsImported, object: nil)
                }
            }
        }
    }
}
