import AppKit
import MenuBarCore
import ServiceManagement

/// Pure AppKit settings, guide, trial, and recovery window content.
/// Avoids linking SwiftUI, Combine, Observation, Metal, and CoreImage.
@MainActor
final class SettingsViewController: NSViewController {
    private unowned let app: AppController
    private let preferences: Preferences
    private var session: Session

    var trialTitle: String {
        session.divider == .wide
            ? String(localized: "trial.question")
            : String(localized: "trial.restored")
    }

    private var activePageView: NSView?
    private var renderedMode: PageMode?

    private enum PageMode: Equatable {
        case guide
        case settings
        case recovery
    }

    // Guide / trial views
    private var guideTitleLabel: NSTextField?
    private var guideArrangementPill: NSView?
    private var guideDragLabel: NSTextField?
    private var guidePrivacyLabel: NSTextField?
    private var guideTrialSubLabel: NSTextField?
    private var guideStatusBadge: StatusBadgeView?
    private var guideToggleLabel: NSTextField?
    private var guideDefaultKeysLabel: NSTextField?
    private var guideErrorView: WarningBannerView?
    private var guideLeftButton: NSButton?
    private var guideRightButton: NSButton?

    // Settings views
    private var layoutCards = [LayoutCard]()
    private var layoutOptions = [NSButton]()
    private(set) var layoutDetails: NSStackView?
    private var restoreHint: NSTextField?
    private var displayedLayout: ExpansionLayout?
    private var permissionRows = [PanelPermission: (NSTextField, NSButton)]()
    private var settingsStatusBadge: StatusBadgeView?
    private var shortcutActiveLabel: NSTextField?
    private var modifiersPopup: NSPopUpButton?
    private var lettersPopup: NSPopUpButton?
    private var applyButton: NSButton?
    private var shortcutErrorView: WarningBannerView?
    private var systemWarningView: WarningBannerView?
    private var shortcutTestRow: NSView?
    private var shortcutTestPromptLabel: NSTextField?
    private var shortcutTestStatusLabel: NSTextField?
    private var suggestionButton: NSButton?
    private var currentSuggestion: Shortcut?
    private var loginToggleRow: NSView?
    private var loginSwitch: NSSwitch?
    private var loginApprovalStack: NSView?
    private var loginMessageLabel: NSTextField?
    private var loginErrorView: WarningBannerView?
    private var updatesSwitch: NSSwitch?

    // Recovery views
    private var recoveryStatusBadge: StatusBadgeView?
    private var recoveryShortcutLabel: NSTextField?

