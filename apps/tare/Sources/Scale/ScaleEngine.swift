// ScaleEngine.swift — Zero-battery CoreBluetooth State Restoration coordinator + HealthKit archive state.
// INVARIANT: Uses persistent pending central.connect(peripheral) with RestoreIdentifier — zero background polling/timers.
// WHY: Stays suspended at 0% CPU between weigh-ins, wakes silently when stepping on the scale, and re-arms on disconnect.

import BulkheadCore
import Foundation
@preconcurrency import CoreBluetooth
import Observation
import UIKit

@Observable
@MainActor
final class ScaleEngine: NSObject {
    static let shared = ScaleEngine()

    enum Phase: Equatable {
        case bluetoothOff
        case unauthorized
        case unpaired
        case pairing
        case armed
        case connecting
        case measuring
        case synced
        case syncFailed
    }

    private enum Keys {
        static let restoreID = "studio.bulkhead.tare.central.v2"
        static let scaleUUID = "tare.scaleUUID.v1"
        static let scaleMAC = "tare.scaleMAC.v1"
        static let driverID = "tare.driverID.v2"
        static let lastSaveEpoch = "tare.lastSaveEpoch.v1"
        static let pendingTargetFat = "tare.pendingTargetFat.v2"
    }

    private(set) var phase: Phase = .unpaired
    private(set) var liveWeightKg: Double?
    private(set) var liveImpedanceOhm: Int?
    private(set) var scaleMAC: String?
    private(set) var driverName: String = QNScaleDriver().displayName
    private(set) var weighIns: [HealthWeighIn] = []
    private(set) var audit: HealthArchiveAudit = .empty
    private(set) var syncCount: Int = 0
    private(set) var lastImpedanceDiagnostic: (weightKg: Double, impedanceOhm: Int)?
    var profile: UserProfile

    let health = HealthRepository()

    private var central: CBCentralManager!
    private var armedPeripheral: CBPeripheral?
    private var activeDriver: any ScaleDriver = QNScaleDriver()
    private var activeSession: (any ScaleSession)?
    private var discoveredChars: [String: CBCharacteristic] = [:]
    private var sessionCommitted = false
    private var bgTask: UIBackgroundTaskIdentifier = .invalid
    private var resetSyncedWorkItem: DispatchWorkItem?

    var isPaired: Bool {
        UserDefaults.standard.string(forKey: Keys.scaleUUID) != nil
    }

    var latestWeighIn: HealthWeighIn? { weighIns.first }

    var latestDeltaKg: Double? {
        guard weighIns.count >= 2 else { return nil }
        return weighIns[0].weightKg - weighIns[1].weightKg
    }

    /// Suggested calibration offset so Tare matches the most recent external app (e.g. Poise / Feelfit) in Apple Health.
    var suggestedExternalCalibration: (sourceName: String, targetFat: Double, newOffset: Double)? {
        guard let ext = audit.latestExternalFat ?? health.loadCachedExternalFat(),
              let diag = lastImpedanceDiagnostic,
              let offset = BodyComposition.calibrationOffset(
                targetFatPercent: ext.fatPercent,
                weightKg: diag.weightKg,
                impedanceOhm: diag.impedanceOhm,
                profile: profile
              ) else {
            return nil
        }
        guard abs(offset - profile.bodyFatOffsetPercent) >= 0.2 else { return nil }
        return (ext.sourceName, ext.fatPercent, offset)
    }

    /// Pending target fat % to lock automatically on the next barefoot weigh-in when no Ω is cached yet.
    var pendingTargetFatPercent: Double? {
        get {
            let v = UserDefaults.standard.double(forKey: Keys.pendingTargetFat)
            return v > 0 ? v : nil
        }
        set {
            if let v = newValue {
                UserDefaults.standard.set(v, forKey: Keys.pendingTargetFat)
            } else {
                UserDefaults.standard.removeObject(forKey: Keys.pendingTargetFat)
            }
        }
    }

    override init() {
        self.profile = health.loadCachedProfile()
        self.lastImpedanceDiagnostic = health.loadLastImpedance()
        super.init()

        let savedDriver = ScaleDriverRegistry.driver(id: UserDefaults.standard.string(forKey: Keys.driverID))
        self.activeDriver = savedDriver
        self.driverName = savedDriver.displayName
        self.scaleMAC = UserDefaults.standard.string(forKey: Keys.scaleMAC)
        self.phase = isPaired ? .armed : .unpaired

        // INVARIANT: Synchronous instantiation inside AppDelegate.didFinishLaunching ensures
        // headless bluetooth-central launches always deliver willRestoreState cleanly.
        self.central = CBCentralManager(
            delegate: self,
            queue: .main,
            options: [
                CBCentralManagerOptionRestoreIdentifierKey: Keys.restoreID,
                CBCentralManagerOptionShowPowerAlertKey: true
            ]
        )
    }

