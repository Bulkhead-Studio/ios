// KnurlAppState — Scoped MainActor observable state coordinating HealthDeltaSyncEngine, WorkoutKit, and Webhooks.
// INVARIANT: All heavy HealthKit, NSFileCoordinator, and network work executes off-main inside actors;
// raw webhook secrets stay exclusively in KeychainStore and are never mirrored into UserDefaults.
// WHY: Keeps UI updates at 120Hz with zero secret leakage and deterministic background/unlock handoffs.

import Foundation
import Observation
import UIKit
import WorkoutKit
import BulkheadCore
import BulkheadHealth

@MainActor
@Observable
final class KnurlAppState {
    private static let webhookConfigDefaultsKey = "knurl.webhook.config.v1"

    // Engine Room telemetry
    var syncStatus: SyncStatusRecord = SyncStatusRecord()
    var recentWorkouts: [WorkoutDeltaRecord] = []
    var latestDailySummary: DailyHealthSummary?
    var isSyncing = false
    var syncFeedbackTick = 0
    var statusMessage: String?

    // Container & CloudKit diagnostics
    let containerURL: URL
    let isICloudContainer: Bool
    var cloudKitResult: CloudKitPushResult = CloudKitPushResult(state: .disabled, detail: "Checking iCloud...")
    var watchAuthState: WatchSchedulerAuthState = .notDetermined

    // Watch plans
    var inboxPlans: [PlannedWatchWorkout] = []
    var scheduledWatchPlans: [ScheduledWatchPlanSummary] = []

    // Webhook settings (non-secret fields only)
    var webhookEnabled = false
    var webhookURLText = ""
    var webhookAuthMode: WebhookAuthMode = .bearerAndHMAC
    var hasStoredWebhookSecret = false
    var pendingWebhookCount = 0
    var lastPingMessage: String?
    var lastPingSucceeded: Bool?
    var isPinging = false

    // Backing services
    private let containerStore: CoordinatedContainerFileStore
    private let anchorStore: FileAnchorStore
    private let keychain: SecurityKeychainStore
    private let webhookDispatcher: WebhookDispatcher
    private let watchScheduler: LiveWorkoutKitScheduler
    private let inboxProcessor: WorkoutInboxProcessor
    private let cloudKitCoordinator: LiveCloudKitPushCoordinator
    private let syncEngine: HealthDeltaSyncEngine

    private var didBootstrap = false

    init() {
        let bundleID = Bundle.main.bundleIdentifier ?? "studio.bulkhead.dev.knurl"
        let ubiquityID = "iCloud.\(bundleID)"
        let resolved = CoordinatedContainerFileStore.resolveDefaultContainerURL(
            ubiquityContainerIdentifier: ubiquityID
        )
        self.containerURL = resolved.url
        self.isICloudContainer = resolved.isICloudBacked
        self.containerStore = CoordinatedContainerFileStore(rootURL: resolved.url)

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let localDir = appSupport.appendingPathComponent("KnurlLocalState", isDirectory: true)
        self.anchorStore = FileAnchorStore(directoryURL: localDir.appendingPathComponent("anchors", isDirectory: true))
        self.keychain = SecurityKeychainStore(service: bundleID)

        let savedConfig = Self.loadWebhookConfiguration()
        self.webhookEnabled = savedConfig.isEnabled
        self.webhookURLText = savedConfig.endpointURL?.absoluteString ?? ""
        self.webhookAuthMode = savedConfig.authMode
        self.hasStoredWebhookSecret = keychain.hasValue(forAccount: WebhookConfiguration.secretKeychainAccount)

        self.webhookDispatcher = WebhookDispatcher(
            configuration: savedConfig,
            keychain: keychain,
            transport: URLSessionWebhookTransport(backgroundIdentifier: "\(bundleID).webhook.bg"),
            queueFileURL: localDir.appendingPathComponent("webhook-queue.json")
        )
        self.watchScheduler = LiveWorkoutKitScheduler()
        self.inboxProcessor = WorkoutInboxProcessor(store: containerStore, scheduler: watchScheduler)
        self.cloudKitCoordinator = LiveCloudKitPushCoordinator(containerIdentifier: ubiquityID)
        self.syncEngine = HealthDeltaSyncEngine(
            dataSource: LiveHealthKitDataSource(),
            containerStore: containerStore,
            anchorStore: anchorStore,
            webhookDispatcher: webhookDispatcher,
            inboxProcessor: inboxProcessor,
            deviceName: UIDevice.current.name
        )
    }

