import Foundation
import IOKit

/// Thin wrappers over the I/O Registry C API.
enum Registry {
    struct Entry {
        let id: UInt64
        let properties: [String: Any]
    }

    /// The caller releases every returned service.
    static func services(matching className: String) -> [io_service_t] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var services: [io_service_t] = []
        while case let service = IOIteratorNext(iterator), service != 0 { services.append(service) }
        return services
    }

    static func id(of entry: io_registry_entry_t) -> UInt64 {
        var id: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(entry, &id)
        return id
    }

    static func className(of entry: io_object_t) -> String {
        IOObjectCopyClass(entry)?.takeRetainedValue() as String? ?? "Unknown"
    }

    static func property(_ key: String, of entry: io_registry_entry_t) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    static func properties(of entry: io_registry_entry_t) -> [String: Any] {
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(entry, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS else { return [:] }
        return properties?.takeRetainedValue() as? [String: Any] ?? [:]
    }

    /// Parents of `entry` with the given class, nearest first.
    static func ancestors(of entry: io_registry_entry_t, conformingTo className: String) -> [Entry] {
        var result: [Entry] = []
        var current = entry
        IOObjectRetain(current)
        while true {
            var parent: io_registry_entry_t = 0
            let status = IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent)
            IOObjectRelease(current)
            guard status == KERN_SUCCESS else { return result }
            if IOObjectConformsTo(parent, className) != 0 {
                result.append(Entry(id: id(of: parent), properties: properties(of: parent)))
            }
            current = parent
        }
    }
}
