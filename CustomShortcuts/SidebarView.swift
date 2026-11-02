import SwiftUI
import AppKit

struct SidebarView: View {
    @ObservedObject var appsViewModel: ApplicationsViewModel
    @ObservedObject var shortcutManager: ShortcutManager
    @State private var applicationToRemove: CustomApplication?
    @Environment(\.sidebarRowSize) private var sidebarRowSize

    var body: some View {
        // Sélection non optionnelle : la liste ne peut jamais se retrouver sans contexte sélectionné
        List(selection: Binding<String>(
            get: { appsViewModel.selectedContext },
            set: { newValue in
                DispatchQueue.main.async {
                    appsViewModel.selectedContext = newValue
                }
            }
        )) {
            Label("Entire System", systemImage: "square.grid.2x2")
                .badge(shortcutCount(for: "system"))
                .tag("system")

            Section("Applications") {
                ForEach(appsViewModel.applications) { app in
                    applicationRow(app)
                }
            }
        }
        .listStyle(.sidebar)
        .onDeleteCommand {
            if let app = appsViewModel.applications.first(where: { $0.bundleIdentifier == appsViewModel.selectedContext }) {
                requestRemoval(of: app)
            }
        }
        .safeAreaBar(edge: .bottom) {
            Button {
                appsViewModel.addApplication()
            } label: {
                Label("Add Application…", systemImage: "plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .confirmationDialog(
            removalTitle,
            isPresented: Binding(
                get: { applicationToRemove != nil },
                set: { if !$0 { applicationToRemove = nil } }
            ),
            presenting: applicationToRemove
        ) { app in
            Button("Remove", role: .destructive) {
                appsViewModel.removeApplication(app)
            }
        } message: { app in
            Text("Shortcuts deleted with it: \(shortcutCount(for: app.bundleIdentifier))")
        }
    }

    private func applicationRow(_ app: CustomApplication) -> some View {
        Label {
            Text(appsViewModel.displayName(for: app))
                .lineLimit(1)
                .truncationMode(.tail)
        } icon: {
            Group {
                if let icon = appsViewModel.getIcon(for: app) {
                    Image(nsImage: icon)
                        .resizable()
                        .scaledToFit()
                } else {
                    Image(systemName: "app.dashed")
                }
            }
            .frame(width: iconSize, height: iconSize)
        }
        .badge(shortcutCount(for: app.bundleIdentifier))
        .tag(app.bundleIdentifier)
        .contextMenu {
            Button("Show in Finder", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([app.url])
            }
            Divider()
            Button("Remove Application", systemImage: "trash", role: .destructive) {
                requestRemoval(of: app)
            }
        }
    }

    private var removalTitle: String {
        String(format: NSLocalizedString("Remove “%@”?", comment: ""), applicationToRemove.map(appsViewModel.displayName) ?? "")
    }
    
    // Taille des icônes d'app alignée sur le réglage Système « Taille des icônes de la barre latérale »
    private var iconSize: CGFloat {
        switch sidebarRowSize {
        case .small: 16
        case .large: 24
        default: 20
        }
    }

    private func shortcutCount(for context: String) -> Int {
        shortcutManager.mappings.filter { $0.context == context }.count
    }

    // On ne demande confirmation que si la suppression emporte des raccourcis
    private func requestRemoval(of app: CustomApplication) {
        if shortcutCount(for: app.bundleIdentifier) > 0 {
            applicationToRemove = app
        } else {
            appsViewModel.removeApplication(app)
        }
    }
}
