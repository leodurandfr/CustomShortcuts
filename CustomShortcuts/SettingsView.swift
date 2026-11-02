import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @ObservedObject var shortcutManager: ShortcutManager
    @State private var loginItemStatus = SMAppService.mainApp.status

    var body: some View {
        Form {
            Section {
                Toggle("Open at Login", isOn: Binding(
                    get: { loginItemStatus == .enabled },
                    set: setOpenAtLogin
                ))
            } footer: {
                // macOS peut bloquer l'élément d'ouverture tant que l'utilisateur ne l'a pas autorisé
                if loginItemStatus == .requiresApproval {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Allow Custom Shortcuts in Login Items to open it at login.")
                            .foregroundStyle(.secondary)
                        Button("Open Login Items Settings…") {
                            SMAppService.openSystemSettingsLoginItems()
                        }
                    }
                }
            }

            Section {
                LabeledContent("Accessibility") {
                    if shortcutManager.isAccessibilityEnabled {
                        Label("Allowed", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button("Open System Settings…") {
                            shortcutManager.openAccessibilitySettings()
                        }
                    }
                }
            } header: {
                Text("Permissions")
            } footer: {
                Text("Custom Shortcuts needs Accessibility access to detect and replace your shortcuts.")
                    .foregroundStyle(.secondary)
            }

            Section("Configuration") {
                LabeledContent("Shortcuts file") {
                    HStack {
                        Button("Import…") {
                            ShortcutsTransfer.importShortcuts(into: shortcutManager)
                        }
                        Button("Export…") {
                            ShortcutsTransfer.exportShortcuts(from: shortcutManager)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear(perform: refreshLoginItemStatus)
        // L'utilisateur a pu changer l'option depuis Réglages Système > Ouverture
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshLoginItemStatus()
        }
    }

    private func refreshLoginItemStatus() {
        loginItemStatus = SMAppService.mainApp.status
    }

    private func setOpenAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            print("Erreur lors de la modification du lancement au démarrage : \(error)")
        }
        refreshLoginItemStatus()
    }
}

#Preview {
    SettingsView(shortcutManager: .shared)
}
