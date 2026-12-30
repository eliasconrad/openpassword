import AppKit
import Foundation
import OSLog
import Sparkle

private let updateLog = Logger(subsystem: "eu.eliasconrad.openpassword", category: "update")

/// Signed auto-updates for downloaded (non-App Store) builds, in the Telegram / WhatsApp style:
/// the update is found and downloaded in the background, the app shows an "Update now"
/// badge, and one click installs it and relaunches. If the user ignores the badge, the
/// update installs when the app quits.
///
/// Sparkle reads `SUFeedURL` and `SUPublicEDKey` from Info.plist (written by
/// Scripts/package_app.sh). Every update archive must carry an EdDSA signature that
/// matches `SUPublicEDKey`, so a compromised feed cannot install unsigned code.
/// Builds without both keys (for example `swift run` debug builds) never check.
@MainActor
final class AppUpdater: NSObject {
    static let shared = AppUpdater()
    private var controller: SPUStandardUpdaterController?

    /// Version of an update that was found and is being downloaded or is ready.
    private(set) var availableVersion: String?
    /// True when the update is downloaded and one click installs it.
    private(set) var readyToInstall = false
    private var installNow: (() -> Void)?
    /// Called when the update state changes (pushes a new snapshot to the window).
    var onChange: (() -> Void)?

    var isConfigured: Bool {
        let info = Bundle.main.infoDictionary ?? [:]
        let feed = (info["SUFeedURL"] as? String) ?? ""
        let key = (info["SUPublicEDKey"] as? String) ?? ""
        // HTTPS only; plain HTTP is accepted for a feed on this Mac (local update tests).
        // The feed and every archive are EdDSA-signed either way.
        let local = feed.hasPrefix("http://127.0.0.1:") || feed.hasPrefix("http://localhost:")
        return (feed.hasPrefix("https://") || local) && !key.isEmpty
    }

    func start() {
        guard controller == nil, isConfigured else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
    }

    var automaticallyChecks: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set {
            controller?.updater.automaticallyChecksForUpdates = newValue
            controller?.updater.automaticallyDownloadsUpdates = newValue
        }
    }

    @objc func checkForUpdates(_ sender: Any?) {
        controller?.checkForUpdates(sender)
    }

    /// The "Update now" button: installs a downloaded update and relaunches, or opens
    /// Sparkle's update window when the download is not finished.
    @objc func updateNow(_ sender: Any?) {
        if let install = installNow {
            installNow = nil
            install()
        } else {
            controller?.checkForUpdates(sender)
        }
    }

    private func changed() {
        onChange?()
    }
}

extension AppUpdater: SPUUpdaterDelegate {
    nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        let version = item.displayVersionString
        updateLog.info("Found update \(version, privacy: .public)")
        Task { @MainActor in
            self.availableVersion = version
            self.changed()
        }
    }

    nonisolated func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        let version = item.displayVersionString
        updateLog.info("Update \(version, privacy: .public) downloaded and ready to install")
        Task { @MainActor in
            self.availableVersion = version
            self.readyToInstall = true
            self.installNow = immediateInstallHandler
            self.changed()
        }
        return true
    }

    nonisolated func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        updateLog.error("Update aborted: \(error.localizedDescription, privacy: .public)")
        Task { @MainActor in
            if !self.readyToInstall { self.availableVersion = nil }
            self.changed()
        }
    }
}

extension AppUpdater: SPUStandardUserDriverDelegate {
    /// Scheduled checks do not pop up Sparkle's window; the app shows its own badge.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        let version = update.displayVersionString
        Task { @MainActor in
            self.availableVersion = version
            self.changed()
        }
    }
}
