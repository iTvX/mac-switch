import AppKit
import Sparkle

final class SoftwareUpdateManager: NSObject, ObservableObject, SPUUpdaterDelegate, @MainActor SPUStandardUserDriverDelegate {
    static let shared = SoftwareUpdateManager()

    @Published private(set) var isAvailable: Bool
    @Published private(set) var canCheckForUpdates: Bool
    @Published private(set) var lastUpdateCheckDate: Date?
    /// The newer version the menu offers, or nil when there is none.
    @Published private(set) var availableVersion: String?
    @Published var automaticallyChecksForUpdates: Bool {
        didSet {
            guard oldValue != automaticallyChecksForUpdates else { return }
            updaterController?.updater.automaticallyChecksForUpdates = automaticallyChecksForUpdates
            if !automaticallyChecksForUpdates {
                retry.reset()
            }
            refresh()
        }
    }
    @Published var automaticallyDownloadsUpdates: Bool {
        didSet {
            guard oldValue != automaticallyDownloadsUpdates else { return }
            updaterController?.updater.automaticallyDownloadsUpdates = automaticallyDownloadsUpdates
            refresh()
        }
    }

    private var updaterController: SPUStandardUpdaterController?
    private var updaterObservations: [NSKeyValueObservation] = []
    private lazy var retry = UpdateCheckRetry { [weak self] in self?.startBackgroundCheck() ?? true }
    /// Whether the running check has read the feed. What fails after that is not a failed check.
    private var hasReadFeed = false

    private override init() {
        let bundleHasUpdateFeed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil
        let runningFromAppBundle = Bundle.main.bundleURL.pathExtension == "app"
        isAvailable = bundleHasUpdateFeed && runningFromAppBundle
        canCheckForUpdates = false
        lastUpdateCheckDate = nil
        automaticallyChecksForUpdates = false
        automaticallyDownloadsUpdates = false

        super.init()

        // The Beta channel was removed in 1.1.29; every build now follows the one release feed.
        UserDefaults.standard.removeObject(forKey: "softwareUpdate.channel")

        guard isAvailable else { return }

        let controller = SPUStandardUpdaterController(
            startingUpdater: false,
            updaterDelegate: self,
            userDriverDelegate: self
        )
        updaterController = controller
        observe(updater: controller.updater)
        refresh()
    }

    func start() {
        guard let updaterController else { return }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            center.addObserver(self, selector: #selector(macDidWake), name: name, object: nil)
        }
        updaterController.startUpdater()
        refresh()
    }

    @objc private func macDidWake() {
        retry.macDidWake()
    }

    private func startBackgroundCheck() -> Bool {
        guard let updater = updaterController?.updater, updater.automaticallyChecksForUpdates else {
            retry.reset()
            return true
        }
        guard !updater.sessionInProgress else { return false }
        updater.checkForUpdatesInBackground()
        return true
    }

    func checkForUpdates() {
        guard let updaterController else { return }
        refresh()
        updaterController.checkForUpdates(nil)
        refresh()
    }

    func refresh() {
        guard let updater = updaterController?.updater else {
            canCheckForUpdates = false
            lastUpdateCheckDate = nil
            return
        }

        canCheckForUpdates = updater.canCheckForUpdates
        lastUpdateCheckDate = updater.lastUpdateCheckDate
        automaticallyChecksForUpdates = updater.automaticallyChecksForUpdates
        automaticallyDownloadsUpdates = updater.automaticallyDownloadsUpdates
    }

    func updater(
        _ updater: SPUUpdater,
        didFinishUpdateCycleFor updateCheck: SPUUpdateCheck,
        error: Error?
    ) {
        if !hasReadFeed {
            retry.checkFinished(updateCheck, error: error)
        }
        hasReadFeed = false
        refresh()
    }

    func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
        hasReadFeed = true
        retry.reset()
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        availableVersion = item.displayVersionString
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        availableVersion = nil
    }

    func updater(
        _ updater: SPUUpdater,
        userDidMake choice: SPUUserUpdateChoice,
        forUpdate updateItem: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        // "Remind Me Later" keeps the menu entry; only skipping the version removes it.
        if choice == .skip {
            availableVersion = nil
        }
    }

    /// Sparkle opens the window of an automatic check behind other apps. The menu entry is the
    /// reminder that is still there when the window was missed or closed.
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        refresh()
    }

    private func observe(updater: SPUUpdater) {
        updaterObservations = [
            updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.refresh() }
            },
            updater.observe(\.automaticallyChecksForUpdates, options: [.initial, .new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.refresh() }
            },
            updater.observe(\.automaticallyDownloadsUpdates, options: [.initial, .new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.refresh() }
            }
        ]
    }
}
