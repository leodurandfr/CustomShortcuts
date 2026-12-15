// HotkeyMappingRow.swift
import SwiftUI

// Une ligne par raccourci : nom, ancien → nouveau raccourci, interrupteur et menu d'actions.
// Les colonnes s'alignent sur ShortcutColumnsHeader.
struct HotkeyMappingRow: View {
    @Binding var mapping: ShortcutMapping
    let shortcutManager: ShortcutManager
    var focusedNameField: FocusState<UUID?>.Binding
    let onDuplicate: () -> Void
    let onDelete: () -> Void
    // Raccourci de Tout le système : applications de la barre latérale où l'exclure
    var exclusionApps: [ExclusionApp] = []
    var onAddApplication: () -> Void = {}

    @State private var isEditingTarget = false
    @State private var isEditingSource = false
    @State private var isNameHovered = false

    private var isEditingName: Bool {
        focusedNameField.wrappedValue == mapping.id
    }

    private var isComplete: Bool {
        mapping.sourceHotkey != nil && mapping.targetHotkey != nil
    }

    private var isSystemShortcut: Bool {
        mapping.context == "system"
    }

    // Noms des applications exclues, dans l'ordre de la barre latérale
    private var excludedAppNames: [String] {
        exclusionApps.filter { mapping.excludedApps.contains($0.id) }.map(\.name)
    }