    init(app: AppController, preferences: Preferences, session: Session) {
        self.app = app
        self.preferences = preferences
        self.session = session
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 580, height: 490))
        root.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(greaterThanOrEqualToConstant: 540),
            root.heightAnchor.constraint(greaterThanOrEqualToConstant: 420)
        ])
        view = root
        preferredContentSize = NSSize(width: 580, height: 490)
        update(session: session)
    }

    func update(session newSession: Session) {
        session = newSession
        let targetMode: PageMode
        switch session.page {
        case .arrange, .trial: targetMode = .guide
        case .recovery: targetMode = .recovery
        case .settings, nil: targetMode = .settings
        }
        if renderedMode != targetMode {
            installPage(targetMode)
        }
        refreshDynamicContent()
    }

    func refreshDynamicContent() {
        switch renderedMode {
        case .guide: refreshGuide()
        case .settings: refreshSettings()
        case .recovery: refreshRecovery()
        case nil: break
        }
    }

    private func installPage(_ mode: PageMode) {
        activePageView?.removeFromSuperview()
        clearPageReferences()
        renderedMode = mode

        let pageView: NSView
        switch mode {
        case .guide: pageView = buildGuideView()
        case .settings: pageView = buildSettingsView()
        case .recovery: pageView = buildRecoveryView()
        }
        pageView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pageView)
        NSLayoutConstraint.activate([
            pageView.topAnchor.constraint(equalTo: view.topAnchor),
            pageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pageView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        activePageView = pageView
    }

    private func clearPageReferences() {
        guideTitleLabel = nil
        guideArrangementPill = nil
        guideDragLabel = nil
        guidePrivacyLabel = nil
        guideTrialSubLabel = nil
        guideStatusBadge = nil
        guideToggleLabel = nil
        guideDefaultKeysLabel = nil
        guideErrorView = nil
        guideLeftButton = nil
        guideRightButton = nil

        layoutCards = []
        layoutOptions = []
        layoutDetails = nil
        displayedLayout = nil
        restoreHint = nil
        permissionRows = [:]
        settingsStatusBadge = nil
        shortcutActiveLabel = nil
        modifiersPopup = nil
        lettersPopup = nil
        applyButton = nil
        shortcutErrorView = nil
        systemWarningView = nil
        shortcutTestRow = nil
        shortcutTestPromptLabel = nil
        shortcutTestStatusLabel = nil
        suggestionButton = nil
        currentSuggestion = nil
        loginToggleRow = nil
        loginSwitch = nil
        loginApprovalStack = nil
        loginMessageLabel = nil
        loginErrorView = nil
        updatesSwitch = nil

        recoveryStatusBadge = nil
        recoveryShortcutLabel = nil
    }

    // MARK: - Guide & Trial Page

    private func buildGuideView() -> NSView {
        let root = verticalStack(spacing: 0, alignment: .leading)

        let scroll = makeScrollView()
        let docContainer = FlippedView()
        docContainer.translatesAutoresizingMaskIntoConstraints = false

        let content = verticalStack(spacing: 14, alignment: .centerX)
        content.edgeInsets = NSEdgeInsets(top: 20, left: 32, bottom: 20, right: 32)

        let iconView = NSImageView(image: NSApp.applicationIconImage)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.setAccessibilityElement(false)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 58),
            iconView.heightAnchor.constraint(equalToConstant: 58)
        ])
        content.addArrangedSubview(iconView)

        let title = wrappingLabel("", font: .boldSystemFont(ofSize: 17), alignment: .center)
        guideTitleLabel = title
        content.addFullWidthSubview(title)

        let pill = buildArrangementPill()
        guideArrangementPill = pill
        content.addArrangedSubview(pill)

        let drag = wrappingLabel(String(localized: "guide.drag"), alignment: .center)
        guideDragLabel = drag
        content.addFullWidthSubview(drag)

        let privacy = wrappingLabel(
            String(localized: "guide.privacy"),
            font: .systemFont(ofSize: NSFont.smallSystemFontSize + 1),
            color: .secondaryLabelColor,
            alignment: .center
        )
        guidePrivacyLabel = privacy
        content.addFullWidthSubview(privacy)

        let trialSub = wrappingLabel("", alignment: .center)
        guideTrialSubLabel = trialSub
        content.addFullWidthSubview(trialSub)

        let status = StatusBadgeView()
        guideStatusBadge = status
        content.addArrangedSubview(status)

        let toggleLabel = wrappingLabel("", alignment: .center)
        guideToggleLabel = toggleLabel
        content.addFullWidthSubview(toggleLabel)

        let defaultKeys = wrappingLabel(
            String(localized: "guide.defaultKeys"),
            font: .systemFont(ofSize: NSFont.smallSystemFontSize + 1),
            color: .secondaryLabelColor,
            alignment: .center
        )
        guideDefaultKeysLabel = defaultKeys
        content.addFullWidthSubview(defaultKeys)

        let errorView = WarningBannerView()
        guideErrorView = errorView
        content.addFullWidthSubview(errorView)

        let setShortcut = NSButton(
            title: String(localized: "guide.setShortcut"),
            target: app,
            action: #selector(AppController.openPreferences)
        )
        content.addArrangedSubview(setShortcut)

        let recoveryLink = linkButton(
            title: String(localized: "menu.recovery"),
            target: app,
            action: #selector(AppController.openRecovery)
        )
        content.addArrangedSubview(recoveryLink)

        docContainer.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: docContainer.topAnchor),
            content.leadingAnchor.constraint(equalTo: docContainer.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: docContainer.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: docContainer.bottomAnchor)
        ])

        scroll.documentView = docContainer
        NSLayoutConstraint.activate([
            docContainer.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])
        root.addFullWidthSubview(scroll)
        root.addFullWidthSubview(horizontalSeparator())

        let leftBtn = NSButton(title: "", target: self, action: #selector(guideLeftAction))
        let rightBtn = NSButton(title: "", target: self, action: #selector(guideRightAction))
        rightBtn.keyEquivalent = "\r"
        guideLeftButton = leftBtn
        guideRightButton = rightBtn

        let footer = horizontalBar(left: [leftBtn], right: [rightBtn])
        root.addFullWidthSubview(footer)
        return root
    }

    private func buildArrangementPill() -> NSView {
        let pill = PillView()
        let row = horizontalStack(spacing: 14, alignment: .centerY)
        row.edgeInsets = NSEdgeInsets(top: 10, left: 24, bottom: 10, right: 24)

        row.addArrangedSubview(symbolLabel(symbol: "cloud", text: String(localized: "guide.hide")))

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.heightAnchor.constraint(equalToConstant: 22)
        ])
        row.addArrangedSubview(divider)

        row.addArrangedSubview(symbolLabel(symbol: "bell", text: String(localized: "guide.keep")))

        let mark = NSImageView(image: MenuMark.normal)
        mark.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            mark.widthAnchor.constraint(equalToConstant: 18),
            mark.heightAnchor.constraint(equalToConstant: 18)
        ])
        row.addArrangedSubview(mark)

        pill.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: pill.topAnchor),
            row.leadingAnchor.constraint(equalTo: pill.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: pill.trailingAnchor),
            row.bottomAnchor.constraint(equalTo: pill.bottomAnchor)
        ])
        pill.setAccessibilityElement(true)
        pill.setAccessibilityChildren([])
        pill.setAccessibilityLabel(String(localized: "guide.order"))
        return pill
    }

    private func refreshGuide() {
        let tried = session.page == .trial
        let folded = session.divider == .wide

        guideTitleLabel?.stringValue = tried ? trialTitle : String(localized: "guide.title")
        guideArrangementPill?.isHidden = tried
        guideDragLabel?.isHidden = tried
        guidePrivacyLabel?.isHidden = tried

        guideTrialSubLabel?.isHidden = !tried
        if tried {
            guideTrialSubLabel?.stringValue = folded
                ? String(localized: "trial.check")
                : String(localized: "trial.next")
        }
        guideStatusBadge?.isHidden = !tried
        guideStatusBadge?.update(folded: folded)

        if let active = preferences.active {
            guideToggleLabel?.isHidden = false
            guideToggleLabel?.stringValue = formatted("guide.toggle", active.label)
            guideDefaultKeysLabel?.isHidden = !(active == Shortcut() && !tried)
        } else {
            guideToggleLabel?.isHidden = true
            guideDefaultKeysLabel?.isHidden = true
        }

        guideErrorView?.update(message: preferences.shortcutError)

        if tried {
            guideLeftButton?.title = String(localized: "trial.retry")
            guideRightButton?.title = folded
                ? String(localized: "trial.finish")
                : String(localized: "trial.done")
        } else {
            guideLeftButton?.title = String(localized: "guide.later")
            guideRightButton?.title = String(localized: "guide.try")
        }
    }

    @objc private func guideLeftAction() {
        if session.page == .trial {
            app.openGuide()
        } else {
            app.close()
        }
    }

    @objc private func guideRightAction() {
        if session.page == .trial {
            app.close()
        } else {
            app.beginTrial()
        }
    }

    // MARK: - Settings Page

    private func buildSettingsView() -> NSView {
        let root = verticalStack(spacing: 0, alignment: .leading)

        let status = StatusBadgeView()
        settingsStatusBadge = status
        let arrangeBtn = NSButton(
            title: String(localized: "settings.arrange"),
            target: app,
            action: #selector(AppController.openGuide)
        )
        let recoveryBtn = NSButton(
            title: String(localized: "settings.recovery"),
            target: app,
            action: #selector(AppController.openRecovery)
        )
        root.addFullWidthSubview(horizontalBar(left: [status], right: [arrangeBtn, recoveryBtn]))
        root.addFullWidthSubview(horizontalSeparator())

        let scroll = makeScrollView()
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false

        let formStack = verticalStack(spacing: 14, alignment: .leading)
        formStack.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)

        formStack.addFullWidthSubview(buildLayoutSection())

        // Keyboard Shortcut
        let shortcutCard = CardView()
        let shortcutStack = shortcutCard.contentStack

        let headerRow = horizontalStack(spacing: 8, alignment: .centerY)
        let titleLabel = NSTextField(labelWithString: String(localized: "shortcut.title"))
        titleLabel.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let activeLabel = NSTextField(labelWithString: "")
        activeLabel.alignment = .right
        shortcutActiveLabel = activeLabel
        headerRow.addArrangedSubview(titleLabel)
        headerRow.addArrangedSubview(spacerView())
        headerRow.addArrangedSubview(activeLabel)
        shortcutStack.addFullWidthSubview(headerRow)

        let pickerRow = horizontalStack(spacing: 8, alignment: .centerY)
        let modPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        for modifier in Shortcut.Modifiers.allCases {
            modPopup.addItem(withTitle: modifier.label)
        }
        modPopup.setAccessibilityLabel(String(localized: "shortcut.modifiers"))
        modPopup.target = self
        modPopup.action = #selector(modifiersChanged(_:))
        modPopup.widthAnchor.constraint(equalToConstant: 110).isActive = true
        modifiersPopup = modPopup

        let letterPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        letterPopup.addItems(withTitles: Shortcut.letterLabels)
        letterPopup.setAccessibilityLabel(String(localized: "shortcut.letter"))
        letterPopup.target = self
        letterPopup.action = #selector(letterChanged(_:))
        letterPopup.widthAnchor.constraint(equalToConstant: 70).isActive = true
        lettersPopup = letterPopup

        let applyBtn = NSButton(
            title: String(localized: "shortcut.apply"),
            target: self,
            action: #selector(applyShortcut)
        )
        applyBtn.bezelStyle = .rounded
        applyButton = applyBtn

        let resetBtn = linkButton(
            title: String(localized: "shortcut.reset"),
            target: self,
            action: #selector(resetShortcut)
        )

        pickerRow.addArrangedSubview(modPopup)
        pickerRow.addArrangedSubview(letterPopup)
        pickerRow.addArrangedSubview(applyBtn)
        pickerRow.addArrangedSubview(spacerView())
        pickerRow.addArrangedSubview(resetBtn)
        shortcutStack.addFullWidthSubview(pickerRow)

        let errBanner = WarningBannerView()
        shortcutErrorView = errBanner
        shortcutStack.addFullWidthSubview(errBanner)

        let sysBanner = WarningBannerView()
        systemWarningView = sysBanner
        shortcutStack.addFullWidthSubview(sysBanner)

        let testRow = horizontalStack(spacing: 8, alignment: .centerY)
        let testPrompt = NSTextField(labelWithString: "")
        let testStatus = NSTextField(labelWithString: "")
        testStatus.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        testStatus.alignment = .right
        shortcutTestPromptLabel = testPrompt
        shortcutTestStatusLabel = testStatus
        testRow.addArrangedSubview(testPrompt)
        testRow.addArrangedSubview(spacerView())
        testRow.addArrangedSubview(testStatus)
        shortcutTestRow = testRow
        shortcutStack.addFullWidthSubview(testRow)

        let conflictsLabel = wrappingLabel(
            String(localized: "shortcut.conflicts"),
            font: .systemFont(ofSize: NSFont.smallSystemFontSize + 1),
            color: .secondaryLabelColor
        )
        shortcutStack.addFullWidthSubview(conflictsLabel)

        let suggestBtn = linkButton(title: "", target: self, action: #selector(selectSuggestion))
        suggestionButton = suggestBtn
        shortcutStack.addArrangedSubview(suggestBtn)

        formStack.addFullWidthSubview(shortcutCard)

        // Login & Updates
        let generalCard = CardView()
        let generalStack = generalCard.contentStack

        let loginRow = horizontalStack(spacing: 8, alignment: .centerY)
        let loginTitle = NSTextField(labelWithString: String(localized: "login.title"))
        let loginToggle = NSSwitch()
        loginToggle.target = self
        loginToggle.action = #selector(loginToggled(_:))
        loginSwitch = loginToggle
        loginRow.addArrangedSubview(loginTitle)
        loginRow.addArrangedSubview(spacerView())
        loginRow.addArrangedSubview(loginToggle)
        loginToggleRow = loginRow
        generalStack.addFullWidthSubview(loginRow)

        let approvalStack = verticalStack(spacing: 8, alignment: .leading)
        approvalStack.addFullWidthSubview(wrappingLabel(String(localized: "login.approval")))
        let approvalButtons = horizontalStack(spacing: 8, alignment: .centerY)
        approvalButtons.addArrangedSubview(NSButton(
            title: String(localized: "login.systemSettings"),
            target: self,
            action: #selector(openLoginSystemSettings)
        ))
        approvalButtons.addArrangedSubview(NSButton(
            title: String(localized: "login.remove"),
            target: self,
            action: #selector(removeLoginItem)
        ))
        approvalStack.addArrangedSubview(approvalButtons)
        loginApprovalStack = approvalStack
        generalStack.addFullWidthSubview(approvalStack)

        let loginMsg = wrappingLabel("")
        loginMessageLabel = loginMsg
        generalStack.addFullWidthSubview(loginMsg)

        let loginErr = WarningBannerView()
        loginErrorView = loginErr
        generalStack.addFullWidthSubview(loginErr)

        if preferences.bundled {
            generalStack.addFullWidthSubview(horizontalSeparator())
            let updatesRow = horizontalStack(spacing: 8, alignment: .centerY)
            let updatesTitle = NSTextField(labelWithString: String(localized: "settings.updates"))
            let toggle = NSSwitch()
            toggle.target = self
            toggle.action = #selector(updatesToggled(_:))
            updatesSwitch = toggle
            updatesRow.addArrangedSubview(updatesTitle)
            updatesRow.addArrangedSubview(spacerView())
            updatesRow.addArrangedSubview(toggle)
            generalStack.addFullWidthSubview(updatesRow)
        }

        formStack.addFullWidthSubview(generalCard)

        doc.addSubview(formStack)
        NSLayoutConstraint.activate([
            formStack.topAnchor.constraint(equalTo: doc.topAnchor),
            formStack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            formStack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            formStack.bottomAnchor.constraint(equalTo: doc.bottomAnchor)
        ])

        scroll.documentView = doc
        NSLayoutConstraint.activate([
            doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])
        root.addFullWidthSubview(scroll)
        root.addFullWidthSubview(horizontalSeparator())

        let restoreBtn = NSButton(
            title: String(localized: "menu.restore"),
            target: app,
            action: #selector(AppController.restore)
        )
        let restoreHint = NSTextField(labelWithString: String(localized: "settings.restoreHint"))
        self.restoreHint = restoreHint
        restoreHint.font = .systemFont(ofSize: NSFont.smallSystemFontSize + 1)
        restoreHint.textColor = .secondaryLabelColor
        let quitBtn = NSButton(
            title: String(localized: "menu.quit"),
            target: app,
            action: #selector(AppController.quit)
        )
        root.addFullWidthSubview(horizontalBar(left: [restoreBtn, restoreHint], right: [quitBtn]))
        return root
    }

    private func buildLayoutSection() -> NSView {
        let card = CardView()
        let stack = card.contentStack
        let title = NSTextField(labelWithString: String(localized: "layout.title"))
        title.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        stack.addArrangedSubview(title)
        let row = horizontalStack(spacing: 8, alignment: .centerY)
        row.distribution = .fillEqually
        for layout in ExpansionLayout.allCases {
            let button = LayoutCard(layout: layout)
            button.target = self
            button.action = #selector(selectLayout(_:))
            row.addArrangedSubview(button)
            layoutCards.append(button)
        }
        stack.addFullWidthSubview(row)

        let options = verticalStack(spacing: 7, alignment: .leading)
        for (index, key) in (["layout.close", "layout.tooltips", "layout.filter"] as [String.LocalizationValue]).enumerated() {
            let checkbox = NSButton(checkboxWithTitle: String(localized: key), target: self,
                                    action: #selector(changeOption(_:)))
            checkbox.tag = index
            options.addArrangedSubview(checkbox)
            layoutOptions.append(checkbox)
        }
        options.addFullWidthSubview(horizontalSeparator())
        for (index, permission) in PanelPermission.allCases.enumerated() {
            let row = horizontalStack(spacing: 6, alignment: .centerY)
            let label = wrappingLabel("", font: .systemFont(ofSize: 12), color: .secondaryLabelColor)
            let button = linkButton(title: String(localized: "login.systemSettings"), target: self,
                                    action: #selector(openPermission(_:)))
            button.tag = index
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
            row.addArrangedSubview(label)
            row.addArrangedSubview(spacerView())
            row.addArrangedSubview(button)
            permissionRows[permission] = (label, button)
            options.addFullWidthSubview(row)
        }
        layoutDetails = options
        stack.addFullWidthSubview(options)
        return card
    }

    private func refreshLayout() {
        let options = preferences.expansion
        for button in layoutCards {
            button.state = button.choice == options.layout ? .on : .off
            button.needsDisplay = true
        }
        layoutDetails?.isHidden = options.layout == .inline
        restoreHint?.isHidden = options.layout != .inline
        for box in layoutOptions {
            switch box.tag {
            case 0: box.state = options.closeOnBlur ? .on : .off
            case 1:
                box.state = options.showTooltips ? .on : .off
                box.isHidden = options.layout != .bar
            default:
                box.state = options.showFilter ? .on : .off
                box.isHidden = options.layout != .list
            }
        }
        if displayedLayout != options.layout {
            displayedLayout = options.layout
            refreshPermissions()
        }
    }

    func refreshPermissions() {
        guard preferences.expansion.layout != .inline else { return }
        let access = PanelPermission.accessibility.granted
        for (permission, (label, button)) in permissionRows {
            let granted = permission == .accessibility ? access : permission.granted
            let key: String.LocalizationValue
            switch permission {
            case .accessibility: key = granted ? "layout.axGranted" : "layout.axMissing"
            case .recording where !access:
                key = granted ? "layout.captureWaiting" : "layout.captureOptional"
            case .recording:
                key = granted ? "layout.captureGranted" : "layout.captureMissing"
            }
            label.stringValue = String(localized: key)
            button.isHidden = granted
            button.setAccessibilityLabel(label.stringValue + " " + button.title)
        }
    }

    @objc private func selectLayout(_ sender: LayoutCard) {
        var options = preferences.expansion
        options.layout = sender.choice
        app.changeExpansion(options)
        refreshLayout()
    }

    @objc private func changeOption(_ sender: NSButton) {
        var options = preferences.expansion
        switch sender.tag {
        case 0: options.closeOnBlur = sender.state == .on
        case 1: options.showTooltips = sender.state == .on
        default: options.showFilter = sender.state == .on
        }
        app.changeExpansion(options)
    }

    @objc private func openPermission(_ sender: NSButton) {
        PanelPermission.allCases[sender.tag].openSettings()
    }

    private func refreshSettings() {
        refreshLayout()
        settingsStatusBadge?.update(folded: session.divider == .wide)

        if let active = preferences.active {
            shortcutActiveLabel?.stringValue = formatted("shortcut.active", active.label)
        } else {
            shortcutActiveLabel?.stringValue = String(localized: "shortcut.inactive")
        }

        if let modIndex = Shortcut.Modifiers.allCases.firstIndex(of: preferences.modifiers),
           modifiersPopup?.indexOfSelectedItem != modIndex {
            modifiersPopup?.selectItem(at: modIndex)
        }
        if let letterIndex = preferences.selection?.letterIndex,
           lettersPopup?.indexOfSelectedItem != letterIndex {
            lettersPopup?.selectItem(at: letterIndex)
        }

        let canApply = preferences.canApply
        applyButton?.isEnabled = canApply
        applyButton?.bezelColor = canApply ? .controlAccentColor : nil

        shortcutErrorView?.update(message: preferences.shortcutError)

        if let conflict = preferences.systemConflict {
            systemWarningView?.update(message: formatted("shortcut.systemConflict", conflict.label))
        } else if preferences.systemShortcuts == nil {
            systemWarningView?.update(message: String(localized: "shortcut.systemUnavailable"))
        } else {
            systemWarningView?.update(message: nil)
        }

        if let active = preferences.active {
            shortcutTestRow?.isHidden = false
            shortcutTestPromptLabel?.stringValue = formatted("shortcut.test", active.label)
            if let formattedTime = preferences.formattedLastShortcutPress {
                shortcutTestStatusLabel?.stringValue = formatted("shortcut.received", formattedTime)
                shortcutTestStatusLabel?.textColor = .labelColor
            } else {
                shortcutTestStatusLabel?.stringValue = String(localized: "shortcut.waiting")
                shortcutTestStatusLabel?.textColor = .secondaryLabelColor
            }
        } else {
            shortcutTestRow?.isHidden = true
        }

        let suggestion = preferences.suggestion
        currentSuggestion = suggestion
        if let suggestion {
            suggestionButton?.isHidden = false
            suggestionButton?.title = formatted("shortcut.suggest", suggestion.label)
        } else {
            suggestionButton?.isHidden = true
        }

        switch preferences.login {
        case .notRegistered, .enabled:
            loginToggleRow?.isHidden = false
            loginApprovalStack?.isHidden = true
            loginMessageLabel?.isHidden = true
            loginSwitch?.state = preferences.login == .enabled ? .on : .off
        case .requiresApproval:
            loginToggleRow?.isHidden = true
            loginApprovalStack?.isHidden = false
            loginMessageLabel?.isHidden = true
        case nil:
            loginToggleRow?.isHidden = true
            loginApprovalStack?.isHidden = true
            loginMessageLabel?.isHidden = false
            loginMessageLabel?.stringValue = String(localized: "login.unbundled")
        default:
            loginToggleRow?.isHidden = true
            loginApprovalStack?.isHidden = true
            loginMessageLabel?.isHidden = false
            loginMessageLabel?.stringValue = String(localized: "login.unavailable")
        }
        loginErrorView?.update(message: preferences.loginError)

        if let updatesSwitch {
            updatesSwitch.state = preferences.automaticUpdateChecksEnabled ? .on : .off
        }
    }

    @objc private func modifiersChanged(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        let cases = Shortcut.Modifiers.allCases
        if index >= 0, index < cases.count {
            preferences.modifiers = cases[index]
        }
    }

    @objc private func letterChanged(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        if index >= 0, index < Shortcut.letters.count {
            preferences.letter = Shortcut.letters[index]
        }
    }

    @objc private func applyShortcut() { preferences.apply() }
    @objc private func resetShortcut() { preferences.resetSelection() }

    @objc private func selectSuggestion() {
        if let suggestion = currentSuggestion {
            preferences.select(suggestion)
        }
    }

    @objc private func loginToggled(_ sender: NSSwitch) {
        preferences.setLogin(sender.state == .on)
    }

    @objc private func openLoginSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    @objc private func removeLoginItem() {
        preferences.setLogin(false)
    }

    @objc private func updatesToggled(_ sender: NSSwitch) {
        preferences.automaticUpdateChecksEnabled = sender.state == .on
    }

    // MARK: - Recovery Page

    private func buildRecoveryView() -> NSView {
        let root = verticalStack(spacing: 0, alignment: .leading)

        let scroll = makeScrollView()
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false

        let formStack = verticalStack(spacing: 14, alignment: .leading)
        formStack.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)

        let section1 = CardView(title: String(localized: "recovery.resetTitle"))
        let status = StatusBadgeView()
        recoveryStatusBadge = status
        section1.contentStack.addArrangedSubview(status)
        section1.contentStack.addFullWidthSubview(wrappingLabel(String(localized: "recovery.reopen")))
        let shortcutLabel = wrappingLabel("")
        recoveryShortcutLabel = shortcutLabel
        section1.contentStack.addFullWidthSubview(shortcutLabel)
        formStack.addFullWidthSubview(section1)

        let section2 = CardView(title: String(localized: "recovery.spaceTitle"))
        section2.contentStack.addFullWidthSubview(wrappingLabel(String(localized: "recovery.space")))
        formStack.addFullWidthSubview(section2)

        let section3 = CardView(title: String(localized: "recovery.moveTitle"))
        section3.contentStack.addFullWidthSubview(wrappingLabel(String(localized: "recovery.move")))
        formStack.addFullWidthSubview(section3)

        doc.addSubview(formStack)
        NSLayoutConstraint.activate([
            formStack.topAnchor.constraint(equalTo: doc.topAnchor),
            formStack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            formStack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            formStack.bottomAnchor.constraint(equalTo: doc.bottomAnchor)
        ])

        scroll.documentView = doc
        NSLayoutConstraint.activate([
            doc.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])
        root.addFullWidthSubview(scroll)
        root.addFullWidthSubview(horizontalSeparator())

        let quitBtn = NSButton(
            title: String(localized: "menu.quit"),
            target: app,
            action: #selector(AppController.quit)
        )
        let backBtn = NSButton(
            title: String(localized: "recovery.back"),
            target: app,
            action: #selector(AppController.openPreferences)
        )
        let restoreBtn = NSButton(
            title: String(localized: "menu.restore"),
            target: app,
            action: #selector(AppController.restore)
        )
        restoreBtn.keyEquivalent = "\r"
        root.addFullWidthSubview(horizontalBar(left: [quitBtn], right: [backBtn, restoreBtn]))
        return root
    }

    private func refreshRecovery() {
        recoveryStatusBadge?.update(folded: session.divider == .wide)
        if let active = preferences.active {
            recoveryShortcutLabel?.isHidden = false
            recoveryShortcutLabel?.stringValue = formatted("recovery.shortcut", active.label)
        } else {
            recoveryShortcutLabel?.isHidden = true
        }
    }
}

