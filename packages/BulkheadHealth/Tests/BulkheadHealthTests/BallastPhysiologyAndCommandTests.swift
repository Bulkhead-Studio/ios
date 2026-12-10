import Foundation
import Testing
import BulkheadCore
@testable import BulkheadHealth
#if canImport(HealthKit)
import HealthKit
#endif

// MARK: - Test Doubles

private final class RecordingDietaryWriter: DietaryHealthKitWriting, @unchecked Sendable {
    private let lock = NSLock()
    private var written: [PlannedDietaryEntry] = []

    func saveDietaryEntry(_ entry: PlannedDietaryEntry) async throws {
        lock.withLock { written.append(entry) }
    }

    func savedEntries() -> [PlannedDietaryEntry] {
        lock.withLock { written }
    }
}

#if canImport(HealthKit) && canImport(WorkoutKit)
private final class LookbackSpyHealthDataSource: HealthKitDataSource, @unchecked Sendable {
    private let lock = NSLock()
    private var recordedDays: [Int] = []

    func isHealthDataAvailable() -> Bool { true }
    func requestReadAuthorization() async throws {}
    func enableBackgroundObservers(onChange: @escaping @Sendable () -> Void) async throws -> Bool { true }
    func fetchWorkoutDeltas(anchorData: Data?) async throws -> WorkoutDeltaBatch {
        WorkoutDeltaBatch(workouts: [], nextAnchorData: anchorData)
    }
    func fetchDailySummaries(days: Int, referenceDate: Date) async throws -> [DailyHealthSummary] {
        lock.withLock { recordedDays.append(days) }
        return []
    }
    func requestedLookbacks() -> [Int] {
        lock.withLock { recordedDays }
    }
}
#endif

// MARK: - Sleep Deduplication & Nocturnal HRV RMSSD Tests

@Test func multiSourceSleepDeduplicatorNeverDoubleCountsOverlapsAndPrefersDetailedStages() throws {
    let utc = TimeZone(secondsFromGMT: 0)!
    let bed = try #require(BulkheadHealthCodec.date(fromDayString: "2026-12-08", timeZone: utc))
        .addingTimeInterval(23 * 3600) // 2026-12-08 23:00 UTC -> wake day 2026-12-09

    // Apple Watch writes 7.0h detailed stages; Oura simultaneously writes 7.0h overlapping asleepUnspecified + different deep/rem.
    let intervals: [RawSleepInterval] = [
        // Overlapping inBed from two devices (23:00 -> 06:30 = 7.5h total, NOT 15h)
        RawSleepInterval(start: bed, end: bed.addingTimeInterval(7.5 * 3600), stage: .inBed, sourceName: "Apple Watch", sourceBundleID: "com.apple.health.watch"),
        RawSleepInterval(start: bed, end: bed.addingTimeInterval(7.5 * 3600), stage: .inBed, sourceName: "Oura", sourceBundleID: "com.ouraring.oura"),
        // Apple Watch detailed stages: 2h deep, 2h REM, 3h core, 0.5h awake = 7.0h asleep
        RawSleepInterval(start: bed, end: bed.addingTimeInterval(2 * 3600), stage: .asleepDeep, sourceName: "Apple Watch", sourceBundleID: "com.apple.health.watch"),
        RawSleepInterval(start: bed.addingTimeInterval(2 * 3600), end: bed.addingTimeInterval(5 * 3600), stage: .asleepCore, sourceName: "Apple Watch", sourceBundleID: "com.apple.health.watch"),
        RawSleepInterval(start: bed.addingTimeInterval(5 * 3600), end: bed.addingTimeInterval(5.5 * 3600), stage: .awake, sourceName: "Apple Watch", sourceBundleID: "com.apple.health.watch"),
        RawSleepInterval(start: bed.addingTimeInterval(5.5 * 3600), end: bed.addingTimeInterval(7.5 * 3600), stage: .asleepREM, sourceName: "Apple Watch", sourceBundleID: "com.apple.health.watch"),
        // Overlapping coarse unspecified sleep from a second tracker across entire 7.5h
        RawSleepInterval(start: bed, end: bed.addingTimeInterval(7.5 * 3600), stage: .asleepUnspecified, sourceName: "Eight Sleep", sourceBundleID: "com.eightsleep.app")
    ]

    let byDay = SleepIntervalDeduplicator.aggregateByWakeDay(intervals, timeZone: utc)
    let summary = try #require(byDay["2026-12-09"])
    #expect(summary.totalHours == 7.0)
    #expect(summary.deepHours == 2.0)
    #expect(summary.coreHours == 3.0)
    #expect(summary.remHours == 2.0)
    #expect(summary.awakeHours == 0.5)
    #expect(summary.inBedHours == 7.5)
    #expect(summary.sourceCount == 3)
    #expect(summary.bedtime == bed)
    #expect(summary.wakeTime == bed.addingTimeInterval(7.5 * 3600))
    #expect(summary.efficiencyPercent == 93.3)
}

