import Foundation

struct ShortcutMapping: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String?
    var sourceHotkey: HotkeyData?
    var targetHotkey: HotkeyData?
    var isEnabled: Bool
    var context: String  // "system" ou bundleIdentifier de l'application
    // Raccourci de Tout le système : applications (bundleIdentifier) où il ne s'applique pas
    var excludedApps: [String] = []
    
    init(context: String = "system") {
        self.id = UUID()
        self.sourceHotkey = nil
        self.targetHotkey = nil
        self.isEnabled = false
        self.context = context
    }
    
    // Initialisation personnalisée pour créer facilement un mapping
    init(id: UUID = UUID(), name: String? = nil, sourceHotkey: HotkeyData? = nil,
         targetHotkey: HotkeyData? = nil, isEnabled: Bool = false, context: String = "system",
         excludedApps: [String] = []) {
        self.id = id
        self.name = name
        self.sourceHotkey = sourceHotkey
        self.targetHotkey = targetHotkey
        self.isEnabled = isEnabled
        self.context = context
        self.excludedApps = excludedApps
    }
    
    enum CodingKeys: String, CodingKey {
        case id, name, sourceHotkey, targetHotkey, isEnabled, context, excludedApps
    }
    
    // Les données enregistrées avant les exclusions n'ont pas la clé excludedApps
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        sourceHotkey = try container.decodeIfPresent(HotkeyData.self, forKey: .sourceHotkey)
        targetHotkey = try container.decodeIfPresent(HotkeyData.self, forKey: .targetHotkey)
        isEnabled = try container.decode(Bool.self, forKey: .isEnabled)
        context = try container.decode(String.self, forKey: .context)
        excludedApps = try container.decodeIfPresent([String].self, forKey: .excludedApps) ?? []
    }
    
    // Méthode pour cloner un mapping
    func clone() -> ShortcutMapping {
        return ShortcutMapping(
            id: UUID(), // Nouveau UUID pour éviter les conflits
            name: self.name.map { String(format: NSLocalizedString("%@ (copy)", comment: "Name of a duplicated shortcut"), $0) },
            sourceHotkey: self.sourceHotkey,
            targetHotkey: self.targetHotkey,
            isEnabled: false, // La copie est désactivée par défaut
            context: self.context,
            excludedApps: self.excludedApps
        )
    }
    
    // Pour faciliter le débogage
    var description: String {
        let sourceName = sourceHotkey?.toString() ?? "Non défini"
        let targetName = targetHotkey?.toString() ?? "Non défini"
        let status = isEnabled ? "Activé" : "Désactivé"
        return "\(name ?? "Sans nom"): \(sourceName) -> \(targetName) [\(status)] (\(context))"
    }
}
