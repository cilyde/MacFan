import Foundation

public let kMacFanHelperMachServiceName = "com.mohamed.MacFanHelper"
public let kMacFanHelperVersion = "1.0.0"

@objc public protocol MacFanHelperProtocol {
    func getVersion(reply: @escaping @Sendable (String) -> Void)
    func setFanManual(fanIndex: Int, targetRPM: Double, reply: @escaping @Sendable (Bool, String?) -> Void)
    func setFanAuto(fanIndex: Int, reply: @escaping @Sendable (Bool, String?) -> Void)
    func restoreAllAuto(reply: @escaping @Sendable (Bool, String?) -> Void)
    func heartbeat(reply: @escaping @Sendable () -> Void)
}