@Test func nocturnalHRVCalculatorComputesExactRMSSDAndRejectsGapsAndEctopicSpikes() {
    // Alternating RR intervals: 1.00s, 1.05s, 1.00s, 1.05s ... -> every adjacent |ΔRR| = 50 ms -> exact RMSSD = 50.0 ms.
    var beats: [HeartbeatMark] = []
    var t: TimeInterval = 0
    beats.append(HeartbeatMark(timeIntervalSinceStart: t))
    let rrs: [Double] = [1.00, 1.05, 1.00, 1.05, 1.00, 1.05, 1.00, 1.05, 1.00, 1.05]
    for rr in rrs {
        t += rr
        beats.append(HeartbeatMark(timeIntervalSinceStart: t))
    }
    let cleanRMSSD = NocturnalHRVCalculator.computeRMSSD(beats: beats)
    #expect(cleanRMSSD == 50.0)

    // Inject an ectopic spike (+45% jump) and a gapped beat; RMSSD must remain cleanly ~50 ms, not explode.
    t += 1.50
    beats.append(HeartbeatMark(timeIntervalSinceStart: t, precededByGap: false))
    t += 1.00
    beats.append(HeartbeatMark(timeIntervalSinceStart: t, precededByGap: true))
    let filteredRMSSD = NocturnalHRVCalculator.computeRMSSD(beats: beats)
    #expect(filteredRMSSD == 50.0)

    // Sleep-window selection prefers sleep RMSSD and keeps sleep SDNN separate from daytime SDNN.
    let utc = TimeZone(secondsFromGMT: 0)!
    let dayStart = BulkheadHealthCodec.date(fromDayString: "2026-12-09", timeZone: utc)!
    let sleepWindow = (bedtime: dayStart.addingTimeInterval(-3600), wakeTime: dayStart.addingTimeInterval(7 * 3600))
    let selection = NocturnalHRVCalculator.selectNocturnalHRV(
        dayStart: dayStart,
        sleepWindow: sleepWindow,
        sleepSeriesRMSSDs: [58.0, 62.0, 60.0],
        sdnnSamples: [
            TimedHRVReading(date: dayStart.addingTimeInterval(2 * 3600), valueMs: 74.0),
            TimedHRVReading(date: dayStart.addingTimeInterval(15 * 3600), valueMs: 28.0) // daytime stress dip ignored
        ],
        timeZone: utc
    )
    #expect(selection.rmssdMs == 60.0)
    #expect(selection.sdnnMs == 74.0)
    #expect(selection.context == "sleep_rmssd")
}

@Test func circularMidnightBedtimeMathHandlesEveningToAfterMidnightWrap() throws {
    let utc = TimeZone(secondsFromGMT: 0)!
    let base = try #require(BulkheadHealthCodec.date(fromDayString: "2026-12-09", timeZone: utc))
    let evening2340 = base.addingTimeInterval(-20 * 60) // 23:40 -> -20 min
    let early0010 = base.addingTimeInterval(10 * 60)    // 00:10 -> +10 min
    let delta = abs(
        BallastPhysiologyEngine.signedMinutesFromMidnight(evening2340, timeZone: utc)
            - BallastPhysiologyEngine.signedMinutesFromMidnight(early0010, timeZone: utc)
    )
    #expect(delta == 30.0)
}

// MARK: - 60-Day Initial Backfill Seam Test

