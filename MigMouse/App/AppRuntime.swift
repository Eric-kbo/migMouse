import AppKit
import Combine
import Darwin
import Foundation
import OSLog
import ServiceManagement

@MainActor
final class AppRuntime: ObservableObject {
    @Published var enabled = true {
        didSet {
            if !enabled {
                stopPinchGesture()
                recognizer.reset()
            }
        }
    }
    @Published var permissionState = PermissionManager.currentState()
    @Published var deviceStatus = L10n.text("starting")
    @Published var activeDeviceCount = 0
    @Published var currentContacts: [TouchContact] = []
    @Published var lastRecognizedTap: RecognizedTap?
    @Published var lastRejectionReason: TapRejectionReason?
    @Published var recognizedTapCount = 0
    @Published var postedClickCount = 0
    @Published var recognizedPinchCount = 0
    @Published private(set) var launchAtLoginEnabled = false
    @Published private(set) var launchAtLoginRequiresApproval = false
    @Published private(set) var launchAtLoginError: String?
    @Published var configuration: GestureConfiguration {
        didSet {
            recognizer.configuration = configuration
            pinchRecognizer.configuration = configuration
            saveConfiguration()
        }
    }

    private let bridge = MMMultitouchBridge()
    private let systemEvents = SystemEventMonitor()
    private let synthesizer = MouseEventSynthesizer()
    private let magnificationSynthesizer = MagnificationEventSynthesizer()
    private var recognizer: TapRecognizer
    private var pinchRecognizer: PinchGestureRecognizer
    private var permissionTimer: Timer?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var applicationObservers: [NSObjectProtocol] = []
    private var restartScheduled = false
    private static let permissionLog = Logger(subsystem: "com.zhouxingbang.MigMouse", category: "Permissions")

    init() {
        let configuration = Self.loadConfiguration()
        self.configuration = configuration
        self.recognizer = TapRecognizer(configuration: configuration)
        self.pinchRecognizer = PinchGestureRecognizer(configuration: configuration)
        // An application-hosted XCTest bundle launches the app before running
        // logic tests. Starting MultitouchSupport in that process would take
        // control of the same physical device as a running MigMouse instance;
        // stopping the test host can then silence the live app's callbacks.
        guard !Self.isRunningTests else { return }
        configureLaunchAtLogin()
        installLifecycleObservers()
        start()
    }

