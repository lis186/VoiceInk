import Foundation
import os
import Darwin

extension Notification.Name {
    static let AppSettingsDidChange = Notification.Name("appSettingsDidChange")
    static let languageDidChange = Notification.Name("languageDidChange")
    static let promptDidChange = Notification.Name("promptDidChange")
    static let toggleRecorderPanel = Notification.Name("toggleRecorderPanel")
    static let dismissRecorderPanel = Notification.Name("dismissRecorderPanel")
    static let didChangeModel = Notification.Name("didChangeModel")
    static let transcribeCppModelDeleted = Notification.Name("transcribeCppModelDeleted")
    static let aiProviderKeyChanged = Notification.Name("aiProviderKeyChanged")
    static let licenseCelebrationRequested = Notification.Name("licenseCelebrationRequested")
    static let navigateToDestination = Notification.Name("navigateToDestination")
    static let showMainWindowRequested = Notification.Name("showMainWindowRequested")
    static let modeConfigurationApplied = Notification.Name("modeConfigurationApplied")
    static let modeConfigurationsDidChange = Notification.Name("ModeConfigurationsDidChange")
    static let modeShortcutAvailabilityDidChange = Notification.Name("modeShortcutAvailabilityDidChange")
    static let transcriptionCreated = Notification.Name("transcriptionCreated")
    static let transcriptionCompleted = Notification.Name("transcriptionCompleted")
    static let transcriptionDeleted = Notification.Name("transcriptionDeleted")
    static let sessionMetricsDidChange = Notification.Name("sessionMetricsDidChange")
    static let wordReplacementsDidChange = Notification.Name("wordReplacementsDidChange")
    static let autoLearnQueueDidChange = Notification.Name("autoLearnQueueDidChange")
    static let autoLearnReviewProposalsDidChange = Notification.Name("autoLearnReviewProposalsDidChange")
    static let openFileForTranscription = Notification.Name("openFileForTranscription")
    static let recordingDeviceChangeRequired = Notification.Name("recordingDeviceChangeRequired")
}

// MARK: - Memory Diagnostics

extension Logger {
    /// Logs the current resident memory usage (RSS) at key lifecycle points.
    /// Output appears in Console.app and is included in exported diagnostic logs.
    func memoryUsage(_ context: String) {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: 1) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let usedMB = Double(info.resident_size) / 1_048_576
        self.notice("📊 Memory [\(context, privacy: .public)]: \(String(format: "%.1f", usedMB), privacy: .public) MB")
    }
}
