import Foundation
import SwiftUI
import ServiceManagement
import AppKit

@MainActor
final class ApplicationsViewModel: ObservableObject {
    @Published private(set) var applications: [CustomApplication] = []
    @Published var selectedContext: String = "system" {
        didSet {
            DispatchQueue.main.async {
                self.objectWillChange.send()
            }
        }
    }
    // Raccourci tout juste créé : la liste le fait défiler à l'écran et place le curseur dans son nom
    @Published var mappingToFocus: UUID?
    private var iconCache: [String: NSImage] = [:]
    private var nameCache: [String: String] = [:]

    init() {
        loadApplications()
        setupNotifications()  // Ajout de l'initialisation des notifications
    }
    
    private func setupNotifications() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleShortcutsImported),
            name: .shortcutsImported,
            object: nil
        )
    }
    
    @objc private func handleShortcutsImported() {
        Task { @MainActor in
            // Récupérer les contextes des raccourcis importés
            // Les applications d'où un raccourci système est exclu doivent aussi apparaître dans la liste
            let mappings = ShortcutManager.shared.mappings
            let importedContexts = Set(mappings.map { $0.context } + mappings.flatMap { $0.excludedApps })
            
            for context in importedContexts where context != "system" {
                if !applications.contains(where: { $0.bundleIdentifier == context }) {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: context),
                       let bundle = Bundle(url: url),
                       let appName = bundle.infoDictionary?["CFBundleName"] as? String {
                        
                        let newApp = CustomApplication(
                            name: appName,
                            bundleIdentifier: context,
                            url: url
                        )
                        
                        applications.append(newApp)
                        loadIcon(for: newApp)
                    }
                }
            }
            
            saveApplications()
        }
    }
    
    private func loadApplications() {
        applications = StorageManager.shared.loadApplications()
        applications.forEach { loadIcon(for: $0) }
    }
    
    func addApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        
        panel.begin { [weak self] response in
            guard let self = self,
                  response == .OK,
                  let url = panel.url,
                  let bundle = Bundle(url: url),
                  let bundleIdentifier = bundle.bundleIdentifier else {
                return
            }
            let appName = Self.localizedName(of: url)
            
            guard !self.applications.contains(where: { $0.bundleIdentifier == bundleIdentifier }) else {
                return
            }
            
            let app = CustomApplication(
                name: appName,
                bundleIdentifier: bundleIdentifier,
                url: url
            )
            
            Task { @MainActor in
                self.applications.append(app)
                self.loadIcon(for: app)
                self.saveApplications()
                // Mettre à jour selectedContext pour basculer sur la nouvelle application
                self.selectedContext = bundleIdentifier
            }
        }
    }
    
    func addShortcut() {
        mappingToFocus = ShortcutManager.shared.addMapping(for: selectedContext)
    }

    func duplicateShortcut(id: UUID) {
        mappingToFocus = ShortcutManager.shared.duplicateMapping(id: id)
    }

    func removeApplication(_ app: CustomApplication) {
        Task { @MainActor in
            guard let indexToRemove = applications.firstIndex(where: { $0.id == app.id }) else {
                return
            }
            
            // Supprimer les raccourcis
            let appShortcuts = ShortcutManager.shared.shortcutsForContext(app.bundleIdentifier)
            for shortcut in appShortcuts {
                ShortcutManager.shared.deleteMapping(id: shortcut.id)
            }
            ShortcutManager.shared.removeExclusions(of: app.bundleIdentifier)
            
            // Mettre à jour la sélection si nécessaire
            if selectedContext == app.bundleIdentifier {
                DispatchQueue.main.async {
                    self.selectedContext = indexToRemove > 0 ?
                        self.applications[indexToRemove - 1].bundleIdentifier :
                        "system"
                }
            }
            
            // Supprimer l'application
            applications.remove(at: indexToRemove)
            iconCache.removeValue(forKey: app.bundleIdentifier)
            nameCache.removeValue(forKey: app.bundleIdentifier)
            saveApplications()
        }
    }
    
    
    // Nom affiché dans la langue courante (« Aperçu » plutôt que le CFBundleName « Preview »)
    func displayName(for app: CustomApplication) -> String {
        if let cachedName = nameCache[app.bundleIdentifier] {
            return cachedName
        }
        let name = FileManager.default.fileExists(atPath: app.url.path) ? Self.localizedName(of: app.url) : app.name
        nameCache[app.bundleIdentifier] = name
        return name
    }
    
    private static func localizedName(of url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
    
    private func saveApplications() {
        StorageManager.shared.saveApplications(applications)
    }
    func getIcon(for app: CustomApplication) -> NSImage? {
           if let cachedIcon = iconCache[app.bundleIdentifier] {
               return cachedIcon
           }
           // Au lieu d'appeler loadIcon directement, on le fait de manière asynchrone
           DispatchQueue.main.async {
               self.loadIcon(for: app)
           }
           return nil
       }
       
       private func loadIcon(for app: CustomApplication) {
           let icon = NSWorkspace.shared.icon(forFile: app.url.path)
           iconCache[app.bundleIdentifier] = icon
           DispatchQueue.main.async {
               self.objectWillChange.send()
           }
       }
}