    deinit {
        permissionTimer?.invalidate()
        workspaceObservers.forEach {
            NSWorkspace.shared.notificationCenter.removeObserver($0)
        }
        applicationObservers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    func start() {
        refreshPermissions()
        Self.permissionLog.info("Input permissions: listen=\(self.permissionState.canListen), post=\(self.permissionState.canPost)")
        _ = systemEvents.start()
        startBridgeIfNeeded()

        permissionTimer?.invalidate()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.refreshPermissions()
                if self.permissionState.canListen {
                    _ = self.systemEvents.start()
                }
                self.refreshLaunchAtLoginStatus()
                self.startBridgeIfNeeded()
            }
        }
    }

    func restartDeviceDiscovery() {
        restartApplication()
    }

    func requestPermissions() {
        PermissionManager.request()
    }

    private func refreshPermissions() {
        let state = PermissionManager.currentState()
        guard state != permissionState else { return }
        permissionState = state
        Self.permissionLog.info("Input permissions changed: listen=\(state.canListen), post=\(state.canPost)")
    }

    func sendTestClick() {
        synthesizer.click(button: .left, timestamp: ProcessInfo.processInfo.systemUptime)
        postedClickCount += 1
    }

    func quit() {
        systemEvents.stop()
        // MultitouchSupport owns background threads whose MTDeviceStop teardown
        // is not safe to race with callbacks. Exiting the process lets macOS
        // reclaim that private-framework state as one unit.
        Darwin._exit(EXIT_SUCCESS)
    }

    private func handle(
        touches: UnsafePointer<MMMTouch>?,
        count: Int,
        timestamp: Double
    ) {
        var contacts: [TouchContact] = []
        if let touches, count > 0 {
            contacts.reserveCapacity(count)
            for index in 0..<count {
                let touch = touches[index]
                contacts.append(TouchContact(
                    id: touch.fingerID,
                    stage: touch.stage,
                    position: CGPoint(
                        x: Double(touch.normalizedVector.position.x),
                        y: Double(touch.normalizedVector.position.y)
                    ),
                    velocity: CGVector(
                        dx: Double(touch.normalizedVector.velocity.x),
                        dy: Double(touch.normalizedVector.velocity.y)
                    ),
                    totalPressure: Double(touch.zTotal),
                    pressure: Double(touch.zPressure),
                    majorAxis: Double(touch.majorAxis),
                    minorAxis: Double(touch.minorAxis)
                ))
            }
        }

        currentContacts = contacts.filter(\.isTouching)
        guard enabled else {
            recognizer.reset()
            return
        }

        let frame = TouchFrame(
            timestamp: ProcessInfo.processInfo.systemUptime,
            contacts: contacts
        )
        let pinchOutput = pinchRecognizer.process(frame: frame)
        systemEvents.suppressScrollEvents = pinchOutput.suppressesNativeScroll
        if pinchOutput.cancelsTapCandidate {
            recognizer.cancelCurrentGesture()
        }
        handle(events: pinchOutput.events)

        let tap = pinchOutput.cancelsTapCandidate
            ? nil
            : recognizer.process(frame: frame, activity: systemEvents.snapshot)
        if currentContacts.isEmpty {
            lastRejectionReason = recognizer.lastRejectionReason
        }
        if let tap {
            lastRecognizedTap = tap
            lastRejectionReason = nil
            recognizedTapCount += 1
            // Always submit the event. Permission preflight APIs are advisory
            // and can report stale values for a directly installed development
            // build; CoreGraphics safely rejects unauthorized posting itself.
            synthesizer.click(button: tap.button, timestamp: frame.timestamp)
            postedClickCount += 1
        }
    }

    private func handle(events: [PinchGestureEvent]) {
        for event in events {
            switch event {
            case .magnifyBegan:
                magnificationSynthesizer.begin()
                recognizedPinchCount += 1
            case let .magnifyChanged(delta, _):
                magnificationSynthesizer.change(by: delta)
            case .magnifyEnded:
                magnificationSynthesizer.end()
            }
        }
    }

    private func stopPinchGesture() {
        let timestamp = ProcessInfo.processInfo.systemUptime
        handle(events: pinchRecognizer.reset(timestamp: timestamp))
        systemEvents.suppressScrollEvents = false
    }

    private func refreshBridgeStatus() {
        if deviceStatus != bridge.statusMessage {
            deviceStatus = bridge.statusMessage
        }
        if activeDeviceCount != bridge.activeDeviceCount {
            activeDeviceCount = bridge.activeDeviceCount
        }
    }

    private func startBridgeIfNeeded() {
        guard !bridge.isRunning else {
            refreshBridgeStatus()
            return
        }
        bridge.start { [weak self] touches, count, timestamp in
            guard let self else { return }
            self.handle(touches: touches, count: count, timestamp: timestamp)
        }
        refreshBridgeStatus()
    }

    private func installLifecycleObservers() {
        let center = NSWorkspace.shared.notificationCenter
        let wakeObserver = center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.restartApplication()
            }
        }
        workspaceObservers.append(wakeObserver)
        let activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.refreshPermissions()
                if self.permissionState.canListen {
                    _ = self.systemEvents.start()
                }
            }
        }
        applicationObservers.append(activationObserver)
    }

    private func restartApplication() {
        guard !restartScheduled else { return }

        do {
            try ApplicationRestarter.scheduleRelaunch(of: Bundle.main.bundleURL)
            restartScheduled = true
            deviceStatus = L10n.text("restarting")
            systemEvents.stop()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                Darwin._exit(EXIT_SUCCESS)
            }
        } catch {
            deviceStatus = L10n.text("restart_failed")
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        updateLaunchAtLogin(enabled, openSettingsWhenApprovalIsRequired: true)
    }

    private func updateLaunchAtLogin(
        _ enabled: Bool,
        openSettingsWhenApprovalIsRequired: Bool
    ) {
        let service = SMAppService.mainApp
        launchAtLoginError = nil
        let action = LaunchAtLoginPolicy.action(
            desiredEnabled: enabled,
            currentStatus: service.status
        )

        do {
            switch action {
            case .register:
                try service.register()
            case .unregister:
                try service.unregister()
            case .openSystemSettings:
                if openSettingsWhenApprovalIsRequired {
                    openLoginItemSettings()
                }
            case .none:
                break
            }
        } catch {
            launchAtLoginError = error.localizedDescription
        }

        refreshLaunchAtLoginStatus()
        if action == .register,
           enabled,
           launchAtLoginRequiresApproval,
           openSettingsWhenApprovalIsRequired {
            openLoginItemSettings()
        }
    }

    func openLoginItemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private func configureLaunchAtLogin() {
        let defaults = UserDefaults.standard
        let firstLaunchKey = "didConfigureLaunchAtLogin"
        if !defaults.bool(forKey: firstLaunchKey), Self.isInstalledApplication {
            defaults.set(true, forKey: firstLaunchKey)
            updateLaunchAtLogin(true, openSettingsWhenApprovalIsRequired: false)
        } else {
            refreshLaunchAtLoginStatus()
        }
    }

    private func refreshLaunchAtLoginStatus() {
        let status = SMAppService.mainApp.status
        let enabled = status == .enabled
        let requiresApproval = status == .requiresApproval
        if launchAtLoginEnabled != enabled { launchAtLoginEnabled = enabled }
        if launchAtLoginRequiresApproval != requiresApproval { launchAtLoginRequiresApproval = requiresApproval }
    }

    private func saveConfiguration() {
        guard let data = try? JSONEncoder().encode(configuration) else { return }
        UserDefaults.standard.set(data, forKey: "gestureConfiguration")
    }

    private static func loadConfiguration() -> GestureConfiguration {
        guard let data = UserDefaults.standard.data(forKey: "gestureConfiguration"),
              let value = try? JSONDecoder().decode(GestureConfiguration.self, from: data) else {
            return .default
        }
        return value
    }

    private static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    private static var isInstalledApplication: Bool {
        let path = Bundle.main.bundleURL.standardizedFileURL.path
        return path.hasPrefix("/Applications/")
            || path.hasPrefix(NSHomeDirectory() + "/Applications/")
    }
}