    // MARK: - HealthKit & Profile Actions

    func bootstrapOnActive() async {
        let granted = await health.requestAuthorization()
        if granted {
            profile = await health.refreshProfileFromHealth(current: profile)
            await reloadFromHealth()
            health.startObservingBodyMass {
                Task { @MainActor in
                    guard UIApplication.shared.applicationState == .active else { return }
                    await ScaleEngine.shared.reloadFromHealth()
                }
            }
        }
        await health.requestNotifications()
        if isPaired { armPendingConnection() }
    }

    func reloadFromHealth() async {
        let (entries, summary) = await health.fetchArchive(profile: profile)
        weighIns = entries
        audit = summary
        if let fitted = summary.fittedBaseline {
            var updated = profile
            updated.learnedBaseline = fitted
            // First time we discover a high-confidence multi-year history curve (R² >= 0.95), adopt it cleanly with 0 offset.
            if profile.learnedBaseline == nil && fitted.rSquared >= 0.95 {
                updated.formula = .learned
                updated.bodyFatOffsetPercent = 0.0
                updated.hasCalibratedBaseline = true
            }
            if updated != profile {
                updateProfile(updated)
            }
        }
    }

    func attachWaist(_ waistCm: Double, to weighIn: HealthWeighIn) async -> Bool {
        let ok = await health.attachWaist(waistCm, to: weighIn)
        if ok { await reloadFromHealth() }
        return ok
    }

    func logManualWeighIn(weightKg: Double, bodyFatPercent: Double?, waistCm: Double?, date: Date) async -> Bool {
        guard weightKg > 15 else { return false }
        let hM = profile.heightCm / 100.0
        let bmi: Double? = (profile.heightCm >= 100 && profile.heightCm <= 240) ? (weightKg / (hM * hM)) : nil
        let lean: Double? = bodyFatPercent.map { weightKg * (1.0 - $0 / 100.0) }
        let id = UUID()
        let pending = PendingWeighIn(
            id: id,
            externalUUID: "\(BulkheadVessel.tare.rawValue)-\(id.uuidString)",
            date: date,
            weightKg: weightKg,
            impedanceOhm: nil,
            bodyFatPercent: bodyFatPercent,
            bmi: bmi,
            leanMassKg: lean,
            waistCm: waistCm,
            capturedInBackground: false
        )
        let ok = await health.saveLockedSafe(pending, userEntered: true)
        if ok {
            syncCount += 1
            await reloadFromHealth()
        }
        return ok
    }

    func updateProfile(_ updated: UserProfile) {
        profile = updated
        health.saveCachedProfile(updated)
    }

    func applyExternalCalibration() {
        if let suggestion = suggestedExternalCalibration {
            var updated = profile
            updated.bodyFatOffsetPercent = suggestion.newOffset
            updated.hasCalibratedBaseline = true
            pendingTargetFatPercent = nil
            updateProfile(updated)
        } else if let ext = audit.latestExternalFat ?? health.loadCachedExternalFat() {
            // Queue auto-lock for the very next barefoot weigh-in once impedance arrives.
            pendingTargetFatPercent = ext.fatPercent
        }
    }

    func calibrateToTargetFat(_ targetPercent: Double) {
        if let diag = lastImpedanceDiagnostic,
           let offset = BodyComposition.calibrationOffset(
            targetFatPercent: targetPercent,
            weightKg: diag.weightKg,
            impedanceOhm: diag.impedanceOhm,
            profile: profile
           ) {
            var updated = profile
            updated.bodyFatOffsetPercent = offset
            updated.hasCalibratedBaseline = true
            pendingTargetFatPercent = nil
            updateProfile(updated)
        } else {
            pendingTargetFatPercent = targetPercent
        }
    }

    func deleteWeighIn(_ entry: HealthWeighIn) async -> Bool {
        let ok = await health.deleteOwnedWeighIn(entry)
        if ok {
            await reloadFromHealth()
        }
        return ok
    }

    // MARK: - Pairing & Zero-Battery Pending Connection

