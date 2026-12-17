import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import MenuBarCore
import Testing

struct MenuBarCoreTests {
    @Test func expansionIsOptInAndRoundTrips() throws {
        let domain = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set("Ctrl+Cmd+K", forKey: "ToggleShortcut")
        var options = ExpansionPreferences(defaults: defaults)
        #expect(options.layout == .inline)
        #expect(options.closeOnBlur && options.showTooltips && !options.showFilter)
        #expect(defaults.object(forKey: "Expansion") == nil)
        options.showFilter = true
        options.showTooltips = false
        options.closeOnBlur = false
        for layout in ExpansionLayout.allCases {
            options.layout = layout
            options.save(to: defaults)
            #expect(ExpansionPreferences(defaults: defaults) == options)
        }
        #expect(defaults.string(forKey: "ToggleShortcut") == "Ctrl+Cmd+K")
        defaults.set(["layout": "unknown"], forKey: "Expansion")
        #expect(ExpansionPreferences(defaults: defaults) == ExpansionPreferences())
        defaults.set(["layout": "bar", "showTooltips": "bad"], forKey: "Expansion")
        #expect(ExpansionPreferences(defaults: defaults).showTooltips)
    }

    @Test func filterRetainsIdentityAcrossDuplicateNamesAndClampsSelection() {
        var selection = ItemSelection(["Clock", "写真", "Clock", "Mail"])
        selection.move(up: true)
        #expect(selection.selected == 0)
        selection.filter(" clO ")
        #expect(selection.matches == [0, 2])
        selection.move(up: false)
        selection.move(up: false)
        #expect(selection.selected == 2)
        selection.filter("")
        #expect(selection.selected == 2)
        selection.move(up: true)
        selection.filter("真")
        #expect(selection.selected == 1)
        selection.filter("missing")
        selection.move(up: false)
        #expect(selection.matches.isEmpty && selection.selected == nil)
        selection.filter("  ")
        #expect(selection.selected == 0)
        #expect(ItemSelection([]).selected == nil)
    }

    @Test func resolvingProxyNamesPreservesSelectionAndReappliesSearch() {
        var selection = ItemSelection(["Host", "Host"])
        selection.move(up: false)
        selection.updateNames(["Mail", "Clock"], query: "")
        #expect(selection.selected == 1)
        selection.updateNames(["Mail", "Clock"], query: "mail")
        #expect(selection.matches == [0] && selection.selected == 0)
    }

    @Test func filteredListKeepsItsTopEdgeAndReservesOneRowForNoResults() {
        let visible = CGRect(x: -1440, y: 0, width: 1440, height: 900)
        let anchor = CGPoint(x: -180, y: 870)
        for (count, height) in [(17, 354), (10, 354), (3, 144), (1, 84), (0, 84)] {
            let size = PanelPlacement.listSize(matches: count, showFilter: true)
            let frame = PanelPlacement.frame(size: size, visible: visible, anchor: anchor)
            #expect(frame.height == CGFloat(height))
            #expect(frame.maxY == anchor.y && frame.maxX == anchor.x)
        }
        #expect(PanelPlacement.listSize(matches: 1, showFilter: false).height == 46)
    }

