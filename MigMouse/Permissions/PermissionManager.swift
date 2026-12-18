import ApplicationServices
import AppKit
import CoreGraphics
import Foundation

struct PermissionState: Equatable {
    let canListen: Bool
    let canPost: Bool

    var isReady: Bool { canListen && canPost }
}

enum PermissionManager {
    static func currentState() -> PermissionState {
        // Accessibility trust is the canonical authorization used by existing
        // macOS assistive apps. CGPreflightPostEventAccess can lag behind TCC's
        // Accessibility state on development-signed, directly installed apps.
        let accessibilityTrusted = AXIsProcessTrusted()
        return PermissionState(
            canListen: CGPreflightListenEventAccess() || accessibilityTrusted,
            canPost: CGPreflightPostEventAccess() || accessibilityTrusted
        )
    }

    static func request() {
        // Ask for one missing permission at a time. Several simultaneous TCC
        // requests can switch Settings panes before the user finishes granting.
        let state = currentState()
        let pane: String
        if !state.canPost {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
            pane = "Privacy_Accessibility"
        } else {
            if !state.canListen { _ = CGRequestListenEventAccess() }
            pane = "Privacy_ListenEvent"
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}
