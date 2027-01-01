import Foundation
import MacFanCore
import Observation

public enum HelperStatus: Equatable, Sendable {
    case checking
    case connected
    case notInstalled
    case installing
    case error(String)

    public var isConnected: Bool {
        self == .connected
    }

    public var label: String {
        switch self {
        case .checking: return "Checking…"
        case .connected: return "Ready"
        case .notInstalled: return "Turn On"
        case .installing: return "Setting up…"
        case .error: return "Needs Setup"
        }
    }
}

@MainActor
@Observable
public final class HelperManager {
    public private(set) var status: HelperStatus = .checking
    private var connection: NSXPCConnection?

    public init() {}

    public func checkConnection() {
        status = .checking
        let conn = ensureConnection()
        Self.performVersionCheck(on: conn) { [weak self] isConnected in
            Task { @MainActor in
                self?.status = isConnected ? .connected : .notInstalled
            }
        }
    }

    nonisolated private static func performVersionCheck(
        on conn: NSXPCConnection,
        completion: @escaping @Sendable (Bool) -> Void
    ) {
        let proxy = conn.remoteObjectProxyWithErrorHandler { _ in
            completion(false)
        } as? MacFanHelperProtocol

        guard let proxy else {
            completion(false)
            return
        }

        proxy.getVersion { version in
            completion(version == kMacFanHelperVersion)
        }
    }

    public func setFanManual(index: Int, targetRPM: Double) {
        guard status == .connected else { return }
        let conn = ensureConnection()
        Self.performSetFanManual(on: conn, index: index, targetRPM: targetRPM) { [weak self] errorMsg in
            if let errorMsg {
                Task { @MainActor in
                    self?.status = .error(errorMsg)
                }
            }
        }
    }

    nonisolated private static func performSetFanManual(
        on conn: NSXPCConnection,
        index: Int,
        targetRPM: Double,
        onError: @escaping @Sendable (String?) -> Void
    ) {
        let proxy = conn.remoteObjectProxyWithErrorHandler { error in
            onError(error.localizedDescription)
        } as? MacFanHelperProtocol
        proxy?.setFanManual(fanIndex: index, targetRPM: targetRPM) { _, _ in }
    }

    public func setFanAuto(index: Int) {
        guard status == .connected else { return }
        let conn = ensureConnection()
        Self.performSetFanAuto(on: conn, index: index)
    }

    nonisolated private static func performSetFanAuto(on conn: NSXPCConnection, index: Int) {
        let proxy = conn.remoteObjectProxyWithErrorHandler { _ in } as? MacFanHelperProtocol
        proxy?.setFanAuto(fanIndex: index) { _, _ in }
    }

    public func restoreAllAuto() {
        guard status == .connected else { return }
        let conn = ensureConnection()
        Self.performRestoreAllAuto(on: conn)
    }

    nonisolated private static func performRestoreAllAuto(on conn: NSXPCConnection) {
        let proxy = conn.remoteObjectProxyWithErrorHandler { _ in } as? MacFanHelperProtocol
        proxy?.restoreAllAuto { _, _ in }
    }

    public func sendHeartbeat() {
        guard status == .connected else { return }
        let conn = ensureConnection()
        Self.performHeartbeat(on: conn)
    }

    nonisolated private static func performHeartbeat(on conn: NSXPCConnection) {
        let proxy = conn.remoteObjectProxyWithErrorHandler { _ in } as? MacFanHelperProtocol
        proxy?.heartbeat {}
    }

    /// Installs MacFanHelper into /Library/PrivilegedHelperTools and bootstraps LaunchDaemon via macOS admin prompt.
    public func installHelper() {
        status = .installing

        guard let helperBinaryURL = locateBundledHelper() else {
            status = .error("Bundled MacFanHelper binary not found")
            return
        }

        let installPath = "/Library/PrivilegedHelperTools/\(kMacFanHelperMachServiceName)"
        let plistPath = "/Library/LaunchDaemons/\(kMacFanHelperMachServiceName).plist"
        let plistContent = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(kMacFanHelperMachServiceName)</string>
            <key>MachServices</key>
            <dict>
                <key>\(kMacFanHelperMachServiceName)</key>
                <true/>
            </dict>
            <key>ProgramArguments</key>
            <array>
                <string>\(installPath)</string>
            </array>
            <key>RunAtLoad</key>
            <false/>
        </dict>
        </plist>
        """

        let escapedSrc = helperBinaryURL.path.replacingOccurrences(of: "'", with: "'\\''")
        let tempPlist = FileManager.default.temporaryDirectory.appendingPathComponent("\(kMacFanHelperMachServiceName).plist")
        do {
            try plistContent.write(to: tempPlist, atomically: true, encoding: .utf8)
        } catch {
            status = .error(error.localizedDescription)
            return
        }
        let escapedPlist = tempPlist.path.replacingOccurrences(of: "'", with: "'\\''")

        let shellCmd = """
        mkdir -p /Library/PrivilegedHelperTools && \
        cp -f '\(escapedSrc)' '\(installPath)' && \
        chown root:wheel '\(installPath)' && \
        chmod 755 '\(installPath)' && \
        cp -f '\(escapedPlist)' '\(plistPath)' && \
        chown root:wheel '\(plistPath)' && \
        chmod 644 '\(plistPath)' && \
        launchctl bootout system/\(kMacFanHelperMachServiceName) 2>/dev/null || true && \
        launchctl bootstrap system '\(plistPath)'
        """

        let appleScriptSource = "do shell script \"\(shellCmd.replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges"

        Task {
            let errorMessage: String? = await Task.detached {
                var errorInfo: NSDictionary?
                let script = NSAppleScript(source: appleScriptSource)
                _ = script?.executeAndReturnError(&errorInfo)
                try? FileManager.default.removeItem(at: tempPlist)
                if let errorInfo {
                    return (errorInfo[NSAppleScript.errorMessage] as? String) ?? "Authorization cancelled"
                }
                return nil
            }.value

            if let errorMessage {
                self.status = .error(errorMessage)
            } else {
                self.connection?.invalidate()
                self.connection = nil
                self.checkConnection()
            }
        }
    }

    private func locateBundledHelper() -> URL? {
        if let aux = Bundle.main.url(forAuxiliaryExecutable: kMacFanHelperMachServiceName) {
            return aux
        }
        let launchServices = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Library/LaunchServices/\(kMacFanHelperMachServiceName)")
        if FileManager.default.fileExists(atPath: launchServices.path) {
            return launchServices
        }
        let macosDir = Bundle.main.bundleURL
            .appendingPathComponent("Contents/MacOS/\(kMacFanHelperMachServiceName)")
        if FileManager.default.fileExists(atPath: macosDir.path) {
            return macosDir
        }
        return nil
    }

    private func ensureConnection() -> NSXPCConnection {
        if let connection { return connection }
        let conn = Self.makeConnection { [weak self] in
            Task { @MainActor in
                self?.connection = nil
            }
        }
        connection = conn
        return conn
    }

    nonisolated private static func makeConnection(onInvalidate: @escaping @Sendable () -> Void) -> NSXPCConnection {
        let conn = NSXPCConnection(machServiceName: kMacFanHelperMachServiceName, options: .privileged)
        conn.remoteObjectInterface = NSXPCInterface(with: MacFanHelperProtocol.self)
        conn.invalidationHandler = onInvalidate
        conn.resume()
        return conn
    }
}