#if canImport(HealthKit) && canImport(WorkoutKit)
@Test func syncEngineTriggers60DayBackfillWhenHistoryThinThenSwitchesToIncremental() async throws {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("ballast-backfill-test-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let store = CoordinatedContainerFileStore(rootURL: tempDir)
    let spy = LookbackSpyHealthDataSource()
    let engine = HealthDeltaSyncEngine(
        dataSource: spy,
        containerStore: store,
        anchorStore: InMemoryAnchorStore()
    )

    // 1. Empty container (< 30 days) on foreground sync -> requests 60-day initial backfill.
    _ = await engine.syncNow(dailyLookbackDays: nil, preferBackgroundWebhook: false)
    #expect(spy.requestedLookbacks() == [60])

    // 2. Background wake always stays lightweight (3 days) even on thin history.
    _ = await engine.syncNow(dailyLookbackDays: nil, preferBackgroundWebhook: true)
    #expect(spy.requestedLookbacks() == [60, 3])

    // 3. Populate 35 days -> foreground sync switches to incremental 7-day window.
    let utc = TimeZone(secondsFromGMT: 0)!
    let start = BulkheadHealthCodec.date(fromDayString: "2026-11-01", timeZone: utc)!
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = utc
    for i in 0..<35 {
        let d = cal.date(byAdding: .day, value: i, to: start)!
        try store.saveDailySummary(DailyHealthSummary(day: BulkheadHealthCodec.dayString(from: d, timeZone: utc)))
    }
    _ = await engine.syncNow(dailyLookbackDays: nil, preferBackgroundWebhook: false)
    #expect(spy.requestedLookbacks() == [60, 3, 7])
}
#endif

// MARK: - Recovery, Cycle-Aware Health Monitor, Strain, Energy Bank, Healthspan & Journal Tests

private func buildBaselineHistory(
    days: Int,
    endingDay: String = "2026-12-09",
    timeZone: TimeZone = TimeZone(secondsFromGMT: 0)!
) -> [DailyHealthSummary] {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let endDate = BulkheadHealthCodec.date(fromDayString: endingDay, timeZone: timeZone)!
    var list: [DailyHealthSummary] = []

    for offset in stride(from: days - 1, through: 0, by: -1) {
        let date = cal.date(byAdding: .day, value: -offset, to: endDate)!
        let dayStr = BulkheadHealthCodec.dayString(from: date, timeZone: timeZone)
        let bed = date.addingTimeInterval(-30 * 60) // 23:30
        let wake = bed.addingTimeInterval(7.6 * 3600)
        list.append(DailyHealthSummary(
            day: dayStr,
            updatedAt: wake,
            sleep: SleepSummary(
                totalHours: 7.4,
                deepHours: 1.5,
                remHours: 1.6,
                coreHours: 4.3,
                awakeHours: 0.2,
                inBedHours: 7.6,
                bedtime: bed,
                wakeTime: wake,
                efficiencyPercent: 97.4,
                sourceCount: 1
            ),
            recovery: RecoverySummary(
                hrvSDNNMs: 62.0 + Double((offset % 3) - 1) * 3.0,
                hrvRMSSDMs: 56.0 + Double((offset % 3) - 1) * 3.0,
                hrvSampleContext: "sleep_rmssd",
                restingHeartRateBPM: 52.0 + Double(offset % 2),
                vo2Max: 49.0,
                respiratoryRateBPM: 14.0,
                oxygenSaturationPercent: 98.0,
                wristTemperatureCelsius: 36.40,
                daytimeAverageHeartRateBPM: 72.0
            ),
            activity: DailyActivitySummary(
                steps: 9500,
                activeEnergyKcal: 620,
                exerciseMinutes: 45
            ),
            bodyComposition: BodyCompositionSummary(weightKg: 75.5, bodyFatPercent: 15.0, sourceName: "Tare"),
            nutrition: NutritionSummary(energyKcal: 2300, proteinGrams: 170)
        ))
    }
    return list
}

@Test func recoveryHealthMonitorRespectsCyclePhaseAndFlagsRealMultiVitalAlerts() throws {
    let utc = TimeZone(secondsFromGMT: 0)!
    let engine = BallastPhysiologyEngine(sleepGoalHours: 7.5, maxHeartRateBPM: 190, timeZone: utc)
    var history = buildBaselineHistory(days: 35, endingDay: "2026-12-09", timeZone: utc)

    // 1. Peak green day: higher nocturnal RMSSD, lower RHR, solid sleep.
    let todayBase = history.removeLast()
    let peakDay = DailyHealthSummary(
        day: todayBase.day,
        updatedAt: todayBase.updatedAt,
        sleep: todayBase.sleep,
        recovery: RecoverySummary(
            hrvSDNNMs: 78,
            hrvRMSSDMs: 72,
            hrvSampleContext: "sleep_rmssd",
            restingHeartRateBPM: 47,
            vo2Max: 50.5,
            respiratoryRateBPM: 13.8,
            oxygenSaturationPercent: 98.5,
            wristTemperatureCelsius: 36.38,
            daytimeAverageHeartRateBPM: 68
        ),
        activity: todayBase.activity,
        bodyComposition: todayBase.bodyComposition,
        nutrition: todayBase.nutrition
    )

    let runStart = BulkheadHealthCodec.date(fromDayString: "2026-12-09", timeZone: utc)!.addingTimeInterval(9 * 3600)
    let hardRun = WorkoutDeltaRecord(
        externalUUID: UUID(),
        activityType: "running",
        brandName: "10K Threshold",
        start: runStart,
        end: runStart.addingTimeInterval(2700),
        durationSeconds: 2700,
        distanceMeters: 10_000,
        activeEnergyKcal: 680,
        averageHeartRateBPM: 168,
        effortScore: 8,
        runningPowerAvgWatts: 315
    )

    let peakCockpit = engine.evaluateCockpit(
        targetDay: "2026-12-09",
        dailySummaries: history + [peakDay],
        workouts: [hardRun]
    )
    let peakRec = try #require(peakCockpit.recovery)
    #expect(peakRec.band == .green)
    #expect(peakRec.score >= 80)
    #expect(peakRec.hrvMetricUsed == "rmssd")
    #expect(peakRec.confidence == .calibrated)
    #expect(peakCockpit.healthMonitor.status == .nominal)
    #expect(peakCockpit.strain.score >= 50)
    #expect(peakCockpit.strain.whoopScale >= 10.0)
    #expect(peakCockpit.energyBank.currentLevel < peakCockpit.energyBank.morningStartLevel)
    #expect(peakCockpit.personalRecords.contains { $0.category == "fastest_10k_pace" })
    #expect(peakCockpit.healthspan != nil)

    // 2. Luteal cycle shift (+0.50°C wrist temp + slight RHR rise) -> cycleExpected, NOT false illness alert!
    let lutealDay = DailyHealthSummary(
        day: todayBase.day,
        updatedAt: todayBase.updatedAt,
        sleep: todayBase.sleep,
        recovery: RecoverySummary(
            hrvSDNNMs: 60,
            hrvRMSSDMs: 55,
            hrvSampleContext: "sleep_rmssd",
            restingHeartRateBPM: 55.5,
            respiratoryRateBPM: 14.2,
            oxygenSaturationPercent: 98.0,
            wristTemperatureCelsius: 36.90,
            cyclePhaseHint: "luteal"
        )
    )
    let lutealCockpit = engine.evaluateCockpit(
        targetDay: "2026-12-09",
        dailySummaries: history + [lutealDay],
        workouts: []
    )
    #expect(lutealCockpit.healthMonitor.status == .nominal)
    #expect(lutealCockpit.healthMonitor.checks.contains { $0.metric == "wrist_temperature" && $0.status == .cycleExpected })

    // 3. True multi-vital illness signature (non-luteal +0.75°C temp + elevated resp + depressed HRV + high RHR) -> alert & capped readiness.
    let sickDay = DailyHealthSummary(
        day: todayBase.day,
        updatedAt: todayBase.updatedAt,
        sleep: todayBase.sleep,
        recovery: RecoverySummary(
            hrvSDNNMs: 32,
            hrvRMSSDMs: 28,
            hrvSampleContext: "sleep_rmssd",
            restingHeartRateBPM: 64,
            respiratoryRateBPM: 18.2,
            oxygenSaturationPercent: 94.0,
            wristTemperatureCelsius: 37.15
        )
    )
    let sickCockpit = engine.evaluateCockpit(
        targetDay: "2026-12-09",
        dailySummaries: history + [sickDay],
        workouts: []
    )
    #expect(sickCockpit.healthMonitor.status == .alert)
    #expect(sickCockpit.healthMonitor.outOfRangeCount >= 3)
    #expect((sickCockpit.recovery?.score ?? 100) <= 35)
    #expect(sickCockpit.recovery?.band == .red)
}

@Test func cyclePhaseInferenceGroupsMultiDayMenstrualEpisodesCorrectly() throws {
    #if canImport(HealthKit)
    let utc = TimeZone(secondsFromGMT: 0)!
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = utc
    let day1 = try #require(BulkheadHealthCodec.date(fromDayString: "2026-11-20", timeZone: utc))
    let flowDays = (0..<5).compactMap { cal.date(byAdding: .day, value: $0, to: day1) }
    // Day 17 after Day 1 onset (Dec 6) is only 12 days after Day 5, so grouping from episode onset is essential.
    let day17 = cal.date(byAdding: .day, value: 16, to: day1)!
    #expect(LiveHealthKitDataSource.inferCyclePhaseHint(forDayStart: day17, menstrualDayStarts: flowDays, calendar: cal) == "luteal")
    #expect(LiveHealthKitDataSource.inferCyclePhaseHint(forDayStart: day1, menstrualDayStarts: flowDays, calendar: cal) == "menstrual")
    #endif
}

@Test func journalImpactMatrixDetectsNegativeRecoveryImpactAndMergesReadOnlyGramContext() throws {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("ballast-journal-test-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let utc = TimeZone(secondsFromGMT: 0)!
    let store = CoordinatedContainerFileStore(rootURL: tempDir)
    var history = buildBaselineHistory(days: 30, endingDay: "2026-12-09", timeZone: utc)

    // Inject 5 alcohol nights via read-only Gram sibling context and depress next-day HRV/RHR.
    let alcoholDays: Set<Int> = [10, 14, 18, 22, 26]
    for idx in alcoholDays {
        let day = history[idx].day
        try store.saveGramSiblingContext(GramSiblingDailyContext(day: day, alcoholPoints: 2.0, mealCount: 3))

        let next = history[idx + 1]
        history[idx + 1] = DailyHealthSummary(
            day: next.day,
            updatedAt: next.updatedAt,
            sleep: next.sleep,
            recovery: RecoverySummary(
                hrvSDNNMs: 36,
                hrvRMSSDMs: 32,
                hrvSampleContext: "sleep_rmssd",
                restingHeartRateBPM: 60,
                respiratoryRateBPM: 14.5,
                oxygenSaturationPercent: 98.0,
                wristTemperatureCelsius: 36.45
            )
        )
    }
    for s in history { try store.saveDailySummary(s) }

    let router = BallastCommandRouter(store: store, timeZone: utc)
    let impacts = try router.journalImpacts(days: 60, minSamplesPerGroup: 3)
    let alcoholImpact = try #require(impacts.first { $0.tag == "alcohol" })
    #expect(alcoholImpact.withTagDays == 5)
    #expect((alcoholImpact.nextDayRecoveryDelta ?? 0) < -15.0)
    #expect((alcoholImpact.nextDayHRVPercentDelta ?? 0) < -20.0)
}

// MARK: - Option B Dietary Inbox Processor & Double-Write Guard Tests

@Test func dietaryInboxProcessorRespectsScopeAndGramDoubleWriteGuard() async throws {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("ballast-dietary-guard-test-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let store = CoordinatedContainerFileStore(rootURL: tempDir)
    let writer = RecordingDietaryWriter()
    let processor = DietaryInboxProcessor(store: store, writer: writer)

    let entry = PlannedDietaryEntry(
        dateString: "2026-12-09",
        label: "Salmon Bowl",
        energyKcal: 680,
        proteinGrams: 52,
        carbohydratesGrams: 64,
        fatGrams: 22
    )
    try store.saveDietaryEntry(entry)

    // 1. Scope disabled by default -> nothing written.
    let disabledReport = try await processor.processInbox(gramInstalled: false)
    #expect(disabledReport.ingestedIDs.isEmpty)
    #expect(writer.savedEntries().isEmpty)

    // 2. Enable rawMacroMCPWrite, but Gram is installed and allowAlongsideGram is false -> safely skipped!
    let router = BallastCommandRouter(store: store)
    _ = try router.updateConfig(BallastConfigPatch(rawMacroMCPWriteScope: true))
    let guardedReport = try await processor.processInbox(gramInstalled: true)
    #expect(guardedReport.ingestedIDs.isEmpty)
    #expect(guardedReport.skippedBecauseGramInstalledIDs == [entry.id])
    #expect(writer.savedEntries().isEmpty)

    // 3. Without Gram installed -> ingests cleanly and marks `.ingested`.
    let ingestedReport = try await processor.processInbox(gramInstalled: false)
    #expect(ingestedReport.ingestedIDs == [entry.id])
    #expect(writer.savedEntries().count == 1)
    #expect(try store.loadDietaryEntry(id: entry.id)?.status == .ingested)
}
