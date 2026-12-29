import AppKit
import CodexMeterCore
import Combine
import Network

enum MeterConnectionStatus: Equatable {
    case loading
    case connected
    case stale(String?)
    case codexNotFound
    case notLoggedIn
    case incompatible(String)
    case error(String)

    var title: String {
        switch self {
        case .loading:
            return MeterLocalization.text("status.connecting", fallback: "正在连接")
        case .connected:
            return MeterLocalization.text("status.connected", fallback: "已连接")
        case .stale:
            return MeterLocalization.text("status.stale", fallback: "数据可能已过期")
        case .codexNotFound:
            return MeterLocalization.text("status.codex_not_found", fallback: "未找到 Codex")
        case .notLoggedIn:
            return MeterLocalization.text("status.not_logged_in", fallback: "Codex 尚未登录")
        case .incompatible:
            return MeterLocalization.text("status.incompatible", fallback: "CLI 版本不兼容")
        case .error:
            return MeterLocalization.text("status.error", fallback: "连接失败")
        }
    }
}

@MainActor
final class MeterViewModel: ObservableObject {
    @Published private(set) var snapshot: RateLimitSnapshot?
    @Published private(set) var creditCache = ResetCreditCache()
    @Published private(set) var isRefreshing = false
    @Published private(set) var status: MeterConnectionStatus = .loading
    @Published private(set) var now = Date()
    @Published private(set) var isTaskRunning = false