    var body: some View {
        HStack(spacing: ShortcutColumns.spacing) {
            VStack(alignment: .leading, spacing: 2) {
                TextField("Name", text: Binding(
                    get: { mapping.name ?? "" },
                    set: { mapping.name = $0.isEmpty ? nil : $0 }
                ), prompt: Text("Untitled shortcut"))
                .textFieldStyle(.plain)
                .labelsHidden()
                .focused(focusedNameField, equals: mapping.id)
                // Entrée ou Échap terminent l'édition
                .onSubmit { focusedNameField.wrappedValue = nil }
                .onExitCommand { focusedNameField.wrappedValue = nil }
                .padding(.horizontal, ShortcutColumns.namePadding)
                .padding(.vertical, 4)
                // Fond discret au survol (le nom est modifiable), vrai champ avec anneau de focus pendant l'édition
                .background {
                    if isEditingName {
                        EditingFieldBackground()
                    } else if isNameHovered {
                        RoundedRectangle(cornerRadius: EditingFieldBackground.cornerRadius)
                            .fill(.quaternary)
                    }
                }
                .onHover { isNameHovered = $0 }

                if !excludedAppNames.isEmpty {
                    Text("Except in \(ListFormatter.localizedString(byJoining: excludedAppNames))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, ShortcutColumns.namePadding)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Raccourci d'origine, renvoyé à l'application (un bouton de souris est rejoué par un clic)
            HotkeyRecorderField(
                hotkeyData: $mapping.targetHotkey,
                prompt: "Old shortcut",
                isDisabled: mapping.isEnabled,
                allowsMouseButtons: true,
                isEditingManually: $isEditingTarget
            )
            .help("Original shortcut, sent to the application")

            Image(systemName: "arrow.right")
                .foregroundStyle(.secondary)
                .frame(width: ShortcutColumns.arrowWidth)
                .accessibilityHidden(true)

            // Raccourci déclencheur : celui que l'utilisateur tapera désormais (bouton de souris accepté)
            HotkeyRecorderField(
                hotkeyData: $mapping.sourceHotkey,
                prompt: "New shortcut",
                isDisabled: mapping.isEnabled,
                allowsMouseButtons: true,
                isEditingManually: $isEditingSource
            )
            .help("Shortcut you will press instead")

            Toggle("Enabled", isOn: Binding(
                get: { mapping.isEnabled },
                set: setEnabled
            ))
            .toggleStyle(.switch)
            .controlSize(.mini)
            .labelsHidden()
            .frame(width: ShortcutColumns.switchWidth)
            .disabled(!isComplete && !mapping.isEnabled)
            .accessibilityLabel(mapping.name.map { Text(verbatim: $0) } ?? Text("Untitled shortcut"))
            .help(isComplete ? Text("Enable or disable this shortcut") : Text("Record both shortcuts to enable it"))

            // Comme dans Réglages Système (Wi-Fi…) : cercle au trait fin, sans fond, en gris secondaire
            Menu {
                actions
            } label: {
                Image(systemName: "ellipsis.circle")
                    .imageScale(.large)
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.button)
            // Style .plain : les autres styles de menu imposent une icône plus petite et blanche
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .accessibilityLabel("More")
            .frame(width: ShortcutColumns.menuWidth)
            .help("More")
        }
        .contextMenu { actions }
    }

    @ViewBuilder
    private var actions: some View {
        // Raccourcis interceptés par le système (ou impossibles à taper ici) : saisie caractère par caractère
        Button("Enter Old Shortcut Manually on Keyboard…", systemImage: "keyboard") {
            isEditingTarget = true
        }
        .disabled(mapping.isEnabled || mapping.targetHotkey?.isMouseButton == true)

        Button("Enter New Shortcut Manually on Keyboard…", systemImage: "keyboard") {
            isEditingSource = true
        }
        .disabled(mapping.isEnabled || mapping.sourceHotkey?.isMouseButton == true)

        if isSystemShortcut {
            Divider()
            // Une coche par application exclue ; la choisir à nouveau l'y réactive
            Menu("Exclude in Application", systemImage: "nosign") {
                ForEach(exclusionApps) { app in
                    Toggle(app.name, isOn: Binding(
                        get: { mapping.excludedApps.contains(app.id) },
                        set: { shortcutManager.setExcluded($0, mappingID: mapping.id, bundleIdentifier: app.id) }
                    ))
                }
                if exclusionApps.isEmpty {
                    Button("Add Application…", action: onAddApplication)
                }
            }
        }

        Divider()
        Button("Duplicate", systemImage: "plus.square.on.square", action: onDuplicate)
        Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
    }

    private func setEnabled(_ enabled: Bool) {
        guard enabled else {
            shortcutManager.disableShortcutMapping(id: mapping.id)
            return
        }
        guard let source = mapping.sourceHotkey, let target = mapping.targetHotkey else { return }

        do {
            try shortcutManager.enableShortcutMapping(id: mapping.id, from: source, to: target)
        } catch {
            print("Error enabling shortcut: \(error)")
        }
    }
}

// Application proposée dans le menu « Exclure dans une application »
struct ExclusionApp: Identifiable {
    let id: String   // bundleIdentifier
    let name: String
}

// Raccourci de Tout le système exclu de l'application affichée : lecture seule, grisé, avec « Réactiver »
struct ExcludedMappingRow: View {
    let mapping: ShortcutMapping
    let onReactivate: () -> Void

    var body: some View {
        HStack(spacing: ShortcutColumns.spacing) {
            Group {
                if let name = mapping.name {
                    Text(verbatim: name)
                } else {
                    Text("Untitled shortcut")
                }
            }
            .lineLimit(1)
            .padding(.horizontal, ShortcutColumns.namePadding)
            .frame(maxWidth: .infinity, alignment: .leading)

            keyLabel(mapping.targetHotkey)

            Image(systemName: "arrow.right")
                .frame(width: ShortcutColumns.arrowWidth)
                .accessibilityHidden(true)

            keyLabel(mapping.sourceHotkey)

            Button("Reactivate", action: onReactivate)
                .controlSize(.small)
                .fixedSize()
                .frame(minWidth: ShortcutColumns.switchWidth + ShortcutColumns.spacing + ShortcutColumns.menuWidth, alignment: .trailing)
        }
        .foregroundStyle(.secondary)
    }

    private func keyLabel(_ hotkey: HotkeyData?) -> some View {
        Group {
            if let hotkey {
                Text(verbatim: hotkey.displayString)
            } else {
                Text("Not Set")
            }
        }
        .lineLimit(1)
        .frame(width: HotkeyRecorderField.width)
    }
}

// Dimensions partagées par l'en-tête et les lignes pour aligner les colonnes
enum ShortcutColumns {
    static let spacing: CGFloat = 10
    static let namePadding: CGFloat = 6
    static let arrowWidth: CGFloat = 14
    static let switchWidth: CGFloat = 36
    static let menuWidth: CGFloat = 24
}

struct ShortcutColumnsHeader: View {
    var body: some View {
        HStack(spacing: ShortcutColumns.spacing) {
            Text("Name")
                .padding(.leading, ShortcutColumns.namePadding)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Old shortcut")
                .frame(width: HotkeyRecorderField.width)
            Color.clear
                .frame(width: ShortcutColumns.arrowWidth, height: 1)
            Text("New shortcut")
                .frame(width: HotkeyRecorderField.width)
            Color.clear
                .frame(width: ShortcutColumns.switchWidth + ShortcutColumns.spacing + ShortcutColumns.menuWidth, height: 1)
        }
        .lineLimit(1)
    }
}

// Apparence commune d'un champ en cours d'édition (nom ou raccourci en écoute) :
// rectangle arrondi, fond de champ texte neutre et anneau de focus
struct EditingFieldBackground: View {
    static let cornerRadius: CGFloat = 6

    var body: some View {
        RoundedRectangle(cornerRadius: Self.cornerRadius)
            .fill(Color(nsColor: .textBackgroundColor))
            .strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 2.5)
    }
}