    @Test func panelStaysInsideTheChosenScreenAndBelowTheMenuBar() {
        let visible = CGRect(x: -1200, y: 50, width: 1200, height: 800)
        let size = CGSize(width: 220, height: 120)
        #expect(PanelPlacement.frame(size: size, visible: visible, anchor: CGPoint(x: -1170, y: 900))
                == CGRect(x: -1200, y: 730, width: 220, height: 120))
        #expect(PanelPlacement.frame(size: size, visible: visible, anchor: CGPoint(x: 50, y: 835))
                == CGRect(x: -220, y: 715, width: 220, height: 120))
        #expect(PanelPlacement.frame(size: CGSize(width: 2500, height: 1300), visible: visible,
                                     anchor: .zero) == visible)
    }

    @Test func startsNormalAndAlternatesWithoutATimer() {
        var session = Session()
        #expect(session.divider == .normal)
        session.toggle()
        #expect(session.divider == .wide)
        session.toggle()
        #expect(session.divider == .normal)
        session.restore()
        session.restore()
        #expect(session.divider == .normal)
    }

    @Test func everyMenuChoiceRoundTrips() throws {
        #expect(Shortcut().value == "Ctrl+Alt+Cmd+M")
        #expect(Shortcut().label == "⌃⌥⌘M")
        let prefixes = ["Ctrl+Alt+Cmd", "Ctrl+Cmd", "Alt+Cmd", "Shift+Cmd", "Ctrl+Shift", "Ctrl+Alt"]
        #expect(Shortcut.Modifiers.allCases.map(\.rawValue) == prefixes)
        #expect(String(Shortcut.letters) == "ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        for modifier in Shortcut.Modifiers.allCases {
            for key in Shortcut.letters {
                let choice = try #require(Shortcut(modifier, key))
                #expect(Shortcut(saved: choice.value) == choice)
            }
        }
    }

    @Test func rejectsUnmodifiedNonLetterAndCorruptPreferences() {
        for value in ["", "M", "Cmd+M", "Ctrl+Alt+MediaPlayPause", "Ctrl+Cmd+AA", "Ctrl+Cmd+1",
                      "Ctrl+Cmd+", "Ctrl+Alt+Cmd+m", "Ctrl+Alt+Cmd+Ｍ", "Ctrl+Cmd++K"] {
            #expect(Shortcut(saved: value) == nil)
        }
        #expect(Shortcut(.controlOption, "1") == nil)
    }

    @Test func suggestionSkipsTheSelectionRegistrationAndKnownConflicts() throws {
        let selected = try #require(Shortcut(.controlOptionCommand, "O"))
        let active = try #require(Shortcut(.controlOptionCommand, "B"))
        let system = try #require(Shortcut(.controlOptionCommand, "K"))
        let rejected = Shortcut()
        let suggestion = try #require(selected.alternative(active: active, excluding: [system, rejected]))
        #expect(suggestion.modifiers == .controlOptionCommand)
        #expect(![selected, active, system, rejected].contains(suggestion))
        #expect(Shortcut(saved: suggestion.value) == suggestion)
    }

    @Test func suggestionMatchesEntireCombinationsAndCanRunOut() throws {
        let selected = Shortcut()
        let otherModifiers = try #require(Shortcut(.controlShift, "O"))
        let all = Set(Shortcut.letters.compactMap { Shortcut(.controlOptionCommand, $0) })
        let available = try #require(Shortcut(.controlOptionCommand, "O"))
        let excluded = all.subtracting([available]).union([otherModifiers])
        #expect(selected.alternative(active: nil, excluding: excluded) == available)
        #expect(selected.alternative(active: available, excluding: excluded) == nil)
        #expect(selected.alternative(active: nil, excluding: all) == nil)
    }

    @Test func failedRegistrationPreservesThePreviousBinding() throws {
        enum Failure: Error { case busy }
        var keys = Shortcuts()
        let first = Shortcut()
        let other = try #require(Shortcut(.controlCommand, "K"))
        #expect(throws: Failure.busy) {
            try keys.change(to: first) { _, _ in throw Failure.busy }
        }
        #expect(keys.active == nil)
        let initial = keys.change(to: first) { _, _ in }
        #expect(initial == nil)
        #expect(throws: Failure.busy) {
            try keys.change(to: other) { _, _ in throw Failure.busy }
        }
        #expect(keys.active == first)
        let duplicate = keys.change(to: first) { _, _ in Issue.record("duplicate registration") }
        #expect(duplicate == nil)
        let previous = keys.change(to: other) { _, _ in }
        #expect(previous == first)
        #expect(keys.active == other)
    }

    @Test func repeatReleaseAndRetiredIDsNeverToggle() throws {
        var keys = Shortcuts()
        var first: UInt32 = 0
        keys.change(to: Shortcut()) { _, id in first = id }
        let presses = [true, true, false, true].map { keys.shouldToggle(id: first, pressed: $0) }
        #expect(presses == [true, false, false, true])
        var next: UInt32 = 0
        let other = try #require(Shortcut(.controlCommand, "K"))
        keys.change(to: other) { _, id in next = id }
        let mixed = [
            keys.shouldToggle(id: first, pressed: true),
            keys.shouldToggle(id: next, pressed: true),
            keys.shouldToggle(id: first, pressed: false),
            keys.shouldToggle(id: next, pressed: true)
        ]
        #expect(mixed == [false, true, false, false])
    }

    @Test func importsOnlyPreviewSettingsOnce() throws {
        let old = UUID().uuidString
        let new = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: new))
        defer {
            defaults.removePersistentDomain(forName: old)
            defaults.removePersistentDomain(forName: new)
        }
        let position = "NSStatusItem Preferred Position ManagerControl"
        defaults.setPersistentDomain([
            "ToggleShortcut": "Ctrl+Cmd+K", "HasSeenSetup": true,
            position: 135.5, "SUEnableAutomaticChecks": true
        ], forName: old)
        LegacyPreferences.migrate(from: old, to: defaults)
        #expect(defaults.string(forKey: "ToggleShortcut") == "Ctrl+Cmd+K")
        #expect(defaults.bool(forKey: "HasSeenSetup"))
        #expect(defaults.double(forKey: position) == 135.5)
        #expect(defaults.object(forKey: "SUEnableAutomaticChecks") == nil)

        defaults.removeObject(forKey: "ToggleShortcut")
        LegacyPreferences.migrate(from: old, to: defaults)
        #expect(defaults.object(forKey: "ToggleShortcut") == nil)
        #expect(defaults.persistentDomain(forName: old)?["ToggleShortcut"] as? String == "Ctrl+Cmd+K")
    }

    @Test func migrationPreservesNewPreferencesAndSkipsLateImports() throws {
        let old = UUID().uuidString
        let new = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: new))
        defer {
            defaults.removePersistentDomain(forName: old)
            defaults.removePersistentDomain(forName: new)
        }
        defaults.set(false, forKey: "HasSeenSetup")
        defaults.setPersistentDomain(["HasSeenSetup": true], forName: old)
        LegacyPreferences.migrate(from: old, to: defaults)
        #expect(!defaults.bool(forKey: "HasSeenSetup"))

        defaults.removePersistentDomain(forName: new)
        defaults.removePersistentDomain(forName: old)
        LegacyPreferences.migrate(from: old, to: defaults)
        defaults.setPersistentDomain(["HasSeenSetup": true], forName: old)
        LegacyPreferences.migrate(from: old, to: defaults)
        #expect(defaults.object(forKey: "HasSeenSetup") == nil)
    }

    @Test func firstRunAndReturningUsers() {
        let session = Session()
        #expect(Session.Pane.allCases == [.expansion, .shortcut, .permissions, .arrange, .general])
        #expect(session.initialPane(hasSeenSetup: false, hasShortcut: true, bundled: true) == .arrange)
        #expect(session.initialPane(hasSeenSetup: false, hasShortcut: false, bundled: true) == .arrange)
        #expect(session.initialPane(hasSeenSetup: true, hasShortcut: false, bundled: true) == .shortcut)
        #expect(session.initialPane(hasSeenSetup: true, hasShortcut: true, bundled: false) == .general)
        #expect(session.initialPane(hasSeenSetup: true, hasShortcut: true, bundled: true) == nil)
    }

    @Test func trialNeverNavigatesAndAlwaysRestoresOnInterruption() {
        var session = Session()
        session.show(.arrange)
        session.toggle()
        #expect(session.pane == .arrange)
        #expect(session.divider == .wide)
        session.toggle()
        #expect(session.divider == .normal)
        session.toggle()
        session.interruptTrial()
        #expect(session.pane == .arrange)
        #expect(session.divider == .normal)
        session.toggle()
        session.close()
        #expect(session.pane == nil)
        #expect(session.divider == .normal)
        session.select(.general)
        #expect(session.pane == nil)
    }

    @Test func sidebarPreservesNormalUseButRestoresOnBothSidesOfArrangement() {
        var session = Session()
        session.show(.expansion)
        session.toggle()
        for pane in [Session.Pane.permissions, .general, .shortcut, .expansion] {
            session.select(pane)
            session.interruptTrial()
            #expect(session.pane == pane)
            #expect(session.divider == .wide)
            session.select(.arrange)
            #expect(session.divider == .normal)
            session.toggle()
            session.select(.arrange)
            #expect(session.divider == .wide)
            session.select(pane)
            #expect(session.divider == .normal)
            session.toggle()
        }
        session.close()
        #expect(session.divider == .wide)
        session.show(.expansion)
        #expect(session.divider == .normal)
    }

    @Test func compactLayoutAndTwoSetSuggestionParity() throws {
        #expect(MemoryLayout<Shortcut>.size == 2)
        #expect(MemoryLayout<Shortcut?>.size == 2)
        #expect(MemoryLayout<Divider>.size == 1)
        #expect(Shortcut.letterLabels == Shortcut.letters.map(String.init))

        for (index, letter) in Shortcut.letters.enumerated() {
            let fromChar = try #require(Shortcut(.controlOptionCommand, letter))
            let fromIndex = try #require(Shortcut(.controlOptionCommand, letterIndex: index))
            #expect(fromChar == fromIndex)
            #expect(fromChar.letterIndex == index)
            #expect(fromChar.letter == letter)
        }
        #expect(Shortcut(.controlOptionCommand, letterIndex: -1) == nil)
        #expect(Shortcut(.controlOptionCommand, letterIndex: 26) == nil)

        let selected = Shortcut()
        let active = try #require(Shortcut(.controlOptionCommand, "O"))
        let primary: Set<Shortcut> = [try #require(Shortcut(.controlOptionCommand, "B"))]
        let secondary: Set<Shortcut> = [try #require(Shortcut(.controlOptionCommand, "K"))]
        let twoSet = selected.alternative(active: active, excluding: primary, and: secondary)
        let unionSet = selected.alternative(active: active, excluding: primary.union(secondary))
        #expect(twoSet == unionSet)
        #expect(twoSet == Shortcut(.controlOptionCommand, "A"))
        #expect(selected.alternative(active: active, excluding: primary, and: nil) == Shortcut(.controlOptionCommand, "K"))
    }
}