    func startPairing() {
        guard central.state == .poweredOn else { return }
        stopCurrentConnection()
        phase = .pairing
        liveWeightKg = nil
        liveImpedanceOhm = nil
        let uuids = ScaleDriverRegistry.allDiscoveryServiceUUIDs.map { CBUUID(string: $0) }
        central.scanForPeripherals(
            withServices: uuids,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    func cancelPairing() {
        central.stopScan()
        phase = isPaired ? .armed : .unpaired
        if isPaired { armPendingConnection() }
    }

    func forgetScale() {
        central.stopScan()
        stopCurrentConnection()
        UserDefaults.standard.removeObject(forKey: Keys.scaleUUID)
        UserDefaults.standard.removeObject(forKey: Keys.scaleMAC)
        UserDefaults.standard.removeObject(forKey: Keys.driverID)
        scaleMAC = nil
        liveWeightKg = nil
        liveImpedanceOhm = nil
        phase = .unpaired
    }

    func armPendingConnection() {
        guard central.state == .poweredOn else { return }
        guard let idStr = UserDefaults.standard.string(forKey: Keys.scaleUUID),
              let uuid = UUID(uuidString: idStr) else {
            phase = .unpaired
            return
        }

        if let existing = armedPeripheral, existing.identifier == uuid {
            if existing.state == .disconnected {
                existing.delegate = self
                central.connect(existing, options: nil)
            }
            if phase != .measuring && phase != .synced { phase = .armed }
            return
        }

        if let peripheral = central.retrievePeripherals(withIdentifiers: [uuid]).first {
            armedPeripheral = peripheral
            peripheral.delegate = self
            central.connect(peripheral, options: nil)
            if phase != .synced { phase = .armed }
        }
    }

    private func stopCurrentConnection() {
        if let p = armedPeripheral { central.cancelPeripheralConnection(p) }
        armedPeripheral = nil
        resetSession()
    }

    private func resetSession() {
        activeSession = nil
        discoveredChars = [:]
        sessionCommitted = false
    }

    private func beginBgTaskIfNeeded() {
        guard bgTask == .invalid else { return }
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "TareScaleSync") { [weak self] in
            Task { @MainActor in self?.endBgTask() }
        }
    }

    private func endBgTask() {
        guard bgTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bgTask)
        bgTask = .invalid
    }

    // MARK: - Commit Stable Reading

    private func commitStableSample(_ sample: ScaleSample) {
        guard !sessionCommitted, sample.weightKg > 15 else { return }

        // Local-only 25s dedup window avoids double-saving repeated lock frames AND avoids locked HKQuery reads.
        let now = Date()
        let lastEpoch = UserDefaults.standard.double(forKey: Keys.lastSaveEpoch)
        if now.timeIntervalSince1970 - lastEpoch < 25.0 {
            sessionCommitted = true
            return
        }

        sessionCommitted = true
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: Keys.lastSaveEpoch)

        if let z = sample.impedanceOhm {
            health.saveLastImpedance(weightKg: sample.weightKg, impedanceOhm: z)
            lastImpedanceDiagnostic = (sample.weightKg, z)

            // Auto-preserve longitudinal continuity on first calibrated weigh-in (works even while locked!):
            // uses explicit pending target if queued, else latest external Apple Health fat % within ±4 kg.
            if let queuedTarget = pendingTargetFatPercent,
               let offset = BodyComposition.calibrationOffset(
                targetFatPercent: queuedTarget,
                weightKg: sample.weightKg,
                impedanceOhm: z,
                profile: profile
               ) {
                var updated = profile
                updated.bodyFatOffsetPercent = offset
                updated.hasCalibratedBaseline = true
                updateProfile(updated)
                pendingTargetFatPercent = nil
            } else if !profile.hasCalibratedBaseline,
                      let ext = audit.latestExternalFat ?? health.loadCachedExternalFat(),
                      abs(ext.weightKg - sample.weightKg) <= 4.0,
                      let offset = BodyComposition.calibrationOffset(
                        targetFatPercent: ext.fatPercent,
                        weightKg: sample.weightKg,
                        impedanceOhm: z,
                        profile: profile
                      ) {
                var updated = profile
                updated.bodyFatOffsetPercent = offset
                updated.hasCalibratedBaseline = true
                updateProfile(updated)
            }
        }

        let metrics = BodyComposition.compute(
            weightKg: sample.weightKg,
            impedanceOhm: sample.impedanceOhm,
            profile: profile
        )
        let inBg = UIApplication.shared.applicationState != .active
        let id = UUID()
        let pending = PendingWeighIn(
            id: id,
            externalUUID: "\(BulkheadVessel.tare.rawValue)-\(id.uuidString)",
            date: now,
            weightKg: sample.weightKg,
            impedanceOhm: sample.impedanceOhm,
            bodyFatPercent: metrics.bodyFatPercent,
            bmi: metrics.bmi,
            leanMassKg: metrics.leanBodyMassKg,
            waistCm: nil,
            capturedInBackground: inBg
        )

