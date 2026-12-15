import SwiftUI
import AppKit

struct ContentView: View {
    @ObservedObject var shortcutManager: ShortcutManager
    @ObservedObject var appsViewModel: ApplicationsViewModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        NavigationSplitView {
            SidebarView(appsViewModel: appsViewModel, shortcutManager: shortcutManager)
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 320)
        } detail: {
            ShortcutListView(
                context: appsViewModel.selectedContext,
                shortcutManager: shortcutManager,
                appsViewModel: appsViewModel
            )
            // Largeur minimale portée par la colonne, pas par la fenêtre : un minWidth global fausse la cible
            // de l'animation de la barre latérale, qui finit par un saut
            .navigationSplitViewColumnWidth(min: 530, ideal: 670)
        }
        .frame(minHeight: 460)
        .onAppear {
            // Permet à l'AppDelegate de rouvrir cette fenêtre quand l'app est relancée
            (NSApp.delegate as? AppDelegate)?.openMainWindow = openWindow
        }
        .endsTextEditingOnClickOutside()
    }
}

struct ShortcutListView: View {
    let context: String
    @ObservedObject var shortcutManager: ShortcutManager
    @ObservedObject var appsViewModel: ApplicationsViewModel
    @ObservedObject private var secureInput = SecureInputMonitor.shared
    @FocusState private var focusedNameField: UUID?
    @Environment(\.undoManager) private var undoManager

    private var mappings: [ShortcutMapping] {
        shortcutManager.shortcutsForContext(context)
    }

    // Raccourcis de Tout le système exclus de l'application affichée
    private var excludedMappings: [ShortcutMapping] {
        context == "system" ? [] : shortcutManager.excludedSystemMappings(for: context)
    }

    // Applications de la barre latérale, proposées pour exclure un raccourci de Tout le système
    private var exclusionApps: [ExclusionApp] {
        guard context == "system" else { return [] }
        return appsViewModel.applications.map {
            ExclusionApp(id: $0.bundleIdentifier, name: appsViewModel.displayName(for: $0))
        }
    }

    // Les raccourcis souris ne sont pas touchés par la saisie sécurisée
    private var hasEnabledKeyboardShortcut: Bool {
        mappings.contains { $0.isEnabled && $0.sourceHotkey?.isMouseButton == false }
    }

    var body: some View {
        ScrollViewReader { proxy in
            Group {
                if mappings.isEmpty && excludedMappings.isEmpty {
                    emptyState
                } else {
                    Form {
                        if !shortcutManager.isAccessibilityEnabled {
                            Section {
                                AccessibilityWarning(shortcutManager: shortcutManager)
                            }
                        } else if secureInput.isEnabled, hasEnabledKeyboardShortcut {
                            Section {
                                SecureInputWarning(monitor: secureInput)
                            }
                        }
                        
                        if !mappings.isEmpty {
                            Section {
                                ForEach(mappings) { mapping in
                                    HotkeyMappingRow(
                                        mapping: binding(for: mapping),
                                        shortcutManager: shortcutManager,
                                        focusedNameField: $focusedNameField,
                                        onDuplicate: { appsViewModel.duplicateShortcut(id: mapping.id) },
                                        onDelete: { delete(mapping) },
                                        exclusionApps: exclusionApps,
                                        onAddApplication: { appsViewModel.addApplication() }
                                    )
                                    .id(mapping.id)
                                }
                            } header: {
                                ShortcutColumnsHeader()
                            }
                        }

                        if !excludedMappings.isEmpty {
                            Section("Excluded Shortcuts") {
                                ForEach(excludedMappings) { mapping in
                                    ExcludedMappingRow(mapping: mapping) {
                                        shortcutManager.setExcluded(false, mappingID: mapping.id, bundleIdentifier: context)
                                    }
                                }
                            }
                        }
                    }
                    .formStyle(.grouped)
                }
            }
            .onChange(of: focusedNameField) { _, field in
                // Les frappes dans le nom ne doivent pas être capturées par un enregistrement en cours
                if field != nil {
                    RecordingManager.shared.stop()
                }
            }
            .onChange(of: appsViewModel.mappingToFocus) { _, id in
                guard let id else { return }
                // Laisse la ligne apparaître dans le formulaire avant d'y défiler
                DispatchQueue.main.async {
                    withAnimation { proxy.scrollTo(id, anchor: .center) }
                    focusedNameField = id
                    appsViewModel.mappingToFocus = nil
                }
            }
        }
        .navigationTitle(title)
        .navigationSubtitle(subtitle)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    appsViewModel.addShortcut()
                } label: {
                    // SwiftUI laisse le texte collé au bord droit de l'élément : on rééquilibre
                    Label("Add Shortcut", systemImage: "plus")
                        .labelStyle(.titleAndIcon)
                        .padding(.trailing, 6)
                }
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No shortcuts", systemImage: "keyboard")
        } description: {
            if context == "system" {
                Text("Add shortcuts that apply to the entire system")
            } else {
                Text("Add shortcuts specific to this application")
            }
            if !shortcutManager.isAccessibilityEnabled {
                Text("Custom Shortcuts needs Accessibility access to detect and replace your shortcuts.")
            }
        } actions: {
            Button("Add Shortcut") {
                appsViewModel.addShortcut()
            }
            .buttonStyle(.borderedProminent)
            
            if !shortcutManager.isAccessibilityEnabled {
                Button("Open System Settings…") {
                    shortcutManager.openAccessibilitySettings()
                }
            }
        }
    }
    
    // Suppression annulable avec ⌘Z (Édition > Annuler)
    private func delete(_ mapping: ShortcutMapping) {
        guard let index = shortcutManager.mappings.firstIndex(where: { $0.id == mapping.id }) else { return }
        let deletedMapping = shortcutManager.mappings[index]
        shortcutManager.deleteMapping(id: mapping.id)
        
        undoManager?.registerUndo(withTarget: shortcutManager) { [appsViewModel] shortcutManager in
            MainActor.assumeIsolated {
                // L'application a pu être retirée entre-temps : le raccourci restauré serait invisible mais actif
                let contextExists = deletedMapping.context == "system"
                    || appsViewModel.applications.contains { $0.bundleIdentifier == deletedMapping.context }
                guard contextExists else { return }
                shortcutManager.insertMapping(deletedMapping, at: index)
            }
        }
        undoManager?.setActionName(NSLocalizedString("Delete Shortcut", comment: "Undo action name"))
    }

    private func binding(for mapping: ShortcutMapping) -> Binding<ShortcutMapping> {
        Binding(
            get: { shortcutManager.mappings.first(where: { $0.id == mapping.id }) ?? mapping },
            set: { shortcutManager.updateMapping($0) }
        )
    }

    private var title: String {
        if context == "system" {
            return NSLocalizedString("Entire System", comment: "")
        } else if let app = appsViewModel.applications.first(where: { $0.bundleIdentifier == context }) {
            return appsViewModel.displayName(for: app)
        } else {
            return NSLocalizedString("Application", comment: "")
        }
    }

    private var subtitle: Text {
        guard !mappings.isEmpty else { return Text(verbatim: "") }
        let enabledCount = mappings.filter(\.isEnabled).count
        return Text("Enabled: \(enabledCount) of \(mappings.count)")
    }
}

