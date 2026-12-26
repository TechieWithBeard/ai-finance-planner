import BackgroundTasks
import Foundation
import SwiftData

/// Battery-aware background scheduler that processes queued SMS entries using
/// `BGProcessingTask` + on-device AI (`Apple Intelligence` only — iOS forbids MLX Metal in background).
enum BackgroundScanner {
    static let taskID = "com.techiewithbeard.financeplanner.scan-pending"

    /// Call once at app launch.
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: nil) { task in
            guard let processingTask = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handle(processingTask)
        }
    }

    /// Schedules a background scan only if enabled and there are actually pending SMS entries (zero wasted wakeups).
    static func scheduleIfNeeded(context: ModelContext) {
        guard AppSettings.backgroundScanEnabled else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskID)
            return
        }

        let smsRaw = EntrySource.sms.rawValue
        let pendingDescriptor = FetchDescriptor<LedgerEntry>(
            predicate: #Predicate { $0.needsReview && $0.sourceRaw == smsRaw && $0.confidence < 0.8 }
        )
        let pendingCount = (try? context.fetchCount(pendingDescriptor)) ?? 0
        guard pendingCount > 0 else { return }

        let request = BGProcessingTaskRequest(identifier: taskID)
        request.requiresNetworkConnectivity = false // 100% on-device
        request.requiresExternalPower = AppSettings.backgroundScanChargingOnly
        // Wait at least 15 minutes so multiple rapid SMS alerts batch into one wakeup.
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)

        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handle(_ task: BGProcessingTask) {
        // Respect Low Power Mode & thermal headroom before doing any AI work.
        let processInfo = ProcessInfo.processInfo
        if processInfo.isLowPowerModeEnabled || processInfo.thermalState == .serious || processInfo.thermalState == .critical {
            scheduleIfNeeded(context: SharedStore.container.mainContext)
            task.setTaskCompleted(success: true)
            return
        }

        let work = Task { @MainActor in
            let context = SharedStore.container.mainContext
            let smsRaw = EntrySource.sms.rawValue
            let descriptor = FetchDescriptor<LedgerEntry>(
                predicate: #Predicate { $0.needsReview && $0.sourceRaw == smsRaw && $0.confidence < 0.8 }
            )
            guard let pending = try? context.fetch(descriptor), !pending.isEmpty else {
                task.setTaskCompleted(success: true)
                return
            }

            // Never run MLX GPU in background (iOS terminates background Metal work).
            guard await AIService.shared.resolveEngine(allowGPU: false) == .apple else {
                task.setTaskCompleted(success: true)
                return
            }

            var didChange = false
            for entry in pending.prefix(5) {
                if Task.isCancelled || ProcessInfo.processInfo.isLowPowerModeEnabled { break }
                if ProcessInfo.processInfo.thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical { break }
                guard let raw = entry.rawText else { continue }

                let result = await AIService.shared.extract(.sms(raw), allowGPU: false)
                if result.aiError != nil { continue }
                guard let parsed = result.parsed else {
                    context.delete(entry)
                    didChange = true
                    continue
                }
                entry.amount = parsed.amount
                entry.kind = parsed.kind
                entry.merchant = parsed.merchant ?? entry.merchant
                entry.category = parsed.category
                entry.accountHint = parsed.account ?? entry.accountHint
                if let date = parsed.date { entry.date = date }
                entry.confidence = parsed.confidence
                entry.needsReview = false
                didChange = true
            }

            if didChange {
                try? context.save()
                SharedStore.didChange()
            }
            scheduleIfNeeded(context: context)
            task.setTaskCompleted(success: true)
        }

        task.expirationHandler = {
            work.cancel()
            Task { @MainActor in
                scheduleIfNeeded(context: SharedStore.container.mainContext)
            }
        }
    }
}
