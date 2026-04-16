import Foundation
import IOKit
import IOKit.hid

/// Sends the vendor-specific "switch to bitmask mode" feature/output report
/// so the ACK05 stops emitting keyboard scancodes and starts emitting
/// 32-byte vendor reports (ReportID 0xF0) on its `0xFF0A` usage page.
public enum BitmaskMode {
    public static let packet: [UInt8] = [
        0x02, 0xB0, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    ]

    public enum ActivationError: Error, Equatable {
        case setReportFailed(IOReturn)
    }

    public static func activate(on device: IOHIDDevice) throws {
        let result = packet.withUnsafeBufferPointer { ptr -> IOReturn in
            IOHIDDeviceSetReport(device,
                                 kIOHIDReportTypeOutput,
                                 CFIndex(packet[0]),
                                 ptr.baseAddress!,
                                 packet.count)
        }
        guard result == kIOReturnSuccess else {
            throw ActivationError.setReportFailed(result)
        }
    }
}