// MARK: - Lightweight Reusable AppKit Components

/// Draw the miniature in points using dynamic system colors. Keep the whole
/// card a single focusable control with a spoken label, help text and state.
private final class LayoutCard: NSButton {
    let choice: ExpansionLayout
    private let detail: String

    init(layout: ExpansionLayout) {
        choice = layout
        let name: String.LocalizationValue
        let hint: String.LocalizationValue
        switch layout {
        case .inline: name = "layout.inline"; hint = "layout.inlineDetail"
        case .bar: name = "layout.bar"; hint = "layout.barDetail"
        case .list: name = "layout.list"; hint = "layout.listDetail"
        }
        detail = String(localized: hint)
        super.init(frame: .zero)
        title = String(localized: name)
        setButtonType(.toggle)
        isBordered = false
        setAccessibilityLabel(title)
        setAccessibilityHelp(detail)
        identifier = NSUserInterfaceItemIdentifier("layout." + layout.rawValue)
        heightAnchor.constraint(equalToConstant: 104).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let selected = state == .on
        let edge = selected ? NSColor.controlAccentColor : NSColor.separatorColor
        let card = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 10, yRadius: 10)
        edge.withAlphaComponent(isHighlighted ? 0.15 : selected ? 0.055 : 0.025).setFill()
        card.fill()
        edge.setStroke()
        card.lineWidth = selected ? 2 : 1
        card.stroke()

