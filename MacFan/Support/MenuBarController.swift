import AppKit
import MacFanCore
import Observation
import SwiftUI

@MainActor
public final class MenuBarController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let engine: FanControlEngine
    private let renderPolicy: RenderPolicy
    private let openSettingsAction: () -> Void

    private var lastRenderedLoadBucket: Int = -999
    private var dialImageCache: [Int: NSImage] = [:]
    private var dialAnimationTask: Task<Void, Never>?
    private var hasInitialRender = false
    private var displayedLoad: Double = 0.0
    private var targetLoad: Double = 0.0
    private var animationStartLoad: Double = 0.0
    private var animationStartTime: CFTimeInterval = 0.0
    private static let animationDuration: CFTimeInterval = 0.45

    public init(
        engine: FanControlEngine,
        renderPolicy: RenderPolicy,
        openSettings: @escaping () -> Void
    ) {
        self.engine = engine
        self.renderPolicy = renderPolicy
        self.openSettingsAction = openSettings

        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        super.init()

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentSize = NSSize(width: 380, height: 470)

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(handleStatusClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.imagePosition = .imageLeading
        }

        refreshStatusItem()
        engine.onMenuBarNeedsUpdate = { [weak self] in
            self?.refreshStatusItem()
        }
        observeDisplaySettings()
    }

    private func makePopoverContentController() -> NSViewController {
        let controller = NSHostingController(
            rootView: PopoverView(
                engine: engine,
                renderPolicy: renderPolicy,
                onOpenSettings: { [weak self] in
                    self?.closePopover()
                    self?.openSettingsAction()
                },
                onQuit: {
                    NSApp.terminate(nil)
                }
            )
        )
        controller.sizingOptions = []
        return controller
    }

    private func observeDisplaySettings() {
        withObservationTracking {
            let settings = engine.settings
            _ = settings.mainTempSource
            _ = settings.temperatureUnit
            _ = settings.menuBarDisplay
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refreshStatusItem()
                self.observeDisplaySettings()
            }
        }
    }

    public func refreshStatusItem() {
        guard let button = statusItem.button else { return }
        let snap = engine.snapshot
        let settings = engine.settings
        let resolvedTemp = settings.mainTempSource.resolveTemperature(in: snap)
        let tempText = resolvedTemp.map { $0 > 0 ? settings.temperatureUnit.format($0) : "--" } ?? "--"
        let sourceName = settings.mainTempSource.displayName(in: snap)
        let newToolTip = "\(sourceName): \(tempText)"
        if button.toolTip != newToolTip {
            button.toolTip = newToolTip
        }

        let aggregateLoad: Double
        if snap.fans.isEmpty {
            aggregateLoad = 0.0
        } else {
            let total = snap.fans.reduce(0.0) { $0 + $1.normalizedLoad }
            aggregateLoad = min(1.0, max(0.0, total / Double(snap.fans.count)))
        }

        let rpmText: String
        if let firstFan = snap.fans.first {
            rpmText = "\(Int(firstFan.actualRPM.rounded())) rpm"
        } else {
            rpmText = "No Fan"
        }

        switch settings.menuBarDisplay {
        case .tempAndRPM:
            updateDial(to: aggregateLoad, on: button)
            let title = " \(tempText)"
            if button.title != title { button.title = title }
        case .tempOnly:
            dialAnimationTask?.cancel()
            dialAnimationTask = nil
            if button.image != nil { button.image = nil }
            if button.title != tempText { button.title = tempText }
        case .rpmOnly:
            updateDial(to: aggregateLoad, on: button)
            let title = " \(rpmText)"
            if button.title != title { button.title = title }
        case .iconOnly:
            updateDial(to: aggregateLoad, on: button)
            if !button.title.isEmpty { button.title = "" }
        }
    }

    private func updateDial(to nextLoad: Double, on button: NSStatusBarButton) {
        let clamped = min(1.0, max(0.0, nextLoad))
        let nextBucket = Int((clamped * 40.0).rounded())

        if !hasInitialRender
            || !renderPolicy.isPopoverVisible
            || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            || renderPolicy.isScreenLocked
            || abs(clamped - targetLoad) <= 0.12 {
            if hasInitialRender && nextBucket == lastRenderedLoadBucket && button.image != nil {
                targetLoad = clamped
                displayedLoad = clamped
                return
            }
            hasInitialRender = true
            dialAnimationTask?.cancel()
            dialAnimationTask = nil
            targetLoad = clamped
            displayedLoad = clamped
            button.image = dialImage(for: clamped)
            return
        }

        if abs(clamped - targetLoad) <= 0.025 {
            if button.image == nil {
                button.image = dialImage(for: displayedLoad)
            }
            return
        }

        targetLoad = clamped
        animationStartLoad = displayedLoad
        animationStartTime = CACurrentMediaTime()
        dialAnimationTask?.cancel()

        dialAnimationTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, let currentButton = self.statusItem.button else { return }
                let elapsed = CACurrentMediaTime() - self.animationStartTime
                let progress = min(1.0, max(0.0, elapsed / Self.animationDuration))
                // Smooth cubic ease-out
                let eased = 1.0 - pow(1.0 - progress, 3.0)
                let nextDisplayed = self.animationStartLoad + (self.targetLoad - self.animationStartLoad) * eased
                self.displayedLoad = nextDisplayed
                let bucket = Int((nextDisplayed * 40.0).rounded())
                if bucket != self.lastRenderedLoadBucket || currentButton.image == nil {
                    currentButton.image = self.dialImage(for: nextDisplayed)
                }

                if progress >= 1.0 {
                    self.dialAnimationTask = nil
                    return
                }
                try? await Task.sleep(for: .milliseconds(66))
            }
        }
    }

    private func dialImage(for aggregateLoad: Double) -> NSImage {
        let clamped = min(1.0, max(0.0, aggregateLoad))
        let loadBucket = Int((clamped * 40.0).rounded())
        lastRenderedLoadBucket = loadBucket
        if let cached = dialImageCache[loadBucket] {
            return cached
        }
        let image = Self.drawFanPowerDialIcon(load: Double(loadBucket) / 40.0)
        dialImageCache[loadBucket] = image
        return image
    }

    @objc private func handleStatusClick(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            showContextMenu(from: sender)
            return
        }
        togglePopover(sender)
    }

    public func togglePopover(_ sender: AnyObject? = nil) {
        if popover.isShown {
            closePopover()
        } else if let button = statusItem.button {
            engine.syncHistoryForVisiblePopover()
            if popover.contentViewController == nil {
                popover.contentViewController = makePopoverContentController()
            }
            renderPolicy.setPopoverVisible(true)
            engine.rescheduleTimer()
            engine.pollNow()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    public func closePopover() {
        popover.performClose(nil)
    }

    public func popoverDidClose(_ notification: Notification) {
        renderPolicy.setPopoverVisible(false)
        engine.rescheduleTimer()
        popover.contentViewController = nil
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()
        for preset in [FanPreset.auto, .proactiveCool, .extraUmph, .maxBlast] {
            let item = NSMenuItem(
                title: preset.displayName,
                action: #selector(selectPresetMenuItem(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = preset.rawValue
            item.state = engine.settings.activePreset == preset ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettingsMenuItem), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        let quitItem = NSMenuItem(title: "Quit MacFan", action: #selector(quitMenuItem), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func selectPresetMenuItem(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = FanPreset(rawValue: raw) else { return }
        engine.applyPreset(preset)
        refreshStatusItem()
    }

    @objc private func openSettingsMenuItem() {
        openSettingsAction()
    }

    @objc private func quitMenuItem() {
        NSApp.terminate(nil)
    }

    nonisolated private static func drawFanPowerDialIcon(load: Double) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let radius: CGFloat = 6.5
            let lineWidth: CGFloat = 2.3

            // Background track
            NSColor.labelColor.withAlphaComponent(0.22).setStroke()
            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
            track.lineWidth = lineWidth
            track.stroke()

            // Gradient arc aggregating all fans' push (cyan -> orange -> red)
            let clamped = min(1.0, max(0.0, load))
            guard clamped > 0.005 else {
                // Idle subtle indicator dot at 12 o'clock
                let dotR: CGFloat = 1.2
                let dotCenter = NSPoint(x: center.x, y: center.y + radius)
                NSColor.systemCyan.withAlphaComponent(0.75).setFill()
                NSBezierPath(ovalIn: NSRect(
                    x: dotCenter.x - dotR,
                    y: dotCenter.y - dotR,
                    width: dotR * 2,
                    height: dotR * 2
                )).fill()
                return true
            }

            let segments = max(8, Int((clamped * 48.0).rounded()))
            let totalSweep: CGFloat = CGFloat(clamped * 360.0)
            let startBase: CGFloat = 90.0

            for i in 0..<segments {
                let t0 = CGFloat(i) / CGFloat(segments)
                let t1 = CGFloat(i + 1) / CGFloat(segments)
                let a0 = startBase - t0 * totalSweep
                let a1 = startBase - min(1.0, t1 + 0.015) * totalSweep
                let colorProgress = Double(t0) * clamped
                let segColor = interpolatedGradientColor(at: colorProgress)

                segColor.setStroke()
                let seg = NSBezierPath()
                seg.appendArc(withCenter: center, radius: radius, startAngle: a0, endAngle: a1, clockwise: true)
                seg.lineWidth = lineWidth
                seg.lineCapStyle = (i == 0 || i == segments - 1) ? .round : .butt
                seg.stroke()
            }

            return true
        }
        image.isTemplate = false
        return image
    }

    nonisolated private static func interpolatedGradientColor(at progress: Double) -> NSColor {
        let p = min(1.0, max(0.0, progress))
        // Cilyde thermal spectrum: Cyan (#4ad7ff) -> Lime (#c6ff4a) -> Pink (#ff3b6b)
        let c1 = (r: 0x4A / 255.0, g: 0xD7 / 255.0, b: 0xFF / 255.0)
        let c2 = (r: 0xC6 / 255.0, g: 0xFF / 255.0, b: 0x4A / 255.0)
        let c3 = (r: 0xFF / 255.0, g: 0x3B / 255.0, b: 0x6B / 255.0)

        let (r, g, b): (Double, Double, Double)
        if p < 0.5 {
            let t = p / 0.5
            r = c1.r + (c2.r - c1.r) * t
            g = c1.g + (c2.g - c1.g) * t
            b = c1.b + (c2.b - c1.b) * t
        } else {
            let t = (p - 0.5) / 0.5
            r = c2.r + (c3.r - c2.r) * t
            g = c2.g + (c3.g - c2.g) * t
            b = c2.b + (c3.b - c2.b) * t
        }
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }
}