private enum ApplicationRestarter {
    static func scheduleRelaunch(of applicationURL: URL) throws {
        let command = try ApplicationRelaunchCommand.make(for: applicationURL)
        let process = Process()
        process.executableURL = command.executableURL
        process.arguments = command.arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }
}

struct ApplicationRelaunchCommand: Equatable {
    let executableURL: URL
    let arguments: [String]

    static func make(for applicationURL: URL) throws -> ApplicationRelaunchCommand {
        let applicationPath = applicationURL.standardizedFileURL.path
        guard !applicationPath.contains("/AppTranslocation/") else {
            throw ApplicationRelaunchError.translocatedApplication
        }

        return ApplicationRelaunchCommand(
            executableURL: URL(fileURLWithPath: "/bin/sh"),
            arguments: [
                "-c",
                "sleep 1; exec /usr/bin/open -n \"$1\"",
                "MigMouse-Relaunch",
                applicationPath
            ]
        )
    }
}

enum ApplicationRelaunchError: Error {
    case translocatedApplication
}

enum LaunchAtLoginAction: Equatable {
    case none
    case register
    case unregister
    case openSystemSettings
}

enum LaunchAtLoginPolicy {
    static func action(
        desiredEnabled: Bool,
        currentStatus: SMAppService.Status
    ) -> LaunchAtLoginAction {
        if desiredEnabled {
            if currentStatus == .enabled {
                return .none
            }
            if currentStatus == .requiresApproval {
                return .openSystemSettings
            }
            return .register
        }

        if currentStatus == .enabled || currentStatus == .requiresApproval {
            return .unregister
        }
        return .none
    }
}
