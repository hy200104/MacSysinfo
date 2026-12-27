import Foundation
import CSMC

/// Read-only view of the sensors this app needs.
/// Implementations must be safe to call from the main thread once per second.
public protocol SMCReading: AnyObject {
    func readFloat(_ key: String) -> Float?
    func readU8(_ key: String) -> UInt8?
    func readS16(_ key: String) -> Int16?
    func readU16(_ key: String) -> UInt16?
}

/// Talks to the built-in AppleSMC IOKit service.
/// All values stay in memory; no SMC writes are issued.
public final class AppleSMCReader: SMCReading {
    private let handle: OpaquePointer?

    public init() {
        self.handle = smc_open()
    }

    deinit {
        if let handle = handle {
            smc_close(handle)
        }
    }

    public func readFloat(_ key: String) -> Float? {
        guard let handle = handle else { return nil }
        var value: Float = 0
        let status = key.withCString { smc_read_float(handle, $0, &value) }
        return status == 0 ? value : nil
    }

    public func readU8(_ key: String) -> UInt8? {
        guard let handle = handle else { return nil }
        var value: UInt8 = 0
        let status = key.withCString { smc_read_u8(handle, $0, &value) }
        return status == 0 ? value : nil
    }

    public func readS16(_ key: String) -> Int16? {
        guard let handle = handle else { return nil }
        var value: Int16 = 0
        let status = key.withCString { smc_read_s16(handle, $0, &value) }
        return status == 0 ? value : nil
    }

    public func readU16(_ key: String) -> UInt16? {
        guard let handle = handle else { return nil }
        var value: UInt16 = 0
        let status = key.withCString { smc_read_u16(handle, $0, &value) }
        return status == 0 ? value : nil
    }
}