        func mark(_ rect: NSRect, _ radius: CGFloat, _ color: NSColor) {
            color.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        }
        let width = bounds.width
        let ink = NSColor.secondaryLabelColor
        let tint = NSColor.quaternaryLabelColor
        mark(NSRect(x: 9, y: 10, width: width - 18, height: 47), 6, .windowBackgroundColor)
        mark(NSRect(x: 9, y: 10, width: width - 18, height: 11), 3, tint)
        mark(NSRect(x: width / 2 - 10, y: 10, width: 20, height: 6), 2, ink)
        for index in 0..<(choice == .inline ? 6 : 2) {
            mark(NSRect(x: width - 17 - CGFloat(index) * 7, y: 14, width: 4, height: 4),
                 2, index == 1 ? .labelColor : ink)
        }
        if choice == .bar {
            mark(NSRect(x: width - 72, y: 26, width: 56, height: 15), 5, tint)
            for index in 0..<5 {
                mark(NSRect(x: width - 66 + CGFloat(index) * 10, y: 31, width: 5, height: 5), 2.5, ink)
            }
        } else if choice == .list {
            mark(NSRect(x: width - 66, y: 24, width: 50, height: 30), 5, tint)
            for index in 0..<3 {
                let y = CGFloat(28 + index * 8)
                mark(NSRect(x: width - 60, y: y, width: 4, height: 4), 2, ink)
                mark(NSRect(x: width - 52, y: y + 1, width: 24, height: 2), 1, ink)
            }
        }
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        for (text, y, font, color) in [(title, 63, NSFont.systemFont(ofSize: 12, weight: .semibold), NSColor.labelColor),
                                       (detail, 81, NSFont.systemFont(ofSize: 11), ink)] {
            (text as NSString).draw(in: NSRect(x: 4, y: CGFloat(y), width: width - 8, height: 18),
                                    withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
        }
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

private final class PillView: NSView {
    override var wantsUpdateLayer: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
    }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
    }
}

