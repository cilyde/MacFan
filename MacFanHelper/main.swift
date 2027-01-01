import Foundation
import MacFanCore

final class HelperService: NSObject, NSXPCListenerDelegate, MacFanHelperProtocol, @unchecked Sendable {
    private let smc = SMCClient()
    private let stateQueue = DispatchQueue(label: "com.mohamed.MacFanHelper.state")
    private var watchdogTimer: DispatchSourceTimer?
    private var hasManualFan = false
    private var lastActivity = Date()

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        newConnection.exportedInterface = NSXPCInterface(with: MacFanHelperProtocol.self)
        newConnection.exportedObject = self
        newConnection.invalidationHandler = { [weak self] in
            self?.checkWatchdogNow()
        }
        newConnection.resume()
        return true
    }

    func getVersion(reply: @escaping @Sendable (String) -> Void) {
        reply(kMacFanHelperVersion)
    }

    func heartbeat(reply: @escaping @Sendable () -> Void) {
        stateQueue.async {
            self.lastActivity = Date()
            reply()
        }
    }

    func setFanManual(fanIndex: Int, targetRPM: Double, reply: @escaping @Sendable (Bool, String?) -> Void) {
        stateQueue.async {
            do {
                try self.smc.setFanManual(index: fanIndex, targetRPM: targetRPM)
                self.hasManualFan = true
                self.lastActivity = Date()
                self.armWatchdogIfNeeded()
                reply(true, nil)
            } catch {
                reply(false, error.localizedDescription)
            }
        }
    }

    func setFanAuto(fanIndex: Int, reply: @escaping @Sendable (Bool, String?) -> Void) {
        stateQueue.async {
            do {
                try self.smc.setFanAuto(index: fanIndex)
                self.lastActivity = Date()
                reply(true, nil)
            } catch {
                reply(false, error.localizedDescription)
            }
        }
    }

    func restoreAllAuto(reply: @escaping @Sendable (Bool, String?) -> Void) {
        stateQueue.async {
            do {
                try self.smc.restoreAllAuto()
                self.hasManualFan = false
                self.disarmWatchdog()
                reply(true, nil)
            } catch {
                reply(false, error.localizedDescription)
            }
        }
    }

    private func armWatchdogIfNeeded() {
        guard watchdogTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: stateQueue)
        timer.schedule(deadline: .now() + 5.0, repeating: 5.0, leeway: .seconds(1))
        timer.setEventHandler { [weak self] in
            self?.evaluateWatchdog()
        }
        timer.resume()
        watchdogTimer = timer
    }

    private func disarmWatchdog() {
        watchdogTimer?.cancel()
        watchdogTimer = nil
    }

    private func checkWatchdogNow() {
        stateQueue.asyncAfter(deadline: .now() + 6.0) { [weak self] in
            self?.evaluateWatchdog()
        }
    }

    private func evaluateWatchdog() {
        guard hasManualFan else {
            disarmWatchdog()
            return
        }
        // If main app stopped heartbeating for >15s, safely hand fans back to macOS Auto
        if Date().timeIntervalSince(lastActivity) > 15.0 {
            try? smc.restoreAllAuto()
            hasManualFan = false
            disarmWatchdog()
        }
    }
}

let delegate = HelperService()
let listener = NSXPCListener(machServiceName: kMacFanHelperMachServiceName)
listener.delegate = delegate
listener.resume()
RunLoop.main.run()
