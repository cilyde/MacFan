import AppKit
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    public let settings = AppSettings()
    public let helper = HelperManager()
    public let renderPolicy = RenderPolicy()
    public lazy var engine = FanControlEngine(settings: settings, helper: helper, renderPolicy: renderPolicy)

    private var menuBarController: MenuBarController?
    private var settingsWindow: NSWindow?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        menuBarController = MenuBarController(
            engine: engine,
            renderPolicy: renderPolicy,
            openSettings: { [weak self] in
                self?.showSettingsWindow()
            }
        )

        let wsCenter = NSWorkspace.shared.notificationCenter
        wsCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.engine.handleWillSleep()
            }
        }
        wsCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.engine.handleDidWake()
            }
        }
        wsCenter.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.renderPolicy.setScreenLocked(true)
            }
        }
        wsCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.renderPolicy.setScreenLocked(false)
            }
        }

        engine.start()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        engine.stop()
    }

    public func showSettingsWindow() {
        if let settingsWindow {
            settingsWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        var resizeHandler: ((CGSize) -> Void)?
        let view = SettingsView(engine: engine) { newSize in
            resizeHandler?(newSize)
        }
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = []
        let window = NSWindow(contentViewController: hosting)
        window.title = "MacFan Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 380, height: 410))
        window.center()

        resizeHandler = { [weak window] newSize in
            guard let window else { return }
            let target = NSSize(
                width: max(380, newSize.width.rounded()),
                height: max(200, newSize.height.rounded())
            )
            DispatchQueue.main.async {
                let current = window.contentLayoutRect.size
                guard abs(current.width - target.width) > 1.0
                    || abs(current.height - target.height) > 1.0 else {
                    return
                }
                var frame = window.frame
                let newFrameSize = window.frameRect(forContentRect: NSRect(origin: .zero, size: target)).size
                frame.origin.y -= (newFrameSize.height - frame.size.height)
                frame.size = newFrameSize
                window.setFrame(frame, display: true, animate: false)
            }
        }

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.settingsWindow = window
    }
}