// Avertissement en tête de liste tant que l'accès Accessibilité n'est pas accordé : sans lui aucun raccourci ne fonctionne
struct AccessibilityWarning: View {
    @ObservedObject var shortcutManager: ShortcutManager
    
    var body: some View {
        LabeledContent {
            Button("Open System Settings…") {
                shortcutManager.openAccessibilitySettings()
            }
        } label: {
            Label {
                Text("Accessibility access required")
                Text("Custom Shortcuts needs Accessibility access to detect and replace your shortcuts.")
                    // Largeur stable : un texte qui se recompose à chaque image interrompt l'animation de la barre latérale
                    .frame(maxWidth: 340, alignment: .leading)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        }
    }
}

// Avertissement tant que la saisie sécurisée est active : macOS ne transmet alors plus les frappes aux raccourcis
struct SecureInputWarning: View {
    @ObservedObject var monitor: SecureInputMonitor

    var body: some View {
        Label {
            Text("Keyboard shortcuts paused")
            Group {
                if let culprit = monitor.lastCulprit, monitor.suspects.contains(culprit) {
                    Text("Another app has turned on Secure Keyboard Entry. Quit \(culprit) to resume them.")
                } else if !monitor.suspects.isEmpty {
                    Text("Another app has turned on Secure Keyboard Entry. Try quitting \(ListFormatter.localizedString(byJoining: monitor.suspects)).")
                } else {
                    Text("Another app has turned on Secure Keyboard Entry. Quit the app showing a password field, or log out and back in.")
                }
            }
            // Largeur stable : un texte qui se recompose à chaque image interrompt l'animation de la barre latérale
            .frame(maxWidth: 460, alignment: .leading)
        } icon: {
            Image(systemName: "lock.fill")
                .foregroundStyle(.orange)
        }
    }
}

// Sur macOS, cliquer sur une zone non focalisable ne retire pas le focus d'un champ texte :
// un clic hors d'un champ termine donc l'édition en cours, comme dans le Finder
private struct EndTextEditingOnClickOutside: ViewModifier {
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onAppear {
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
                    guard let window = event.window,
                          // Pas le popover de saisie : il doit garder le focus sur son champ « Touche »
                          window.styleMask.contains(.titled),
                          window.firstResponder is NSText,
                          let clickedView = window.contentView?.superview?.hitTest(event.locationInWindow),
                          !(clickedView is NSText || clickedView is NSTextField) else {
                        return event
                    }
                    // Après le traitement du clic, pour ne pas gêner le contrôle cliqué
                    DispatchQueue.main.async {
                        window.makeFirstResponder(nil)
                    }
                    return event
                }
            }
            .onDisappear {
                if let monitor {
                    NSEvent.removeMonitor(monitor)
                }
                monitor = nil
            }
    }
}

extension View {
    func endsTextEditingOnClickOutside() -> some View {
        modifier(EndTextEditingOnClickOutside())
    }
}

#Preview {
    ContentView(shortcutManager: .shared, appsViewModel: ApplicationsViewModel())
}