    func bootstrap() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        await refreshLocalSnapshot()
        watchAuthState = await watchScheduler.authorizationState()
        cloudKitResult = await cloudKitCoordinator.ensurePrivateSubscription()
        await syncEngine.setCloudKitSubscriptionActive(cloudKitResult.state == .active)
        scheduledWatchPlans = await watchScheduler.scheduledPlans()
        pendingWebhookCount = await webhookDispatcher.pendingDeliveries().count
    }

    func onBecomeActive() async {
        await refreshLocalSnapshot()
        if let outcome = await syncEngine.retryIfNeededOnUnlock() {
            syncStatus = outcome.status
            await refreshLocalSnapshot()
        } else {
            _ = try? await inboxProcessor.processInbox()
            await refreshLocalSnapshot()
        }
        scheduledWatchPlans = await watchScheduler.scheduledPlans()
        pendingWebhookCount = await webhookDispatcher.pendingDeliveries().count
    }

    func onProtectedDataAvailable() async {
        guard let outcome = await syncEngine.retryIfNeededOnUnlock() else { return }
        syncStatus = outcome.status
        await refreshLocalSnapshot()
    }

    func performBackgroundRefresh() async {
        _ = await syncEngine.syncNow(dailyLookbackDays: 3, preferBackgroundWebhook: true)
        await refreshLocalSnapshot()
    }

    func handleRemoteNotification(userInfo: [AnyHashable: Any]) async -> Bool {
        guard cloudKitCoordinator.isKnurlPlanNotification(userInfo: userInfo) else {
            return false
        }
        _ = try? await inboxProcessor.processInbox()
        await refreshLocalSnapshot()
        scheduledWatchPlans = await watchScheduler.scheduledPlans()
        return true
    }

    // MARK: - User Actions

    func authorizeHealthKit() async {
        do {
            let enabled = try await syncEngine.requestAuthorizationAndStartObservers()
            statusMessage = enabled ? "HealthKit background delivery active" : "HealthKit authorized"
            await syncNow()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func syncNow() async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        let outcome = await syncEngine.syncNow(dailyLookbackDays: 7, preferBackgroundWebhook: false)
        syncStatus = outcome.status
        syncFeedbackTick += 1
        if outcome.deferredUntilUnlock {
            statusMessage = "iPhone locked — queued retry on unlock"
        } else if let err = outcome.status.lastError {
            statusMessage = err
        } else {
            statusMessage = "Synced \(outcome.syncedWorkouts.count) new workouts"
        }
        await refreshLocalSnapshot()
        scheduledWatchPlans = await watchScheduler.scheduledPlans()
        pendingWebhookCount = await webhookDispatcher.pendingDeliveries().count
    }

    func authorizeWorkoutKit() async {
        watchAuthState = await watchScheduler.requestAuthorization()
        scheduledWatchPlans = await watchScheduler.scheduledPlans()
    }

    func schedulePlan(_ plan: PlannedWatchWorkout) async {
        do {
            if watchAuthState != .authorized {
                watchAuthState = await watchScheduler.requestAuthorization()
            }
            _ = try await watchScheduler.schedule(plan)
            try containerStore.savePlannedWorkout(plan.withStatus(.scheduled))
            syncFeedbackTick += 1
            statusMessage = "Scheduled '\(plan.displayName)' on Watch"
            await refreshLocalSnapshot()
            scheduledWatchPlans = await watchScheduler.scheduledPlans()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func cancelPlan(_ plan: PlannedWatchWorkout) async {
        do {
            try await watchScheduler.remove(plan)
            try containerStore.deletePlannedWorkout(id: plan.id)
            syncFeedbackTick += 1
            statusMessage = "Removed '\(plan.displayName)'"
            await refreshLocalSnapshot()
            scheduledWatchPlans = await watchScheduler.scheduledPlans()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func addSampleIntervalPlan() async {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date().addingTimeInterval(86400)
        let sample = PlannedWatchWorkout(
            kind: .custom,
            activityType: "running",
            isIndoor: false,
            displayName: "6x400m Track Repeats",
            scheduledFor: tomorrow,
            warmup: PlannedWorkoutStep(displayName: "Easy Warmup", goalKind: .timeSeconds, goalValue: 600, alertKind: .heartRateZone, alertMin: 2),
            blocks: [
                PlannedIntervalBlock(
                    iterations: 6,
                    work: PlannedWorkoutStep(
                        displayName: "400m Fast",
                        goalKind: .distanceMeters,
                        goalValue: 400,
                        alertKind: .paceRangeSecondsPerKm,
                        alertMin: 225,
                        alertMax: 245
                    ),
                    recovery: PlannedWorkoutStep(
                        displayName: "Jog Recovery",
                        goalKind: .timeSeconds,
                        goalValue: 90
                    )
                )
            ],
            cooldown: PlannedWorkoutStep(displayName: "Cooldown", goalKind: .timeSeconds, goalValue: 300),
            notes: "Created from Knurl quick template",
            status: .pending,
            createdAt: Date(),
            updatedAt: Date()
        )
        do {
            try containerStore.savePlannedWorkout(sample)
            await refreshLocalSnapshot()
            statusMessage = "Added sample plan to inbox"
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func buildWorkoutPlan(for planned: PlannedWatchWorkout) -> WorkoutPlan? {
        try? WorkoutPlanBuilder.buildWorkoutPlan(from: planned)
    }

    // MARK: - Webhook Settings

    func saveWebhookSettings() async {
        let trimmed = webhookURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedURL = trimmed.isEmpty ? nil : URL(string: trimmed)
        let config = WebhookConfiguration(
            endpointURL: parsedURL,
            isEnabled: webhookEnabled,
            authMode: webhookAuthMode
        )
        Self.persistWebhookConfiguration(config)
        await webhookDispatcher.updateConfiguration(config)
        statusMessage = "Webhook settings saved"
    }

    func saveWebhookSecret(_ rawSecret: String) async {
        do {
            try await webhookDispatcher.setSecret(rawSecret)
            hasStoredWebhookSecret = await webhookDispatcher.hasSecret()
            statusMessage = hasStoredWebhookSecret ? "Secret stored in Keychain" : "Secret cleared"
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func clearWebhookSecret() async {
        do {
            try await webhookDispatcher.clearSecret()
            hasStoredWebhookSecret = false
            statusMessage = "Keychain secret removed"
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func sendWebhookPing() async {
        isPinging = true
        defer { isPinging = false }
        await saveWebhookSettings()
        do {
            let receipt = try await webhookDispatcher.sendPing()
            lastPingSucceeded = receipt.accepted
            lastPingMessage = "HTTP \(receipt.statusCode) · \(receipt.latencyMs) ms"
            syncFeedbackTick += 1
        } catch {
            lastPingSucceeded = false
            lastPingMessage = error.localizedDescription
        }
    }

    func flushWebhookQueue() async {
        let sent = await webhookDispatcher.flushQueue()
        pendingWebhookCount = await webhookDispatcher.pendingDeliveries().count
        statusMessage = sent > 0 ? "Flushed \(sent) queued deliveries" : "No due deliveries sent"
    }

    // MARK: - Private Helpers

    private func refreshLocalSnapshot() async {
        let store = containerStore
        let snapshot = await Task.detached(priority: .userInitiated) {
            let status = (try? store.loadSyncStatus()) ?? SyncStatusRecord()
            let workouts = (try? store.loadWorkouts(since: nil, activityType: nil, limit: 25)) ?? []
            let dailies = (try? store.loadDailySummaries(days: 1, exactDay: nil)) ?? []
            let plans = (try? store.loadPlannedWorkouts(status: nil)) ?? []
            return (status, workouts, dailies.first, plans)
        }.value

        syncStatus = snapshot.0
        recentWorkouts = snapshot.1
        latestDailySummary = snapshot.2
        inboxPlans = snapshot.3
    }

    private static func loadWebhookConfiguration() -> WebhookConfiguration {
        guard let data = UserDefaults.standard.data(forKey: webhookConfigDefaultsKey),
              let decoded = try? BulkheadHealthCodec.makeDecoder().decode(WebhookConfiguration.self, from: data) else {
            return WebhookConfiguration()
        }
        return decoded
    }

    private static func persistWebhookConfiguration(_ config: WebhookConfiguration) {
        if let data = try? BulkheadHealthCodec.makeEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: webhookConfigDefaultsKey)
        }
    }
}
