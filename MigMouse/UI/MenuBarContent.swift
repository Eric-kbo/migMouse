import Combine
import SwiftUI

struct MenuBarState: Equatable {
    let enabled: Bool
    let permissionState: PermissionState
    let activeDeviceCount: Int
    let deviceStatus: String
}

/// Keep live touch frames and diagnostic counters out of the native menu's
/// observation graph. Rebuilding a tracking NSMenu dismisses its submenu.
@MainActor
final class MenuBarModel: ObservableObject {
    let runtime: AppRuntime
    @Published private(set) var state: MenuBarState
    private var subscription: AnyCancellable?

    init(runtime: AppRuntime) {
        self.runtime = runtime
        state = MenuBarState(
            enabled: runtime.enabled,
            permissionState: runtime.permissionState,
            activeDeviceCount: runtime.activeDeviceCount,
            deviceStatus: runtime.deviceStatus
        )
        subscription = Publishers.CombineLatest4(
            runtime.$enabled.removeDuplicates(),
            runtime.$permissionState.removeDuplicates(),
            runtime.$activeDeviceCount.removeDuplicates(),
            runtime.$deviceStatus.removeDuplicates()
        )
        .map { MenuBarState(enabled: $0, permissionState: $1, activeDeviceCount: $2, deviceStatus: $3) }
        .removeDuplicates()
        .sink { [weak self] state in
            guard let self, self.state != state else { return }
            self.state = state
        }
    }
}

struct MenuBarContent: View {
    @ObservedObject var model: MenuBarModel

    private var runtime: AppRuntime { model.runtime }

    var body: some View {
        Label(statusTitle, systemImage: statusSymbol)

        Divider()

        Toggle(L10n.text("tap_to_click_title"), isOn: Binding(
            get: { model.state.enabled },
            set: { runtime.enabled = $0 }
        ))

        Divider()

        SettingsLink {
            Text(L10n.text("settings"))
        }

        Menu(model.state.permissionState.isReady ? L10n.text("more_actions") : L10n.text("complete_setup")) {
            Button(L10n.text("grant_permissions")) {
                runtime.requestPermissions()
            }
            Button(L10n.text("reconnect_magic_mouse")) {
                runtime.restartDeviceDiscovery()
            }
        }

        Divider()

        Button(L10n.text("quit_migmouse")) {
            runtime.quit()
        }
        .keyboardShortcut("q")
    }

    private var statusTitle: String {
        if !model.state.permissionState.isReady {
            return L10n.text("setup_required")
        }
        if model.state.activeDeviceCount > 0 {
            return L10n.text("ready")
        }
        return model.state.deviceStatus
    }

    private var statusSymbol: String {
        model.state.permissionState.isReady && model.state.activeDeviceCount > 0
            ? "checkmark.circle.fill"
            : "exclamationmark.triangle.fill"
    }
}
