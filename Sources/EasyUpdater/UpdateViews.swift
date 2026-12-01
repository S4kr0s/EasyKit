import EasyKit
import SwiftUI

/// A "Check for Updates…" button, disabled while a check runs or when updates are not set up.
public struct CheckForUpdatesButton: View {
    @ObservedObject private var updater: AppUpdater

    public init(_ updater: AppUpdater) { self.updater = updater }

    public var body: some View {
        Button(L10n.checkForUpdates.text) { updater.checkForUpdates() }
            .disabled(!updater.canCheckForUpdates)
    }
}

/// The updates section for an app's Settings: the automatic-check checkbox, the current version and a
/// Check for Updates button.
public struct UpdateSettings: View {
    @ObservedObject private var updater: AppUpdater

    public init(_ updater: AppUpdater) { self.updater = updater }

    /// What the automatic-check checkbox reads and writes.
    var automaticChecks: Binding<Bool> {
        Binding(get: { updater.automaticallyChecksForUpdates }, set: { updater.automaticallyChecksForUpdates = $0 })
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: EasyTokens.space2) {
            Toggle(L10n.automaticUpdates.text, isOn: automaticChecks)
                .toggleStyle(.checkbox).disabled(!updater.isAvailable)
            HStack(spacing: EasyTokens.space2) {
                CheckForUpdatesButton(updater)
                Text(L10n.version(updater.version.display)).foregroundStyle(EasyTokens.inkSecondary)
            }
            if !updater.isAvailable {
                Text(L10n.updatesUnavailable.text).font(.caption).foregroundStyle(EasyTokens.inkSecondary)
            }
        }
    }
}
