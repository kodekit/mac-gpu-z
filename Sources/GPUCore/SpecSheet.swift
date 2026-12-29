import Foundation

/// Where a displayed value came from. Shown in the interface and written to every report, so a
/// value read from the machine is never confused with a published specification.
public enum DataSource: String, Codable, Sendable {
    case hardware      // PCI registers or card firmware, as recorded by macOS
    case driver        // the loaded graphics driver
    case macOS         // a macOS framework or system call
    case reference     // published specification for this exact model
    case calculated    // derived from reference values
    case unavailable

    public var isPublishedSpec: Bool { self == .reference || self == .calculated }

    public var label: String {
        switch self {
        case .hardware: "Read from the card"
        case .driver: "Reported by the driver"
        case .macOS: "Reported by macOS"
        case .reference: "Published specification for this model"
        case .calculated: "Calculated from published specifications"
        case .unavailable: "Not available"
        }
    }
}

public struct Field: Codable, Equatable, Sendable {
    public let value: String?
    public let source: DataSource
    public let note: String?

    public init(_ value: String?, _ source: DataSource, note: String? = nil) {
        self.value = value
        self.source = value == nil ? .unavailable : source
        self.note = note
    }

    public static func missing(_ note: String? = nil) -> Field { Field(nil, .unavailable, note: note) }
}

public enum FieldID: String, CaseIterable, Sendable {
    // Identification
    case name = "Name", vendor = "Manufacturer", chip = "GPU", architecture = "Architecture"
    case revision = "Revision", process = "Technology", dieSize = "Die Size"
    case transistors = "Transistors", releaseDate = "Release Date"
    case biosVersion = "BIOS Version", uefi = "UEFI", subvendor = "Subvendor"
    case deviceID = "Device ID", subsystemID = "Subsystem ID", classCode = "PCI Class", location = "PCI Location"
    // Specifications
    case shaders = "Shaders", rops = "ROPs", tmus = "TMUs"
    case rayUnits = "Ray Tracing Units", tensorCores = "Tensor Cores"
    case pixelFillrate = "Pixel Fillrate", textureFillrate = "Texture Fillrate"
    // Memory
    case memoryType = "Memory Type", memorySize = "Memory Size", busWidth = "Bus Width"
    case bandwidth = "Bandwidth", memorySpeed = "Effective Memory Speed"
    // Bus and clocks
    case busInterface = "Bus Interface"
    case defaultClock = "Default Clock", defaultMemoryClock = "Default Memory Clock", boostClock = "Boost Clock"
    // Driver
    case driver = "Driver Version", driverBundle = "Driver Bundle", metalSupport = "Metal Support"

    public var section: String {
        switch self {
        case .name, .vendor, .chip, .architecture, .revision, .process, .dieSize, .transistors, .releaseDate,
             .biosVersion, .uefi, .subvendor, .deviceID, .subsystemID, .classCode, .location: "Graphics Card"
        case .shaders, .rops, .tmus, .rayUnits, .tensorCores, .pixelFillrate, .textureFillrate: "Specifications"
        case .memoryType, .memorySize, .busWidth, .bandwidth, .memorySpeed: "Memory"
        case .busInterface, .defaultClock, .defaultMemoryClock, .boostClock: "Bus and Clocks"
        case .driver, .driverBundle, .metalSupport: "Driver"
        }
    }

    public static let sections = ["Graphics Card", "Specifications", "Memory", "Bus and Clocks", "Driver"]
}

/// A yes/no capability. `nil` means macOS gives no way to tell.
public struct Capability: Codable, Equatable, Identifiable, Sendable {
    public enum Group: String, Codable, CaseIterable, Sendable {
        case computing = "Computing", graphics = "Graphics", video = "Video decode"
    }
    public let group: Group
    public let name: String
    public let supported: Bool?
    public let note: String
    public var id: String { name }
}

public struct SpecSheet: Equatable, Sendable {
    private var fields: [FieldID: Field] = [:]
    public var capabilities: [Capability] = []

    public init() {}
    public subscript(id: FieldID) -> Field {
        get { fields[id] ?? .missing() }
        set { fields[id] = newValue }
    }
}
