import CoreGraphics
import Foundation
import IOKit
import SharplyCore

/// Finds the monitor-control line for a display on Apple silicon. The functions are not public,
/// so they are looked up at run time; if any is missing the controls just stay hidden.
@MainActor
enum AppleSiliconDDC {
    fileprivate typealias CreateService = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    fileprivate typealias Transfer = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private typealias DisplayDetails = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?

    private static let ioKit = "/System/Library/Frameworks/IOKit.framework/IOKit"
    private static let coreDisplay = "/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay"

    static func port(for display: DisplayID) -> DDCPort? {
        guard CGDisplayIsBuiltin(display) == 0,
              let create: CreateService = symbol("IOAVServiceCreateWithService", in: ioKit),
              let read: Transfer = symbol("IOAVServiceReadI2C", in: ioKit),
              let write: Transfer = symbol("IOAVServiceWriteI2C", in: ioKit),
              let details: DisplayDetails = symbol("CoreDisplay_DisplayCreateInfoDictionary", in: coreDisplay),
              let info = details(display)?.takeRetainedValue() as? [String: Any],
              let location = info["IODisplayLocation"] as? String,
              let entry = externalService(below: location)
        else { return nil }
        defer { IOObjectRelease(entry) }
        guard let service = create(kCFAllocatorDefault, entry)?.takeRetainedValue() else { return nil }
        return Port(service: service, readBytes: read, writeBytes: write)
    }

    /// The registry lists each display's frame buffer, then the services that belong to it. Only an
    /// exact match on the frame buffer counts: guessing could change the wrong monitor.
    private static func externalService(below location: String) -> io_service_t? {
        var iterator: io_iterator_t = 0
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        guard IORegistryEntryCreateIterator(
            root, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }

        var isInside = false
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            let name = name(of: entry)
            if name == "AppleCLCD2" || name == "IOMobileFramebufferShim" {
                isInside = IORegistryEntryCopyPath(entry, kIOServicePlane)?.takeRetainedValue() as String? == location
            } else if isInside, name == "DCPAVServiceProxy",
                      IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?
                      .takeRetainedValue() as? String == "External" {
                return entry
            }
            IOObjectRelease(entry)
        }
        return nil
    }

    private static func name(of entry: io_service_t) -> String {
        var buffer = [CChar](repeating: 0, count: 128)
        guard IORegistryEntryGetName(entry, &buffer) == KERN_SUCCESS else { return "" }
        return String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }

    private static func symbol<Function>(_ name: String, in library: String) -> Function? {
        guard let handle = dlopen(library, RTLD_LAZY), let address = dlsym(handle, name) else { return nil }
        return unsafeBitCast(address, to: Function.self)
    }

    /// Only used from the serial queue of the link that owns it.
    private struct Port: DDCPort, @unchecked Sendable {
        private static let chip: UInt32 = 0x37
        private static let host: UInt32 = 0x51

        let service: CFTypeRef
        let readBytes: Transfer
        let writeBytes: Transfer

        func write(_ bytes: [UInt8]) -> Bool {
            var bytes = bytes
            return writeBytes(service, Self.chip, Self.host, &bytes, UInt32(bytes.count)) == kIOReturnSuccess
        }

        func read(count: Int) -> [UInt8]? {
            var bytes = [UInt8](repeating: 0, count: count)
            guard readBytes(service, Self.chip, 0, &bytes, UInt32(count)) == kIOReturnSuccess else { return nil }
            return bytes
        }
    }
}
