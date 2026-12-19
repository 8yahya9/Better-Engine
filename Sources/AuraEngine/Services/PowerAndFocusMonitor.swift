import Foundation
import AppKit
import IOKit.ps
import Combine

/// Monitors macOS battery power, Low Power Mode, fullscreen/occluded apps, and screen sleep/lock
/// to implement Wallpaper Engine-style smart auto-pause and auto-mute rules.
final class PowerAndFocusMonitor: ObservableObject {
    static let shared = PowerAndFocusMonitor()

    @Published private(set) var isOnBattery: Bool = false
    @Published private(set) var isLowPowerMode: Bool = false
    @Published private(set) var isFullscreenAppActive: Bool = false
    @Published private(set) var isScreenSleepingOrLocked: Bool = false

    @Published private(set) var effectiveAutoPaused: Bool = false
    @Published private(set) var effectiveAutoMuted: Bool = false
    @Published private(set) var pauseReason: String? = nil

    private var timer: Timer?
    private var debounceWorkItem: DispatchWorkItem?
    private var settingsProvider: (() -> AppSettings)?
    private var observers: [NSObjectProtocol] = []

    var onStateChanged: ((_ shouldPause: Bool, _ shouldMute: Bool, _ reason: String?) -> Void)?

    private init() {}

    func start(settingsProvider: @escaping () -> AppSettings) {
        self.settingsProvider = settingsProvider
        setupNotifications()
        evaluateAll()

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.evaluateAll()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        let wsCenter = NSWorkspace.shared.notificationCenter
        let distCenter = DistributedNotificationCenter.default()
        for obs in observers {
            wsCenter.removeObserver(obs)
            NotificationCenter.default.removeObserver(obs)
            distCenter.removeObserver(obs)
        }
        observers.removeAll()
    }

    private func scheduleDebouncedEvaluate() {
        debounceWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.evaluateAll()
        }
        debounceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: work)
    }

    func evaluateAll() {
        isOnBattery = checkIsOnBattery()
        isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        isFullscreenAppActive = checkFullscreenOrOccludingApp()
        recomputeEffectiveState()
    }

    private func setupNotifications() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        let distCenter = DistributedNotificationCenter.default()

        observers.append(wsCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.isScreenSleepingOrLocked = true
            self?.recomputeEffectiveState()
        })

        observers.append(wsCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.isScreenSleepingOrLocked = false
            self?.evaluateAll()
        })

        observers.append(wsCenter.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.isScreenSleepingOrLocked = true
            self?.recomputeEffectiveState()
        })

        observers.append(wsCenter.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.isScreenSleepingOrLocked = false
            self?.evaluateAll()
        })

        observers.append(wsCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            // Debounce so playback is never paused/resumed mid-Space-transition animation!
            self?.scheduleDebouncedEvaluate()
        })

        observers.append(NotificationCenter.default.addObserver(forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.evaluateAll()
        })

        observers.append(distCenter.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            self?.isScreenSleepingOrLocked = true
            self?.recomputeEffectiveState()
        })

        observers.append(distCenter.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.isScreenSleepingOrLocked = false
            self?.evaluateAll()
        })
    }

    private func recomputeEffectiveState() {
        guard let settings = settingsProvider?() else { return }

        var shouldPause = settings.isManuallyPaused
        var shouldMute = settings.isGloballyMuted
        var reason: String? = settings.isManuallyPaused ? "Paused manually" : nil

        if isScreenSleepingOrLocked && settings.pauseWhenScreenLocked {
            shouldPause = true
            reason = reason ?? "Screen locked / asleep"
        }

        if isLowPowerMode {
            switch settings.onLowPowerMode {
            case .pause:
                shouldPause = true
                reason = reason ?? "Low Power Mode"
            case .muteOnly:
                shouldMute = true
            case .keepRunning:
                break
            }
        }

        if isOnBattery {
            switch settings.onBatteryPower {
            case .pause:
                shouldPause = true
                reason = reason ?? "Running on Battery"
            case .muteOnly:
                shouldMute = true
            case .keepRunning:
                break
            }
        }

        if isFullscreenAppActive {
            switch settings.onFullscreenApp {
            case .pause:
                shouldPause = true
                reason = reason ?? "Fullscreen app active"
            case .muteOnly:
                shouldMute = true
            case .keepRunning:
                break
            }
        }

        let changed = (shouldPause != effectiveAutoPaused) || (shouldMute != effectiveAutoMuted) || (reason != pauseReason)
        effectiveAutoPaused = shouldPause
        effectiveAutoMuted = shouldMute
        pauseReason = reason

        if changed {
            onStateChanged?(shouldPause, shouldMute, reason)
        }
    }

    private func checkIsOnBattery() -> Bool {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef],
              !sources.isEmpty else {
            return false
        }
        for source in sources {
            if let info = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
               let state = info[kIOPSPowerSourceStateKey] as? String {
                if state == kIOPSBatteryPowerValue {
                    return true
                }
            }
        }
        return false
    }

    private func checkFullscreenOrOccludingApp() -> Bool {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else { return false }
        let ignoredBundles: Set<String> = [
            Bundle.main.bundleIdentifier ?? "",
            "com.apple.finder",
            "com.apple.dock",
            "com.apple.WindowManager",
            "com.apple.controlcenter",
            "com.apple.notificationcenterui",
            "com.apple.Spotlight",
            "com.apple.loginwindow"
        ]
        if let bid = frontApp.bundleIdentifier, ignoredBundles.contains(bid) {
            return false
        }

        let pid = frontApp.processIdentifier
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }

        let screens = NSScreen.screens
        for info in windowList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t, ownerPID == pid,
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let w = boundsDict["Width"], let h = boundsDict["Height"] else {
                continue
            }

            // Detect native macOS fullscreen window covering full screen bounds
            for screen in screens {
                if w >= screen.frame.width - 2 && h >= screen.frame.height - 2 {
                    return true
                }
            }
        }
        return false
    }
}
