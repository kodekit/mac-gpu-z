import Foundation

public struct DriverInfo: Equatable, Sendable {
    public let bundleID: String
    public let version: String?
    public init(bundleID: String, version: String?) { self.bundleID = bundleID; self.version = version }
}

public struct MetalInfo: Equatable, Sendable {
    public let name: String
    public let registryID: UInt64
    public let families: [String]
    public let version: String               // "Metal 3", or "Metal" when no Metal 3 family is supported
    public let supportsRayTracing: Bool
    public let supportsMeshShaders: Bool
    public let workingSetBytes: UInt64
    public let maxBufferBytes: UInt64
    public let isRemovable, isLowPower, hasUnifiedMemory: Bool

    public init(name: String, registryID: UInt64, families: [String], version: String, supportsRayTracing: Bool,
                supportsMeshShaders: Bool, workingSetBytes: UInt64, maxBufferBytes: UInt64,
                isRemovable: Bool, isLowPower: Bool, hasUnifiedMemory: Bool) {
        self.name = name; self.registryID = registryID; self.families = families; self.version = version
        self.supportsRayTracing = supportsRayTracing; self.supportsMeshShaders = supportsMeshShaders
        self.workingSetBytes = workingSetBytes; self.maxBufferBytes = maxBufferBytes
        self.isRemovable = isRemovable; self.isLowPower = isLowPower; self.hasUnifiedMemory = hasUnifiedMemory
    }
}

/// Everything detected about one GPU, before it is turned into display text.
public struct GPURecord: Identifiable, Equatable, Sendable {
    public let id: UInt64
    public var pci: PCIInfo?
    public var driver: DriverInfo?
    public var driverVRAMBytes: UInt64?
    public var metal: MetalInfo?
    public var openCLVersion: String?

    public init(id: UInt64, pci: PCIInfo? = nil, driver: DriverInfo? = nil, driverVRAMBytes: UInt64? = nil,
                metal: MetalInfo? = nil, openCLVersion: String? = nil) {
        self.id = id; self.pci = pci; self.driver = driver; self.driverVRAMBytes = driverVRAMBytes
        self.metal = metal; self.openCLVersion = openCLVersion
    }

    public var vendor: Vendor? { pci.flatMap { Vendor(rawValue: $0.vendorID) } }
}

/// Machine-wide facts that affect what a GPU can do.
public struct SystemInfo: Equatable, Sendable {
    public var osVersion, osBuild, model, cpu, architecture: String
    /// Codecs VideoToolbox can decode in hardware. macOS answers for the whole Mac, not per GPU.
    public var hardwareDecoders: [String: Bool]
    public var moltenVKInstalled: Bool

    public init(osVersion: String, osBuild: String, model: String, cpu: String, architecture: String,
                hardwareDecoders: [String: Bool], moltenVKInstalled: Bool) {
        self.osVersion = osVersion; self.osBuild = osBuild; self.model = model; self.cpu = cpu
        self.architecture = architecture; self.hardwareDecoders = hardwareDecoders
        self.moltenVKInstalled = moltenVKInstalled
    }
}