    private let client = CodexAppServerClient()
    private let activityMonitor = TaskActivityMonitor()
    private let pathMonitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "io.github.ccssyy888.CodexUsageMeter.network")
    private var tickTimer: Timer?
    private var refreshPolicy = QuotaRefreshPolicy()
    private var panelVisible = false
    private var wakeObserver: NSObjectProtocol?
    private var stopped = true
    private let demoMode: Bool
    private let demoActivity: Bool
    private var demoStartedAt = Date()

    init(demoMode: Bool = false, demoActivity: Bool = false) {
        self.demoMode = demoMode
        self.demoActivity = demoMode && demoActivity
        bindClient()
    }

    var remainingPercent: Int? {
        snapshot?.displayWindows.first?.remainingPercent
    }

    var manualRefreshState: QuotaRefreshPolicy.ManualState {
        if demoMode { return .ready }
        if isRefreshing || status == .loading || client.isReading || (client.isRunning && !client.isReady) {
            return .refreshing
        }
        return refreshPolicy.manualState(at: now)
    }

    func start() {
        guard stopped else { return }
        stopped = false
        installTimers()
        if demoMode {
            demoStartedAt = Date()
            loadDemoData()
            return
        }
        startActivityMonitor()
        installWakeObserver()
        startNetworkMonitor()
        connect()
    }

    func stop() {
        stopped = true
        activityMonitor.stop()
        isTaskRunning = false
        tickTimer?.invalidate()
        tickTimer = nil
        pathMonitor.cancel()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        wakeObserver = nil
        client.stop()
        refreshPolicy = QuotaRefreshPolicy()
        isRefreshing = false
    }

    func refresh() {
        guard !stopped else { return }
        if demoMode {
            loadDemoData()
            return
        }
        refreshIfNeeded(.manual)
    }

    func setPanelVisible(_ visible: Bool) {
        panelVisible = visible
        if visible { refreshIfNeeded(.openPanel) }
    }

    private func refreshIfNeeded(_ trigger: QuotaRefreshPolicy.Trigger = .timer) {
        guard !stopped, !demoMode else { return }
        let date = Date()
        guard !client.isReading else { return }
        if !client.isReady {
            guard !client.isRunning, date >= (refreshPolicy.retryAt ?? .distantPast),
                  status != .codexNotFound || trigger != .timer else { return }
            connect()
            return
        }
        guard let read = refreshPolicy.begin(
            at: date, active: isTaskRunning, panelVisible: panelVisible,
            needsDetails: creditCache.needsDetails, trigger: trigger,
            resetDates: snapshot?.displayWindows.compactMap(\.resetsAt) ?? []
        ) else { return }
        isRefreshing = true
        client.requestRateLimits(read)
    }

    private func clearAccount() {
        snapshot = nil
        creditCache = ResetCreditCache()
        refreshPolicy = QuotaRefreshPolicy()
        isRefreshing = false
        status = .loading
    }

    private func recordFailure(_ error: Error) {
        let serverError = error as? CodexAppServerError
        if serverError?.requiresConnectionRestart == true {
            client.stop()
        }
        isRefreshing = false
        handle(error: error)
        if status == .notLoggedIn {
            // A long-lived CLI can keep an expired login after the account changes.
            // Allow one fresh connection on the next tick. Without a previous
            // snapshot, further failures follow the normal retry schedule.
            if case .protocolError? = serverError, snapshot != nil {
                clearAccount()
                return
            }
            snapshot = nil
            creditCache = ResetCreditCache()
        }
        now = Date()
        refreshPolicy.failed(at: now, throttled: serverError?.isThrottled == true)
    }

    func chooseCodexExecutable() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = MeterLocalization.text("picker.title", fallback: "选择 Codex 可执行文件")
        panel.message = MeterLocalization.text(
            "picker.message",
            fallback: "请选择 codex 命令文件。常见位置是 ~/.local/bin/codex。"
        )
        panel.prompt = MeterLocalization.text("picker.choose", fallback: "选择")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard FileManager.default.isExecutableFile(atPath: url.path) else {
            status = .error(
                MeterLocalization.text(
                    "picker.not_executable",
                    fallback: "所选文件不可执行。"
                )
            )
            return
        }
        UserDefaults.standard.set(url.path, forKey: DefaultsKey.codexPath)
        startActivityMonitor()
        client.stop()
        clearAccount()
        connect()
    }

    private func bindClient() {
        client.onReady = { [weak self] in self?.refreshIfNeeded() }
        client.onAccountChanged = { [weak self] in
            self?.clearAccount()
            self?.refreshIfNeeded()
        }
        client.onSnapshot = { [weak self] snapshot, resetCredits, accountID in
            guard let self else { return }
            self.now = snapshot.fetchedAt
            self.snapshot = snapshot
            self.creditCache.update(resetCredits, accountID: accountID, at: snapshot.fetchedAt)
            self.refreshPolicy.succeeded(at: snapshot.fetchedAt, needsDetails: self.creditCache.needsDetails)
            self.isRefreshing = false
            self.status = .connected
        }
        client.onSparseUpdate = { [weak self] update in
            guard let self else { return }
            if let snapshot = self.snapshot {
                self.snapshot = snapshot.merging(update)
            } else if update.hasQuotaWindowUpdate {
                self.snapshot = update
            }
            if update.hasQuotaWindowUpdate {
                self.status = .connected
            }
        }
        client.onFailure = { [weak self] error in
            self?.recordFailure(error)
        }
    }

    private func connect() {
        guard !stopped else { return }

        let persistedPath = UserDefaults.standard.string(forKey: DefaultsKey.codexPath)
        guard let executableURL = CodexPathResolver.resolve(persistedPath: persistedPath) else {
            status = .codexNotFound
            return
        }

        if snapshot == nil {
            status = .loading
        }
        do {
            try client.start(
                executableURL: executableURL,
                clientVersion: Bundle.main.object(
                    forInfoDictionaryKey: "CFBundleShortVersionString"
                ) as? String ?? "development"
            )
        } catch {
            recordFailure(error)
        }
    }

    private func handle(error: Error) {
        let message = DiagnosticSummary.redacted(error.localizedDescription)
        let normalized = message.lowercased()
        if error is RateLimitsParsingError {
            status = .incompatible(message)
        } else if (error as? CodexAppServerError)?.isAuthenticationFailure == true {
            status = .notLoggedIn
        } else if normalized.contains("method not found") {
            status = .incompatible(message)
        } else if snapshot != nil {
            status = .stale(message)
        } else {
            status = .error(message)
        }
    }

    private func installTimers() {
        let tickTimer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.now = Date()
                if self.demoActivity {
                    self.isTaskRunning = self.now.timeIntervalSince(self.demoStartedAt)
                        .truncatingRemainder(dividingBy: 8) < 5
                }
                if self.demoMode { return }
                self.creditCache.expire(at: self.now)
                self.refreshIfNeeded()
                if self.status == .connected,
                   let fetchedAt = self.snapshot?.fetchedAt,
                   self.now.timeIntervalSince(fetchedAt) > QuotaRefreshPolicy.interval(active: self.isTaskRunning) + 30 {
                    self.status = .stale(nil)
                }
            }
        }
        RunLoop.main.add(tickTimer, forMode: .common)
        self.tickTimer = tickTimer
    }

    private func installWakeObserver() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshIfNeeded(.resume)
            }
        }
    }

    private func startActivityMonitor() {
        let executable = CodexPathResolver.resolve(
            persistedPath: UserDefaults.standard.string(forKey: DefaultsKey.codexPath)
        )
        activityMonitor.start(executableURL: executable) { [weak self] running, ended in
            guard let self, !self.stopped else { return }
            if ended {
                self.refreshPolicy.taskEnded(at: Date())
            }
            self.isTaskRunning = running
        }
    }

    private func startNetworkMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in
                self?.refreshIfNeeded(.resume)
            }
        }
        pathMonitor.start(queue: monitorQueue)
    }

    private func loadDemoData() {
        let reference = Date()
        now = reference
        snapshot = RateLimitSnapshot(
            limitID: "codex",
            primary: RateLimitWindow(
                usedPercent: 28,
                windowDurationMins: 300,
                resetsAt: reference.addingTimeInterval(2 * 3_600 + 14 * 60)
            ),
            secondary: RateLimitWindow(
                usedPercent: 58,
                windowDurationMins: 10_080,
                resetsAt: reference.addingTimeInterval(3 * 86_400 + 8 * 3_600)
            ),
            credits: nil,
            planType: "plus",
            reachedType: nil,
            fetchedAt: reference.addingTimeInterval(-4)
        )
        let resetCredits = ResetCreditsSnapshot(
            availableCount: 3,
            credits: [
                ResetCredit(
                    id: "demo-1",
                    title: "Full reset",
                    description: nil,
                    expiresAt: reference.addingTimeInterval(5 * 86_400)
                ),
                ResetCredit(
                    id: "demo-2",
                    title: "Full reset",
                    description: nil,
                    expiresAt: reference.addingTimeInterval(12 * 86_400)
                ),
                ResetCredit(
                    id: "demo-3",
                    title: "Full reset",
                    description: nil,
                    expiresAt: reference.addingTimeInterval(28 * 86_400)
                ),
            ]
        )
        creditCache.update(resetCredits, accountID: "demo", at: reference)
        status = .connected
    }
}

enum DefaultsKey {
    static let codexPath = "codexExecutablePath"
}
