import AppKit
import Carbon

// Tant que la saisie sécurisée (Secure Keyboard Entry) est active, macOS ne transmet plus les frappes
// aux event taps : les raccourcis clavier cessent de fonctionner sans erreur visible.
// macOS ne dit pas quelle app l'a activée : le PID de session (kCGSSessionSecureInputPID) suit l'app
// au premier plan, pas la responsable. On nomme donc des suspects plutôt qu'un coupable.
final class SecureInputMonitor: ObservableObject {
    // Créé au lancement (AppDelegate) : la détection du coupable doit tourner même sans fenêtre ouverte
    static let shared = SecureInputMonitor()

    @Published private(set) var isEnabled = false
    // Apps ouvertes qui activent couramment la saisie sécurisée, le dernier coupable connu en tête
    @Published private(set) var suspects: [String] = []
    // App dont la fermeture a libéré la saisie sécurisée la dernière fois : le coupable le plus probable
    @Published private(set) var lastCulprit: String?

    private static let lastCulpritKey = "secureInputLastCulprit"
    private static let pollInterval: TimeInterval = 2
    // Seule une app quittée juste avant la libération (au plus un intervalle de sondage) en est tenue pour cause
    private static let culpritWindow: TimeInterval = pollInterval + 1

    // Gestionnaires de mots de passe : leurs champs de mot de passe activent la saisie sécurisée
    private static let passwordManagerBundleIDs: Set<String> = [
        "com.1password.1password", "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "org.keepassxc.keepassxc",
        "com.dashlane.dashlanephonefinal",
        "me.proton.pass.electron",
        "com.apple.Passwords"
    ]

    private var timer: Timer?
    private var lastTerminated: (name: String, date: Date)?

    private init() {
        lastCulprit = UserDefaults.standard.string(forKey: Self.lastCulpritKey)

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            // Une app quittée alors que la saisie sécurisée était déjà libérée ne peut pas en être la cause
            guard let self, self.isEnabled,
                  let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let name = app.localizedName else { return }
            self.lastTerminated = (name, Date())
        }

        refresh()
        // Aucune notification système n'annonce ce changement : on interroge régulièrement
        timer = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    private func refresh() {
        let enabled = IsSecureEventInputEnabled()

        if isEnabled && !enabled,
           let terminated = lastTerminated,
           Date().timeIntervalSince(terminated.date) <= Self.culpritWindow {
            lastCulprit = terminated.name
            UserDefaults.standard.set(terminated.name, forKey: Self.lastCulpritKey)
        }
        if !enabled {
            lastTerminated = nil
        }

        if enabled != isEnabled {
            isEnabled = enabled
        }
        let newSuspects = enabled ? currentSuspects() : []
        if newSuspects != suspects {
            suspects = newSuspects
        }
    }

    private func currentSuspects() -> [String] {
        var names: [String] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy != .prohibited {
            guard let name = app.localizedName else { continue }
            let isSuspect: Bool
            switch app.bundleIdentifier {
            case "com.apple.Terminal":
                isSuspect = UserDefaults(suiteName: "com.apple.Terminal")?.bool(forKey: "SecureKeyboardEntry") == true
            case "com.googlecode.iterm2":
                isSuspect = UserDefaults(suiteName: "com.googlecode.iterm2")?.bool(forKey: "Secure Input") == true
            case let bundleID?:
                // Le dernier coupable connu compte même s'il n'est pas dans la liste (navigateur, autre app)
                isSuspect = Self.passwordManagerBundleIDs.contains(bundleID) || name == lastCulprit
            case nil:
                isSuspect = name == lastCulprit
            }
            if isSuspect && !names.contains(name) {
                names.append(name)
            }
        }
        if let lastCulprit, let index = names.firstIndex(of: lastCulprit) {
            names.insert(names.remove(at: index), at: 0)
        }
        return names
    }
}
