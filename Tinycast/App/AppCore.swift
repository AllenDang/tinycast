import AppKit
import SwiftUI

/// Single owner of every long-lived manager. Wired up once from the app delegate.
@MainActor
@Observable
final class AppCore {
    static let shared = AppCore()
    let launcherRanking: LauncherRankingStore
    let appIndex: AppIndex
    let customCommands = CustomCommandStore()
    let aiCommands = AICommandStore()
    let aiProvider = AIProviderStore()
    let aiCommandSession = AICommandSession()
    let clipboardStore: ClipboardStore
    let clipboardManager: ClipboardMonitor
    let hotKeys = HotKeyBindings()
    let hyperKeyTap = HyperKeyTap()
    let windowMover = WindowMover()
    let settings: AppSettings
    let favorites = FavoritesStore()
    let visibility = VisibilityStore()
    let calcHistory = CalculatorHistoryStore()
    let currencyRates = CurrencyRateStore()
    let runningApps = RunningAppsMonitor()
    let palette = PaletteState()
    let uninstall = UninstallSession()
    #if UI_TESTING
    let launcherInputMetrics = LauncherInputMetrics()
    #endif

    @ObservationIgnored private lazy var windowController = PaletteWindowController(
        settings: settings,
        palette: palette,
        rootContent: { [unowned self] in self.makePaletteContent() })
    @ObservationIgnored private lazy var messageHUD = MessageHUDController(settings: settings)
    @ObservationIgnored private lazy var presentation = PresentationActions(
        confirm: { [unowned self] title, message, symbol, action, tone, role in
            await self.dialogs.confirm(
                title: title, message: message, symbol: symbol, tone: tone,
                confirmTitle: action, confirmRole: role)
        },
        notice: { [unowned self] title, message, symbol, tone in
            await self.dialogs.notice(title: title, message: message, symbol: symbol, tone: tone)
        },
        reportFailure: { [unowned self] title, message, symbol, recovery in
            await self.dialogs.reportFailure(
                title: title, message: message, symbol: symbol, recovery: recovery)
        },
        showMessage: { [unowned self] message, tone in
            self.messageHUD.show(message: message, tone: tone)
        },
        pickVolume: { [unowned self] current in
            await self.dialogs.pickVolume(current: current)
        })
    @ObservationIgnored private(set) lazy var paletteCoordinator = PaletteCoordinator(
        controller: windowController, auxWindows: auxWindows, settings: settings,
        palette: palette, aiProvider: aiProvider, appIndex: appIndex,
        settingsContent: { [unowned self] tab in self.makeSettingsContent(tab: tab) },
        onboardingContent: { [unowned self] in self.makeOnboardingContent() })
    @ObservationIgnored private(set) lazy var aiCommandCoordinator = AICommandCoordinator(
        providerStore: aiProvider, commandStore: aiCommands, session: aiCommandSession,
        paletteState: palette, palette: paletteCoordinator, presentation: presentation)
    @ObservationIgnored private(set) lazy var calculatorCoordinator = CalculatorCoordinator(
        history: calcHistory, palette: paletteCoordinator)
    @ObservationIgnored private(set) lazy var clipboardCoordinator = ClipboardCoordinator(
        store: clipboardStore, paletteState: palette, windowController: windowController,
        palette: paletteCoordinator, presentation: presentation)
    @ObservationIgnored private(set) lazy var windowManagementCoordinator =
        WindowManagementCoordinator(
            settings: settings, appIndex: appIndex, mover: windowMover,
            palette: paletteCoordinator)
    @ObservationIgnored private(set) lazy var systemActionCoordinator = SystemActionCoordinator(
        palette: paletteCoordinator, volumeHUD: volumeHUD, presentation: presentation)
    @ObservationIgnored private(set) lazy var uninstallCoordinator = UninstallCoordinator(
        session: uninstall, appIndex: appIndex, runningApps: runningApps,
        palette: palette, paletteCoordinator: paletteCoordinator, hotKeys: hotKeys,
        favorites: favorites, visibility: visibility, ranking: launcherRanking,
        presentation: presentation)
    @ObservationIgnored private(set) lazy var dynamicToolCoordinator = DynamicToolCoordinator(
        scanner: makeDynamicToolScanner(),
        appIndex: appIndex, palette: paletteCoordinator, windows: auxWindows, presentation: presentation)
    @ObservationIgnored private(set) lazy var customCommandCoordinator = CustomCommandCoordinator(
        store: customCommands, settings: settings, appIndex: appIndex,
        palette: paletteCoordinator, hotKeys: hotKeys, favorites: favorites,
        visibility: visibility, ranking: launcherRanking, presentation: presentation)
    @ObservationIgnored private(set) lazy var backupCoordinator = BackupCoordinator(
        context: SettingsBackup.Context(
            settings: settings, clipboardStore: clipboardStore, hotKeys: hotKeys,
            customCommands: customCommands, favorites: favorites,
            visibility: visibility,
            replaceCustomCommands: { [unowned self] in
                self.customCommandCoordinator.replaceCustomCommands($0)
            }),
        confirm: { [unowned self] title, message, symbol, confirmTitle, tone, role in
            await self.presentation.confirm(title, message, symbol, confirmTitle, tone, role)
        },
        notice: { [unowned self] title, message, symbol, tone in
            await self.presentation.notice(title, message, symbol, tone)
        })
    @ObservationIgnored private(set) lazy var launcherCoordinator = LauncherCoordinator(
        ranking: launcherRanking, runningApps: runningApps, palette: paletteCoordinator,
        customCommands: customCommandCoordinator, dynamicTools: dynamicToolCoordinator,
        systemActions: systemActionCoordinator,
        windowManagement: windowManagementCoordinator,
        backup: backupCoordinator, uninstall: uninstallCoordinator,
        presentation: presentation)
    @ObservationIgnored private(set) lazy var legacyCleanup = LegacyFeatureCleanupCoordinator(
        makeRunner: {
            guard let bundleID = Bundle.main.bundleIdentifier else {
                throw CocoaError(.fileReadInvalidFileName)
            }
            let files = FileManager.default
            return try LegacyFeatureCleanupRunner(
                bundleID: bundleID,
                supportRoot: files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0],
                cachesRoot: files.urls(for: .cachesDirectory, in: .userDomainMask)[0],
                defaults: .standard,
                channelIsIdle: {
                    !NSWorkspace.shared.runningApplications.contains {
                        $0.bundleIdentifier == bundleID && $0.processIdentifier != getpid()
                    }
                },
                trash: { try files.trashItem(at: $0, resultingItemURL: nil) })
        },
        confirm: { [unowned self] in
            await self.presentation.confirm(
                "Clean up retired feature data?",
                "Move this channel’s old Snippets, Quicklinks database and Emoji history to Trash, "
                    + "then clear their preferences and shortcuts. Other channels are untouched. "
                    + "Quit other copies of this channel first. You can restore files from Trash.",
                "trash", "Move to Trash", .danger, .destructive)
        },
        report: { [unowned self] outcome in
            let completed = outcome.completed.isEmpty ? "No data was cleaned up."
                : "Cleaned up: " + outcome.completed.joined(separator: ", ") + "."
            let failures = outcome.failures.isEmpty ? ""
                : "\n\n" + outcome.failures.joined(separator: "\n") + "\nRetry from Settings → General."
            await self.presentation.notice(
                outcome.failures.isEmpty ? "Cleanup Complete" : "Cleanup Incomplete",
                completed + failures, "trash", outcome.failures.isEmpty ? .success : .danger)
        })
    private let volumeHUD = VolumeHUDController()
    private let auxWindows = AuxWindowController()
    private let dialogs = DialogController()
    private let healthTicker = HealthTicker()

    private init() {
        let launcherRanking = LauncherRankingStore()
        let settings = AppSettings()
        self.launcherRanking = launcherRanking
        self.settings = settings
        appIndex = AppIndex(ranking: launcherRanking)
        #if UI_TESTING
        let clipboardDirectory = ProcessInfo.processInfo.environment["TINYCAST_UI_METRICS_PATH"].map {
            URL(fileURLWithPath: $0).appendingPathExtension("clipboard")
        }
        clipboardStore = ClipboardStore(directory: clipboardDirectory)
        #else
        clipboardStore = ClipboardStore()
        #endif
        let clipboardManager = ClipboardMonitor(store: clipboardStore, settings: settings)
        self.clipboardManager = clipboardManager
    }

    private func makeDynamicToolScanner() -> DynamicToolScanner {
        #if UI_TESTING
        if let path = ProcessInfo.processInfo.environment["TINYCAST_UI_TOOLS_PATH"] {
            return DynamicToolScanner(directory: URL(fileURLWithPath: path))
        }
        #endif
        return DynamicToolScanner(bundleID: Bundle.main.bundleIdentifier ?? "com.tinycast.app")
    }

    func start() {
        Signposts.interval("AppCore.start") {
            UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 250])
            NSApp.setActivationPolicy(.accessory)
            NSApp.appearance = NSAppearance(named: .darkAqua)

            windowController.collapsed = { [weak self] in
                self?.paletteCoordinator.paletteIsCollapsed ?? false
            }
            windowController.showSettings = { [weak self] in
                self?.paletteCoordinator.showSettings()
            }

            #if UI_TESTING
            startLauncherUITest()
            #else
            clipboardStore.maxAge = settings.clipboardRetention.maxAge
            // Defer the SQLite read + prune off the launch path; the palette fills in later.
            Task { clipboardStore.load() }
            clipboardManager.start()

            appIndex.start(settings: settings)
            customCommands.onChange = { [weak self] _ in
                self?.customCommandCoordinator.applyCustomCommandsPresence()
            }
            customCommandCoordinator.applyCustomCommandsPresence()
            dynamicToolCoordinator.reload()
            windowManagementCoordinator.applyPresence()
            Task { await launcherRanking.preload() }
            Task { await appIndex.refresh() }
            currencyRates.start()

            hyperKeyTap.healthTicker = healthTicker
            hotKeys.doubleTapMonitor.healthTicker = healthTicker

            hotKeys.displayNameResolver = { [weak self] action in
                guard let self else { return nil }
                switch action {
                case .app(let bundleID):
                    return self.appIndex.apps.first {
                        $0.kind == .application && $0.bundleID == bundleID
                    }?.name
                case .settingsPane(let bundleID):
                    return self.appIndex.apps.first {
                        $0.kind == .systemSettings && $0.bundleID == bundleID
                    }?.name
                case .customCommand(let id):
                    return self.customCommands.command(id: id)?.name
                default:
                    return nil
                }
            }
            SystemActionRunner.onAsyncFailure = { [weak self] id, failure in
                self?.systemActionCoordinator.presentSystemActionFailure(id: id, failure: failure)
            }
            hotKeys.onTogglePalette = { [weak self] in self?.paletteCoordinator.togglePalette() }
            hotKeys.onToggleClipboard = { [weak self] in self?.paletteCoordinator.toggleClipboard() }
            hotKeys.onRunCustomCommand = { [weak self] id in
                self?.customCommandCoordinator.runCustomCommand(id: id)
            }
            hotKeys.onRunSystemAction = { [weak self] id in
                self?.systemActionCoordinator.runSystemAction(id: id)
            }
            hotKeys.onRunWindowCommand = { [weak self] id in
                self?.windowManagementCoordinator.run(id: id)
            }
            hotKeys.start(customCommandIDs: Set(customCommands.commands.map(\.id)))
            hyperKeyTap.start(settings: settings)

            observeFeatureSwitches()

            if !OnboardingState.hasOnboarded {
                OnboardingState.markShown()
                paletteCoordinator.showOnboarding()
            }
            #endif
        }
    }

    #if UI_TESTING
    private func startLauncherUITest() {
        precondition(Bundle.main.bundleIdentifier == "com.tinycast.app.uitesting")
        let count = min(5_000, max(1, Int(ProcessInfo.processInfo.environment["TINYCAST_UI_COUNT"] ?? "300") ?? 300))
        let names = ["Fixture Safari", "Fixture Terminal", "Fixture Chrome", "Fixture 浏览器", "Fixture Café"]
        let fixtures = (0..<count).map { index in
            CustomCommand(
                name: index < names.count ? names[index] : String(format: "Fixture Application %04d", index),
                command: ":", requiresConfirmation: true)
        }
        launcherRanking.resetAll()
        launcherInputMetrics.start()
        let mode = ProcessInfo.processInfo.environment["TINYCAST_UI_MODE"]
        settings.compactMode = mode == "compact"
        if mode == "clipboard" {
            for index in (0..<30).reversed() {
                clipboardStore.addText("Clipboard fixture \(index)", sourceBundleID: nil)
            }
        }
        settings.customCommandsEnabled = true
        customCommands.replace(with: fixtures)
        appIndex.setCustomCommands(fixtures)
        aiProvider.setEnabled(false)
        if ProcessInfo.processInfo.environment["TINYCAST_UI_TOOLS_PATH"] != nil {
            dynamicToolCoordinator.reload()
            paletteCoordinator.showSettings(tab: .dynamicTools)
            return
        }
        palette.prepare(mode: mode == "clipboard" ? .clipboard : .launcher)
        windowController.show()
    }
    #endif

    private func makePaletteContent() -> AnyView {
        AnyView(
            RootPaletteView()
                .environment(paletteCoordinator)
                .environment(launcherCoordinator)
                .environment(aiCommandCoordinator)
                .environment(calculatorCoordinator)
                .environment(clipboardCoordinator)
                .environment(uninstallCoordinator)
                .environment(settings)
                .environment(palette)
                .environment(appIndex)
                .environment(clipboardStore)
                .environment(favorites)
                .environment(visibility)
                .environment(calcHistory)
                .environment(currencyRates)
                .environment(runningApps)
                .environment(hotKeys)
                .environment(uninstall)
                .environment(aiCommands)
                .environment(aiProvider)
                .environment(aiCommandSession)
                #if UI_TESTING
                .environment(launcherInputMetrics)
                #endif
        )
    }

    private func makeSettingsContent(tab: SettingsTab) -> AnyView {
        AnyView(
            SettingsRootView(initialTab: tab)
                .environment(legacyCleanup)
                .environment(paletteCoordinator)
                .environment(launcherCoordinator)
                .environment(clipboardCoordinator)
                .environment(customCommandCoordinator)
                .environment(dynamicToolCoordinator)
                .environment(aiCommandCoordinator)
                .environment(backupCoordinator)
                .environment(settings)
                .environment(appIndex)
                .environment(visibility)
                .environment(customCommands)
                .environment(aiCommands)
                .environment(aiProvider)
                .environment(hotKeys)
                .environment(hyperKeyTap)
                .environment(clipboardStore)
                .environment(currencyRates)
                .environment(runningApps)
        )
    }

    private func makeOnboardingContent() -> AnyView {
        AnyView(
            OnboardingView()
                .environment(backupCoordinator)
                .environment(paletteCoordinator)
                .environment(settings)
                .environment(hotKeys)
        )
    }

    func prepareForTermination() {
        dynamicToolCoordinator.shutdown()
        #if !UI_TESTING
        hyperKeyTap.prepareForTermination()
        launcherRanking.flush()
        #endif
    }

    // MARK: - Feature switches

    private func observeFeatureSwitches() {
        track({
            _ = $0.windowManagementEnabled
            _ = $0.windowManagementShowInLauncher
        }, reproject: { $0.windowManagementCoordinator.applyPresence() })
        track({
            _ = $0.customCommandsEnabled
            _ = $0.customCommandsShowInLauncher
        }, reproject: { $0.customCommandCoordinator.applyCustomCommandsPresence() })
    }

    /// Fires synchronously on main before the write lands, so the task re-arms and re-reads.
    private func track(
        _ reads: @escaping @Sendable @MainActor (AppSettings) -> Void,
        reproject: @escaping @Sendable @MainActor (AppCore) -> Void
    ) {
        withObservationTracking {
            reads(settings)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.track(reads, reproject: reproject)
                reproject(self)
            }
        }
    }

}
