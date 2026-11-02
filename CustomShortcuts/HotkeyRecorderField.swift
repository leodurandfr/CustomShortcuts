// HotkeyRecorderField.swift
import SwiftUI

// Un seul champ enregistre à la fois : démarrer un enregistrement arrête le précédent
@MainActor
final class RecordingManager: ObservableObject {
    static let shared = RecordingManager()

    @Published private(set) var recordingFieldID: UUID?
    private var eventMonitor: Any?
    // Champ dont l'enregistrement vient d'être arrêté par un clic, et numéro de ce clic
    private var lastClickStop: (fieldID: UUID, eventNumber: Int)?

    private init() {
        // Passer à une autre app annule l'enregistrement, comme un clic ailleurs
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { RecordingManager.shared.stop() }
        }
    }

    func start(fieldID: UUID, matching mask: NSEvent.EventTypeMask, handler: @escaping (NSEvent) -> NSEvent?) {
        stop()
        recordingFieldID = fieldID
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: mask, handler: handler)
    }

    // Avec un identifiant, n'arrête que si c'est bien ce champ qui enregistre
    func stop(fieldID: UUID? = nil) {
        if let fieldID, fieldID != recordingFieldID { return }
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
        }
        eventMonitor = nil
        recordingFieldID = nil
    }

    // Un clic n'importe où arrête l'enregistrement. Si ce clic visait le champ lui-même,
    // son action arrive juste après et ne doit pas relancer l'enregistrement.
    func stopForClick(_ event: NSEvent) {
        if let recordingFieldID {
            lastClickStop = (recordingFieldID, event.eventNumber)
        }
        stop()
    }

    // L'action du bouton arrive au relâchement, qui porte le même numéro que l'appui
    func wasJustStoppedByClick(fieldID: UUID) -> Bool {
        guard let lastClickStop, lastClickStop.fieldID == fieldID else { return false }
        self.lastClickStop = nil
        return NSApp.currentEvent?.eventNumber == lastClickStop.eventNumber
    }
}

struct HotkeyRecorderField: View {
    @Binding var hotkeyData: HotkeyData?
    let prompt: LocalizedStringKey
    let isDisabled: Bool
    // Accepte les boutons de souris (milieu, latéraux…) en plus des touches du clavier
    let allowsMouseButtons: Bool

    // Saisie au clavier (popover), ouverte depuis le menu de la ligne ou le clic droit sur le champ
    @Binding var isEditingManually: Bool

    // Largeur commune : les champs s'alignent en colonnes sous l'en-tête de la liste
    static let width: CGFloat = 140

    @ObservedObject private var recordingManager = RecordingManager.shared
    @State private var id = UUID()
    @State private var isHovered = false

    init(hotkeyData: Binding<HotkeyData?>, prompt: LocalizedStringKey, isDisabled: Bool, allowsMouseButtons: Bool = false, isEditingManually: Binding<Bool>) {
        self._hotkeyData = hotkeyData
        self.prompt = prompt
        self.isDisabled = isDisabled
        self.allowsMouseButtons = allowsMouseButtons
        self._isEditingManually = isEditingManually
    }

    private var isRecording: Bool {
        recordingManager.recordingFieldID == id
    }

    // Un bouton de souris ne peut pas être saisi au clavier : il s'enregistre uniquement par clic
    private var canEditManually: Bool {
        !isDisabled && hotkeyData?.isMouseButton != true
    }

    // Icône clavier dans le champ, à droite, au survol (ou tant que la saisie manuelle est ouverte)
    private var showsManualEditButton: Bool {
        canEditManually && !isRecording && (isHovered || isEditingManually)
    }

    var body: some View {
        recordButton
            .frame(width: Self.width)
            .popover(isPresented: $isEditingManually, arrowEdge: .bottom) {
                ManualShortcutPopover(hotkeyData: $hotkeyData, isPresented: $isEditingManually)
            }
            .contextMenu {
                if !isDisabled {
                    Button("Enter Shortcut Manually on Keyboard…", systemImage: "keyboard") {
                        isEditingManually = true
                    }
                    .disabled(!canEditManually)
                    Button("Clear", systemImage: "xmark.circle", role: .destructive) {
                        hotkeyData = nil
                    }
                    .disabled(hotkeyData == nil)
                }
            }
            .onChange(of: isEditingManually) { _, isEditing in
                // Arrête tout enregistrement, même d'un autre champ : il capturerait les frappes du popover
                if isEditing {
                    recordingManager.stop()
                }
            }
            .onChange(of: isDisabled) { _, disabled in
                if disabled {
                    recordingManager.stop(fieldID: id)
                }
            }
            .onDisappear {
                recordingManager.stop(fieldID: id)
            }
    }

