import Foundation
import Carbon
import AppKit

struct HotkeyData: Codable, Equatable {
    let keyCode: UInt16
    let modifiers: UInt
    let character: String
    // Bouton de souris (2 = clic milieu, 3 et 4 = boutons latéraux…), nil pour une touche du clavier
    let mouseButton: Int?
    
    // Initialisation standard
    init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, character: String) {
        self.keyCode = keyCode
        
        // Ne pas ajouter automatiquement .shift si le caractère est en majuscule
        // Utiliser uniquement les modificateurs fournis
        self.modifiers = modifiers.rawValue
        self.character = character
        self.mouseButton = nil
    }
    
    // Seuls ces modificateurs définissent un raccourci : Caps Lock, fn, pavé numérique
    // ou les indicateurs internes des événements souris ne doivent pas empêcher la correspondance
    static let shortcutModifiers: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
    
    // Initialisation pour un bouton de souris
    init(mouseButton: Int, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = 0
        self.modifiers = modifiers.intersection(Self.shortcutModifiers).rawValue
        self.character = ""
        self.mouseButton = mouseButton
    }
    
    // Initialisation depuis un événement
    init?(from event: NSEvent) {
        guard let character = event.charactersIgnoringModifiers, !character.isEmpty else {
            return nil
        }
        
        self.keyCode = event.keyCode
        self.modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue
        self.character = character
        self.mouseButton = nil
    }
    
    var isMouseButton: Bool {
        return mouseButton != nil
    }
    
    var modifierFlags: NSEvent.ModifierFlags {
        return NSEvent.ModifierFlags(rawValue: modifiers)
    }
    
    func matches(_ event: NSEvent) -> Bool {
        let eventModifiers = event.modifierFlags.intersection(Self.shortcutModifiers)
        
        // Vérifier si les modificateurs correspondent exactement
        guard eventModifiers == modifierFlags.intersection(Self.shortcutModifiers) else {
            return false
        }
        
        if let mouseButton = mouseButton {
            return event.type == .otherMouseDown && event.buttonNumber == mouseButton
        }
        
        // keyCode et characters ne sont valides que pour un événement clavier
        guard event.type == .keyDown else {
            return false
        }
        return event.keyCode == keyCode && characterMatches(event)
    }

    // Vérifie que la touche produit toujours le caractère enregistré : après un changement
    // de disposition (AZERTY → QWERTY), un même keyCode ne désigne plus la même touche
    private func characterMatches(_ event: NSEvent) -> Bool {
        if character.isEmpty || event.charactersIgnoringModifiers?.lowercased() == character.lowercased() {
            return true
        }

        // Une touche morte (^, ¨…) n'a pas de caractère dans l'événement : on le lit dans la disposition
        let layers: [NSEvent.ModifierFlags] = [[], [.shift], modifierFlags.intersection([.shift, .option])]
        let layoutCharacters = layers.compactMap { KeyboardLayout.character(for: keyCode, modifiers: $0) }

        // Disposition illisible : on se fie à la touche physique
        if layoutCharacters.isEmpty {
            return true
        }
        return layoutCharacters.contains { $0.lowercased() == character.lowercased() }
    }
    
    func toString() -> String {
        var result = ""
        let modifiers = self.modifierFlags.intersection(.deviceIndependentFlagsMask)
        
        if modifiers.contains(.control) { result += "⌃" }
        if modifiers.contains(.option) { result += "⌥" }
        if modifiers.contains(.shift) { result += "⇧" }
        if modifiers.contains(.command) { result += "⌘" }
        
        if let mouseButton = mouseButton {
            result += Self.mouseButtonName(mouseButton)
        } else {
            // Ne pas convertir en majuscule, utiliser le caractère tel quel
            result += character
        }
        
        return result
    }
    
    // Libellé affiché dans l'interface, comme dans les menus macOS : lettres en capitales
    // et symboles standard pour les touches spéciales. toString() reste le format de saisie manuelle.
    var displayString: String {
        guard mouseButton == nil else { return toString() }
        
        var result = ""
        let modifiers = self.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers.contains(.control) { result += "⌃" }
        if modifiers.contains(.option) { result += "⌥" }
        if modifiers.contains(.shift) { result += "⇧" }
        if modifiers.contains(.command) { result += "⌘" }
        
        return result + (Self.specialKeyNames[Int(keyCode)] ?? character.uppercased())
    }
    
    // Numéros macOS : 2 = molette, 3 et 4 = boutons latéraux (retour / avancer sur la plupart des souris)
    private static func mouseButtonName(_ button: Int) -> String {
        switch button {
        case 2: return NSLocalizedString("Middle Click", comment: "Mouse wheel button")
        case 3: return NSLocalizedString("Back Button", comment: "Mouse side button (back)")
        case 4: return NSLocalizedString("Forward Button", comment: "Mouse side button (forward)")
        default:
            // Numérotation usuelle : 1 = gauche, 2 = droit, 3 = milieu, 4 et 5 = latéraux
            return String(format: NSLocalizedString("Mouse button %d", comment: ""), button + 1)
        }
    }

    private static let specialKeyNames: [Int: String] = [
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥",
        kVK_Space: NSLocalizedString("Space", comment: "Space bar key name"),
        kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
        kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
        kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
        kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20"
    ]
    
    // Méthodes supplémentaires pour Codable
    enum CodingKeys: String, CodingKey {
        case keyCode, modifiers, character, mouseButton
    }
    
    // Vérification d'égalité
    static func == (lhs: HotkeyData, rhs: HotkeyData) -> Bool {
        return lhs.keyCode == rhs.keyCode &&
               lhs.modifiers == rhs.modifiers &&
               lhs.character == rhs.character &&
               lhs.mouseButton == rhs.mouseButton
    }
}
