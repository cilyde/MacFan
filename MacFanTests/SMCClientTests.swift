import XCTest
@testable import MacFanCore

final class SMCClientTests: XCTestCase {
    func testSMCKeyDataStructIsExactly80Bytes() {
        XCTAssertEqual(MemoryLayout<SMCKeyData_t>.size, 80)
        XCTAssertEqual(MemoryLayout<SMCKeyData_t>.stride, 80)
    }

    func testFloat32RoundTrip() {
        let values = [1200.0, 2450.5, 5800.0]
        for val in values {
            let encoded = SMCCodec.encodeFloat32(val)
            XCTAssertEqual(encoded.count, 4)
            let decoded = SMCCodec.decodeFloat32(encoded)
            XCTAssertNotNil(decoded)
            XCTAssertEqual(decoded!, val, accuracy: 0.01)
        }
    }

    func testFPE2RoundTrip() {
        let values = [1200.0, 2450.25, 5800.75]
        for val in values {
            let encoded = SMCCodec.encodeFPE2(val)
            XCTAssertEqual(encoded.count, 2)
            let decoded = SMCCodec.decodeFPE2(encoded)
            XCTAssertNotNil(decoded)
            XCTAssertEqual(decoded!, val, accuracy: 0.25)
        }
    }

    func testFourCCRoundTrip() {
        let keys = ["FNum", "F0Ac", "F0Tg", "FS! "]
        for key in keys {
            let code = SMCCodec.fourCC(key)
            XCTAssertEqual(SMCCodec.string(fromFourCC: code), key)
        }
    }
}
