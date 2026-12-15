import Foundation

public enum LegacyPreferences {
    /// Run before reading the shortcut or creating the status items. Keep the
    /// preview's domain intact so rolling back doesn't lose the old settings.
    public static func migrate(
        from domain: String = "com.github.yicru.menubar-manager",
        to defaults: UserDefaults = .standard
    ) {
        let marker = "DidMigrateMenubarManagerDefaults"
        guard !defaults.bool(forKey: marker) else { return }

        if let old = defaults.persistentDomain(forName: domain) {
            // Only import our settings and AppKit's two saved positions.
            // In particular, don't import other apps' or Sparkle's defaults.
            let keys = [
                "ToggleShortcut", "HasSeenSetup",
                "NSStatusItem Preferred Position ManagerControl",
                "NSStatusItem Preferred Position ManagerDivider"
            ]
            for key in keys where defaults.object(forKey: key) == nil {
                if let value = old[key] { defaults.set(value, forKey: key) }
            }
        }
        defaults.set(true, forKey: marker)
    }
}
