import EasyKit
import SwiftUI

public struct CheckForUpdatesButton: View {
    @ObservedObject private var updater: AppUpdater
    public init(_ updater: AppUpdater) { self.updater = updater }
    public var body: some View { Button(L10n.checkForUpdates.text) { updater.checkForUpdates() }.disabled(!updater.canCheckForUpdates) }
}

public struct UpdateSettings: View {
    @ObservedObject private var updater: AppUpdater
    public init(_ updater: AppUpdater) { self.updater = updater }
    var automaticChecks: Binding<Bool> { Binding(get: { updater.automaticallyChecksForUpdates }, set: { updater.automaticallyChecksForUpdates = $0 }) }
    public var body: some View {
        VStack(alignment: .leading, spacing: EasyTokens.space2) {
            Toggle(L10n.automaticUpdates.text, isOn: automaticChecks).toggleStyle(.checkbox).disabled(!updater.isAvailable)
            HStack(spacing: EasyTokens.space2) {
                CheckForUpdatesButton(updater)
                Text(L10n.version(updater.version.display)).foregroundStyle(EasyTokens.inkSecondary)
            }
            if !updater.isAvailable { Text(L10n.updatesUnavailable.text).font(.caption).foregroundStyle(EasyTokens.inkSecondary) }
        }
    }
}
