# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

CustomShortcuts is a native macOS app built with SwiftUI that allows users to create and manage custom keyboard shortcuts. Users can remap existing shortcuts to new ones, either system-wide or for specific applications. For example, transform `Ctrl+C` into `Cmd+C` in a specific application.

**Tech Stack:**
- SwiftUI for UI
- AppKit/Cocoa for macOS integration
- Core Graphics (CGEvent API) for keyboard event interception
- [HotKey library](https://github.com/soffes/HotKey) (Swift Package Manager)
- Accessibility API for keyboard monitoring

**Requirements:**
- macOS 11.0 (Big Sur) or later
- Accessibility permissions (required for keyboard event interception)

## Building and Running

### Build the app
```bash
# Open in Xcode
open CustomShortcuts.xcodeproj

# Or build from command line
xcodebuild -project CustomShortcuts.xcodeproj -scheme CustomShortcuts -configuration Debug build
```

### Run tests
```bash
# Unit tests
xcodebuild test -project CustomShortcuts.xcodeproj -scheme CustomShortcuts -destination 'platform=macOS'

# UI tests
xcodebuild test -project CustomShortcuts.xcodeproj -scheme CustomShortcutsUITests -destination 'platform=macOS'
```

### Important Build Settings
- Team ID: `7C2S8B9978` (set in project.pbxproj)
- Bundle ID: `leodurand.CustomShortcuts`
- Deployment target: macOS 26.0 (native Liquid Glass UI; README still states macOS 11.0+)
- App Sandbox: Disabled (`ENABLE_APP_SANDBOX = NO`, empty entitlements file)
- Data lives in `~/Library/Preferences/leodurand.CustomShortcuts.plist`, shared by Debug builds and the installed app (same bundle ID, no sandbox). Running a Debug build reads and writes the user's real shortcuts: back up that plist file itself before seeding test data (`defaults read leodurand.CustomShortcuts` resolves to the empty sandbox container instead, so it is not a backup).
- Hardened Runtime: Enabled

## Architecture

### Core Components

**ShortcutManager** (`ShortcutManager.swift`) - The central singleton managing all shortcut mappings
- Handles keyboard event interception via CGEvent tap
- Manages activation/deactivation of shortcut mappings
- Persists mappings using `ShortcutStorage`
- Monitors accessibility permissions
- Import/export functionality

**ApplicationsViewModel** (`ApplicationsViewModel.swift`) - Manages the list of applications
- Loads/saves applications using `StorageManager`
- Handles icon caching
- Manages selected context (system vs specific app)

**ShortcutActivationService** (`ShortcutActivationService.swift`) - Handles activation lifecycle
- Bridges UI toggle actions to ShortcutManager
- Manages pending mappings when accessibility permissions aren't granted
- Error handling for activation failures

### Data Models

**ShortcutMapping** (`ShortcutMapping.swift`)
- Represents a single shortcut remapping
- Contains source/target HotkeyData, enabled state, and context (system or app bundle ID)

**HotkeyData** (`HoykeyData.swift`) - Note: filename has typo
- Encapsulates keyboard shortcut data (keyCode, modifiers, character)
- Provides matching logic for NSEvent comparison
- Display formatting with modifier symbols (⌃⌥⇧⌘)

**CustomApplication** (`CustomApplication.swift`)
- Represents an application with shortcuts
- Stores name, bundleIdentifier, and URL

### Storage

**ShortcutStorage** (`ShortcutStorage.swift`)
- Persists `ShortcutMapping` instances to UserDefaults
- JSON encoding/decoding

**StorageManager** (`StorageManager.swift`)
- Persists `CustomApplication` instances to UserDefaults
- Separate from ShortcutStorage despite similar purpose

### Event Flow

1. User toggles a shortcut → `ShortcutActivationService.activateMapping()`
2. Service checks accessibility permissions
3. Calls `ShortcutManager.enableShortcutMapping()`
4. Creates CGEvent tap with callback pointing to `handleEvent()`
5. When matching keyboard event occurs:
   - `handleEvent()` checks context (app-specific first, then system)
   - Matches source hotkey against NSEvent
   - Calls `simulateKeyPress()` with target hotkey
   - Returns nil to suppress original event

### UI Structure

The UI uses native SwiftUI components and system colors: follow that when adding views. The one deliberate exception is `EditingFieldBackground` (`HotkeyMappingRow.swift`), the shared look of the name field being edited and of a recorder listening for keys.

**CustomShortcutsApp** (`CustomShortcutsApp.swift`)
- SwiftUI scenes: `Window` (id `MainWindow.id`), `Settings`, `MenuBarExtra` (`MenuBarMenu`)
- One shared `ShortcutManager` / `ApplicationsViewModel` instance passed to every scene and to the commands
- `AppDelegate`: requests accessibility at launch, sets the activation policy from the open windows (Dock icon only while a titled window is open), reopens the main window on relaunch through the `openWindow` action stored by `ContentView`

**AppCommands** (`CustomCommands.swift`)
- File menu (New Shortcut ⌘N, Add Application ⇧⌘N, Import/Export ⌘I/⌘E), About panel; `ShortcutsTransfer` runs the save/open panels

**ContentView** (`ContentView.swift`)
- `NavigationSplitView`: `SidebarView` + `ShortcutListView` (grouped `Form`, one section per mapping, `ContentUnavailableView` when empty, inline `AccessibilityWarning` without permission)
- Deleting a shortcut is undoable (⌘Z)

**SidebarView** (`SidebarView.swift`)
- "Entire System" and app rows with shortcut-count badges, context menu, ⌫ to remove an app (confirmation when it has shortcuts)
- App names come from `ApplicationsViewModel.displayName(for:)` (localized Finder name)

**HotkeyMappingRow** (`HotkeyMappingRow.swift`)
- One row: name field, target ("Old shortcut") → source ("New shortcut") recorders, enable switch and a "…" menu. Both recorders accept mouse buttons (wheel, side buttons; left/right clicks drive the UI): a mouse target is replayed as a click at the pointer
- "Entire System" shortcuts can be excluded per app: `ShortcutMapping.excludedApps` (bundle IDs, decoded with a default so older data and exports still load), set from the row "…" menu › "Exclude in Application" (sidebar apps), shown as "Except in …" under the name; the app's view lists them in an "Excluded Shortcuts" section (`ExcludedMappingRow`, "Reactivate"). `handleEvent()` skips a mapping excluded for the frontmost app; removing an app clears its exclusions
- Events posted by `ShortcutManager` carry `syntheticEventMarker` in `eventSourceUserData` and are never remapped again (prevents A→B→A loops)

**HotkeyRecorderField** (`HotkeyRecorderField.swift`)
- Bordered capsule button that records via a local `NSEvent` monitor; `RecordingManager` ensures a single field records at a time (click elsewhere, Escape or app switch cancels)
- `ManualShortcutPopover`: manual entry (modifier toggle buttons + single-key field, dead-key handling), opened from the hover keyboard icon, the row "…" menu or the field context menu
- Labels use `HotkeyData.displayString` (macOS key glyphs); `toString()` is the manual-entry format

**SettingsView** (`SettingsView.swift`)
- Open at Login (`SMAppService`), accessibility status, import/export

### Accessibility Permissions

The app requires Accessibility permissions to intercept keyboard events. Permission handling:
- `ShortcutManager.requestAccessibilityPermissions()` prompts user
- `AccessibilityPermissionManager` monitors permission state (referenced but not yet examined)
- Polling timer checks `AXIsProcessTrusted()` every 1 second
- Notifications posted on permission changes

### Import/Export

JSON-based configuration sharing:
- `ShortcutManager.exportShortcuts(to:)` encodes all mappings
- `ShortcutManager.importShortcuts(from:)` decodes and merges
- Import automatically adds applications if not already in list
- Default location: Downloads folder

## Localization

- Supports French and English (see Info.plist)
- English strings are the keys (SwiftUI literals / `NSLocalizedString`); French in `Resources/fr.lproj/Localizable.strings`. Every new key must be added there; SwiftUI interpolated `Int` becomes `%lld`
- A `String` (variable or ternary of literals) passed to `Text`/`.help` is not localized: use `Text("…")` per branch

## Key Dependencies

- **HotKey**: External Swift package for keyboard shortcut utilities (from soffes/HotKey)

## Development Notes

### Typos in Codebase
- `HoykeyData.swift` should be `HotkeyData.swift` (filename typo)

### Separation of Concerns
- Two separate storage managers (`ShortcutStorage` and `StorageManager`) handle different data types
- Consider consolidation if refactoring

### Permission Handling
- Permission requests use polling rather than reactive observation
- Timer invalidates once permissions granted

### Event Tap Implementation
- Single global event tap per enabled mapping approach
- App-specific shortcuts checked before system shortcuts in `handleEvent()`
- Unmanaged pointer pattern used to pass ShortcutManager instance to C callback