        liveWeightKg = sample.weightKg
        liveImpedanceOhm = sample.impedanceOhm
        syncCount += 1

        beginBgTaskIfNeeded()
        Task { @MainActor [weak self] in
            guard let self else { return }
            let saved = await self.health.saveLockedSafe(pending)
            self.phase = saved ? .synced : .syncFailed
            self.health.notifySynced(pending, healthOK: saved)

            if UIApplication.shared.applicationState == .active {
                await self.reloadFromHealth()
            }

            self.resetSyncedWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self else { return }
                if self.phase == .synced {
                    self.phase = self.isPaired ? .armed : .unpaired
                    self.liveWeightKg = nil
                    self.liveImpedanceOhm = nil
                }
            }
            self.resetSyncedWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: item)
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension ScaleEngine: CBCentralManagerDelegate {
    nonisolated func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        nonisolated(unsafe) let restored = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.first
        MainActor.assumeIsolated {
            beginBgTaskIfNeeded()
            if let p = restored {
                armedPeripheral = p
                p.delegate = self
            }
        }
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            switch central.state {
            case .poweredOn:
                if isPaired { armPendingConnection() }
                else if phase != .pairing { phase = .unpaired }
            case .poweredOff:
                phase = .bluetoothOff
            case .unauthorized:
                phase = .unauthorized
            default:
                break
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let localName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
        let advUUIDs = ((advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []).map(\.uuidString)
        let mfg = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data

        MainActor.assumeIsolated {
            guard phase == .pairing else { return }
            guard let matched = ScaleDriverRegistry.match(name: localName, advertisedServices: advUUIDs, manufacturerData: mfg) else {
                return
            }
            central.stopScan()
            activeDriver = matched
            driverName = matched.displayName
            armedPeripheral = peripheral
            peripheral.delegate = self
            UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: Keys.scaleUUID)
            UserDefaults.standard.set(matched.id, forKey: Keys.driverID)
            phase = .connecting
            central.connect(peripheral, options: nil)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            beginBgTaskIfNeeded()
            resetSession()
            activeSession = activeDriver.makeSession()
            phase = .connecting
            peripheral.delegate = self
            let gattUUIDs = activeDriver.gattServiceUUIDs.map { CBUUID(string: $0) }
            peripheral.discoverServices(gattUUIDs)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            endBgTask()
            if isPaired {
                phase = .armed
                armPendingConnection()
            } else {
                phase = .unpaired
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            resetSession()
            if phase != .synced && phase != .syncFailed {
                phase = isPaired ? .armed : .unpaired
            }
            if isPaired { armPendingConnection() }
            endBgTask()
        }
    }
}

// MARK: - CBPeripheralDelegate

extension ScaleEngine: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            for svc in peripheral.services ?? [] {
                peripheral.discoverCharacteristics(nil, for: svc)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            guard let session = activeSession else { return }
            let su = service.uuid.uuidString.uppercased()
            for c in service.characteristics ?? [] {
                let cu = c.uuid.uuidString.uppercased()
                discoveredChars[cu] = c
                let shouldSub = session.onCharacteristicDiscovered(
                    serviceUUID: su,
                    characteristicUUID: cu,
                    supportsNotify: c.properties.contains(.notify),
                    supportsIndicate: c.properties.contains(.indicate)
                )
                if shouldSub {
                    peripheral.setNotifyValue(true, for: c)
                }
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard let data = characteristic.value, let session = activeSession else { return }
            let output = session.onNotification(
                characteristicUUID: characteristic.uuid.uuidString.uppercased(),
                data: data
            )

            if let mac = output.macAddress {
                scaleMAC = mac
                UserDefaults.standard.set(mac, forKey: Keys.scaleMAC)
            }

            for cmd in output.writes {
                if let char = discoveredChars[cmd.characteristicUUID.uppercased()] {
                    let type: CBCharacteristicWriteType = (cmd.preferResponse && char.properties.contains(.write))
                        ? .withResponse
                        : .withoutResponse
                    peripheral.writeValue(cmd.data, for: char, type: type)
                }
            }

            if let sample = output.sample {
                if sample.weightKg > 2.0 {
                    liveWeightKg = sample.weightKg
                    if let z = sample.impedanceOhm { liveImpedanceOhm = z }
                    if !sessionCommitted { phase = .measuring }
                }
                if sample.isStable {
                    commitStableSample(sample)
                }
            }
        }
    }
}