private final class CardView: NSView {
    let contentStack: NSStackView

    init(title: String? = nil) {
        contentStack = verticalStack(spacing: 10, alignment: .leading)
        contentStack.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let outer = verticalStack(spacing: 6, alignment: .leading)
        if let title {
            let heading = NSTextField(labelWithString: title)
            heading.font = .boldSystemFont(ofSize: NSFont.smallSystemFontSize + 1)
            heading.textColor = .secondaryLabelColor
            outer.addFullWidthSubview(heading)
        }

        let box = NSBox()
        box.boxType = .custom
        box.cornerRadius = 10
        box.borderWidth = 1
        box.borderColor = .separatorColor
        box.fillColor = .controlBackgroundColor
        box.contentViewMargins = .zero
        box.translatesAutoresizingMaskIntoConstraints = false

        if let boxContent = box.contentView {
            boxContent.addSubview(contentStack)
            NSLayoutConstraint.activate([
                contentStack.topAnchor.constraint(equalTo: boxContent.topAnchor),
                contentStack.leadingAnchor.constraint(equalTo: boxContent.leadingAnchor),
                contentStack.trailingAnchor.constraint(equalTo: boxContent.trailingAnchor),
                contentStack.bottomAnchor.constraint(equalTo: boxContent.bottomAnchor)
            ])
        }
        outer.addFullWidthSubview(box)

        addSubview(outer)
        NSLayoutConstraint.activate([
            outer.topAnchor.constraint(equalTo: topAnchor),
            outer.leadingAnchor.constraint(equalTo: leadingAnchor),
            outer.trailingAnchor.constraint(equalTo: trailingAnchor),
            outer.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

private final class StatusBadgeView: NSView {
    private let iconView = NSImageView()
    private let textLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let row = horizontalStack(spacing: 6, alignment: .centerY)
        iconView.setAccessibilityElement(false)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18)
        ])
        row.addArrangedSubview(iconView)
        row.addArrangedSubview(textLabel)
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        setAccessibilityElement(true)
        setAccessibilityChildren([])
        update(folded: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(folded: Bool) {
        iconView.image = MenuMark.image(folded: folded)
        let text = folded ? String(localized: "status.folded") : String(localized: "status.normal")
        if textLabel.stringValue != text {
            textLabel.stringValue = text
            setAccessibilityLabel(text)
        }
    }
}

private final class WarningBannerView: NSView {
    private let textLabel: NSTextField

    override init(frame frameRect: NSRect) {
        textLabel = wrappingLabel("")
        super.init(frame: frameRect)
        let row = horizontalStack(spacing: 8, alignment: .top)
        let icon = NSImageView()
        if let symbol = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil) {
            icon.image = symbol
            icon.contentTintColor = .systemOrange
        }
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.setContentCompressionResistancePriority(.required, for: .horizontal)
        row.addArrangedSubview(icon)
        row.addArrangedSubview(textLabel)
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(message: String?) {
        if let message {
            isHidden = false
            if textLabel.stringValue != message {
                textLabel.stringValue = message
            }
        } else {
            isHidden = true
        }
    }
}

// MARK: - Layout Helpers

private extension NSStackView {
    func addFullWidthSubview(_ subview: NSView) {
        subview.translatesAutoresizingMaskIntoConstraints = false
        addArrangedSubview(subview)
        NSLayoutConstraint.activate([
            subview.leadingAnchor.constraint(equalTo: leadingAnchor, constant: edgeInsets.left),
            subview.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -edgeInsets.right)
        ])
    }
}

@MainActor
private func makeScrollView() -> NSScrollView {
    let scroll = NSScrollView()
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.borderType = .noBorder
    scroll.translatesAutoresizingMaskIntoConstraints = false
    scroll.setContentHuggingPriority(.defaultLow, for: .vertical)
    return scroll
}

@MainActor
private func verticalStack(
    spacing: CGFloat,
    alignment: NSLayoutConstraint.Attribute
) -> NSStackView {
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.spacing = spacing
    stack.alignment = alignment
    stack.translatesAutoresizingMaskIntoConstraints = false
    return stack
}

@MainActor
private func horizontalStack(
    spacing: CGFloat,
    alignment: NSLayoutConstraint.Attribute
) -> NSStackView {
    let stack = NSStackView()
    stack.orientation = .horizontal
    stack.spacing = spacing
    stack.alignment = alignment
    stack.translatesAutoresizingMaskIntoConstraints = false
    return stack
}

@MainActor
private func horizontalBar(left: [NSView], right: [NSView]) -> NSView {
    let bar = horizontalStack(spacing: 8, alignment: .centerY)
    bar.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
    bar.setContentHuggingPriority(.required, for: .vertical)
    for view in left { bar.addArrangedSubview(view) }
    bar.addArrangedSubview(spacerView())
    for view in right { bar.addArrangedSubview(view) }
    return bar
}

@MainActor
private func spacerView() -> NSView {
    let view = NSView()
    view.setContentHuggingPriority(.defaultLow, for: .horizontal)
    view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return view
}

@MainActor
private func horizontalSeparator() -> NSBox {
    let sep = NSBox()
    sep.boxType = .separator
    sep.translatesAutoresizingMaskIntoConstraints = false
    return sep
}

@MainActor
private func wrappingLabel(
    _ text: String,
    font: NSFont = .systemFont(ofSize: NSFont.systemFontSize),
    color: NSColor = .labelColor,
    alignment: NSTextAlignment = .natural
) -> NSTextField {
    let field = NSTextField(wrappingLabelWithString: text)
    field.font = font
    field.textColor = color
    field.alignment = alignment
    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return field
}

@MainActor
private func linkButton(title: String, target: AnyObject?, action: Selector) -> NSButton {
    let button = NSButton(title: title, target: target, action: action)
    button.isBordered = false
    button.contentTintColor = .linkColor
    button.font = .systemFont(ofSize: NSFont.systemFontSize)
    return button
}

@MainActor
private func symbolLabel(symbol: String, text: String) -> NSView {
    let row = horizontalStack(spacing: 4, alignment: .centerY)
    let icon = NSImageView()
    icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
    icon.contentTintColor = .labelColor
    row.addArrangedSubview(icon)
    row.addArrangedSubview(NSTextField(labelWithString: text))
    return row
}