    // Un seul bouton (son identité, donc le focus clavier, survit à l'enregistrement) : seul son contour change
    private var recordButton: some View {
        Button(action: toggleRecording) {
            label
                .foregroundStyle(isRecording || hotkeyData != nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: EditingFieldBackground.cornerRadius))
        .overlay {
            // En écoute : même apparence qu'un nom en cours d'édition (EditingFieldBackground)
            if isRecording {
                EditingFieldBackground()
                    .overlay { label }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        // L'icône se pose par-dessus le champ : le texte, centré, ne bouge pas au survol
        .overlay(alignment: .trailing) {
            if showsManualEditButton {
                Button {
                    isEditingManually = true
                } label: {
                    Image(systemName: "keyboard")
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .frame(maxHeight: .infinity)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Enter Shortcut Manually on Keyboard")
                .accessibilityLabel("Enter Shortcut Manually on Keyboard")
            }
        }
        .onHover { isHovered = $0 }
        .disabled(isDisabled)
        .accessibilityLabel(Text(prompt))
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(isRecording ? Text("Recording. Press Escape to cancel.") : Text("Press to record a new shortcut"))
    }

    private var label: some View {
        Group {
            if isRecording {
                allowsMouseButtons ? Text("Press keys or click…") : Text("Press keys…")
            } else if let hotkeyData {
                Text(verbatim: hotkeyData.displayString)
            } else {
                // Court, pour ne pas passer sous l'icône clavier : la colonne porte déjà le nom du champ
                Text("Not Set")
            }
        }
        .lineLimit(1)
        .truncationMode(.middle)
        .frame(width: Self.width - 24)
    }

    private var accessibilityValue: Text {
        if let hotkeyData {
            return Text(verbatim: hotkeyData.displayString)
        }
        return Text("None")
    }

    private func toggleRecording() {
        if isRecording {
            recordingManager.stop(fieldID: id)
        } else if !recordingManager.wasJustStoppedByClick(fieldID: id) {
            startRecording()
        }
    }

    private func startRecording() {
        let fieldID = id
        let hotkeyData = $hotkeyData
        var eventMask: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown]
        if allowsMouseButtons {
            eventMask.insert(.otherMouseDown)
        }

        recordingManager.start(fieldID: fieldID, matching: eventMask) { event in
            // Le moniteur local est appelé sur le thread principal ; seul « événement consommé » en ressort
            let isConsumed = MainActor.assumeIsolated {
                let recordingManager = RecordingManager.shared
                guard recordingManager.recordingFieldID == fieldID else { return false }

                // Clics gauche et droit : ils pilotent l'interface et annulent l'enregistrement
                if event.type == .leftMouseDown || event.type == .rightMouseDown {
                    recordingManager.stopForClick(event)
                    return false
                }

                let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

                // Autres boutons de souris : deviennent le raccourci
                if event.type == .otherMouseDown {
                    hotkeyData.wrappedValue = HotkeyData(mouseButton: event.buttonNumber, modifiers: modifiers)
                    recordingManager.stop(fieldID: fieldID)
                    return true
                }

                // Échap annule l'enregistrement
                if event.keyCode == 53 {
                    recordingManager.stop(fieldID: fieldID)
                    return true
                }

                let keyCode = event.keyCode

                var character: String
                if modifiers.contains(.shift) {
                    character = event.characters ?? ""
                } else {
                    character = event.charactersIgnoringModifiers ?? ""
                }
                // Les touches mortes (^, ¨…) ne produisent aucun caractère, et ⌃ en produit un invisible
                // (ex. ⌃⇧A → "\u{01}") : on lit alors le caractère dans la disposition
                if character.isEmpty || character.unicodeScalars.allSatisfy({ CharacterSet.controlCharacters.contains($0) }) {
                    character = KeyboardLayout.character(for: keyCode, modifiers: modifiers.intersection(.shift)) ?? character
                }

                hotkeyData.wrappedValue = HotkeyData(
                    keyCode: keyCode,
                    modifiers: modifiers,
                    character: character
                )

                recordingManager.stop(fieldID: fieldID)
                return true
            }
            return isConsumed ? nil : event
        }
    }
}

// Saisie manuelle, pour les raccourcis que macOS intercepte avant qu'on puisse les enregistrer :
// modificateurs en boutons bascule et touche dans son propre champ
struct ManualShortcutPopover: View {
    @Binding var hotkeyData: HotkeyData?
    @Binding var isPresented: Bool

    @State private var modifiers: NSEvent.ModifierFlags = []
    @State private var key = ""
    @State private var isInvalid = false
    @FocusState private var isKeyFieldFocused: Bool

    private let modifierKeys: [(flag: NSEvent.ModifierFlags, symbol: String, name: LocalizedStringKey)] = [
        (.control, "⌃", "Control"),
        (.option, "⌥", "Option"),
        (.shift, "⇧", "Shift"),
        (.command, "⌘", "Command")
    ]

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 4) {
                Text("Enter Shortcut Manually")
                    .font(.headline)
                Text("For shortcuts that macOS intercepts before they can be recorded.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)

            HStack(spacing: 6) {
                ForEach(modifierKeys, id: \.symbol) { modifier in
                    Toggle(isOn: Binding(
                        get: { modifiers.contains(modifier.flag) },
                        set: { isOn in
                            if isOn {
                                modifiers.insert(modifier.flag)
                            } else {
                                modifiers.remove(modifier.flag)
                            }
                        }
                    )) {
                        Text(verbatim: modifier.symbol)
                            .frame(width: 20)
                    }
                    .toggleStyle(.button)
                    .help(modifier.name)
                    .accessibilityLabel(modifier.name)
                }

                Image(systemName: "plus")
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 4)
                    .accessibilityHidden(true)

                TextField("Key", text: $key, prompt: Text("Key"))
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.center)
                    .labelsHidden()
                    .frame(width: 64)
                    .focused($isKeyFieldFocused)
                    .onChange(of: key) { oldValue, newValue in
                        isInvalid = false
                        let lastKey = latestCharacter(in: newValue, previous: oldValue)
                        if lastKey != newValue {
                            key = lastKey
                        }
                    }
            }
            .controlSize(.large)

            if isInvalid {
                Text("Type a key available on your keyboard layout.")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Deux boutons de même largeur sur toute la largeur, comme les alertes macOS
            HStack(spacing: 8) {
                Button(role: .cancel) {
                    isPresented = false
                } label: {
                    Text("Cancel").frame(maxWidth: .infinity)
                }
                .keyboardShortcut(.cancelAction)

                Button(action: save) {
                    Text("Save").frame(maxWidth: .infinity)
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
        .padding(20)
        .frame(width: 320)
        .onAppear {
            if let hotkeyData, !hotkeyData.isMouseButton {
                modifiers = hotkeyData.modifierFlags.intersection(HotkeyData.shortcutModifiers)
                // Les touches spéciales (flèches, F1…) n'ont pas de caractère saisissable
                let isPrintable = !hotkeyData.character.unicodeScalars.contains {
                    CharacterSet.controlCharacters.contains($0) || $0.properties.generalCategory == .privateUse
                }
                key = isPrintable ? hotkeyData.character : ""
            }
            isKeyFieldFocused = true
        }
    }

    private func save() {
        // Saisie invalide : le popover reste ouvert et le signale au lieu de se fermer sans rien changer
        let character = currentKey()
        guard !character.isEmpty, let layoutKey = KeyboardLayout.keyCode(for: character) else {
            isInvalid = true
            NSSound.beep()
            return
        }
        // Ajoute les modificateurs nécessaires pour produire le caractère (ex. ⇧ pour "?" en AZERTY)
        hotkeyData = HotkeyData(keyCode: layoutKey.keyCode, modifiers: modifiers.union(layoutKey.modifiers), character: character)
        isPresented = false
    }

    // Touche réellement affichée dans le champ.
    // Une touche morte (^, ¨…) reste « en attente » : affichée mais absente de key.
    // On la valide comme le ferait macOS, puis on lit le champ directement car key
    // et sa mise en forme (onChange) ne sont pas encore à jour à cet instant.
    private func currentKey() -> String {
        guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView,
              editor.hasMarkedText() else {
            return key
        }
        let previousKey = key
        let markedRange = editor.markedRange()
        let pendingText = (editor.string as NSString).substring(with: markedRange)
        editor.insertText(pendingText, replacementRange: markedRange)
        return latestCharacter(in: editor.string, previous: previousKey)
    }

    // Un seul caractère : garde celui qui vient d'être tapé plutôt que l'ancien (ex. "q" + "^" → "^")
    private func latestCharacter(in text: String, previous: String) -> String {
        let characters = text.filter { !$0.isWhitespace }
        let character = characters.first(where: { String($0) != previous }) ?? characters.first
        return character.map(String.init) ?? ""
    }
}
