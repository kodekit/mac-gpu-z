import Foundation

public struct PCILink: Equatable, Sendable {
    public let generation: Int
    public let width: Int

    /// Decodes the speed (bits 0-3) and width (bits 4-9) shared by the PCIe Link Capabilities and
    /// Link Status registers. Returns nil for an empty or reserved value.
    public init?(register: Int) {
        let speed = register & 0xf, lanes = (register >> 4) & 0x3f
        guard (1...6).contains(speed), lanes > 0 else { return nil }
        generation = speed
        width = lanes
    }
}

/// Values the PCI family publishes in the I/O Registry for one device.
public struct PCIInfo: Equatable, Sendable {
    public let vendorID, deviceID, subsystemVendorID, subsystemID: UInt16
    public let revision: UInt8
    public let classCode: UInt32
    public let location: String?
    public let model: String?
    public let vramBytes: UInt64?
    public let firmwareVersion: String?
    public let firmwareImage: Data?
    public let linkCapability: PCILink?
    public let linkStatus: PCILink?

    /// - Parameters:
    ///   - properties: the display device's own registry properties.
    ///   - ancestors: its parent PCI devices, nearest first.
    public init?(properties: [String: Any], ancestors: [[String: Any]] = []) {
        guard let vendor = Self.integer(properties["vendor-id"]), let device = Self.integer(properties["device-id"]),
              let classCode = Self.integer(properties["class-code"]) else { return nil }
        vendorID = UInt16(truncatingIfNeeded: vendor)
        deviceID = UInt16(truncatingIfNeeded: device)
        self.classCode = UInt32(truncatingIfNeeded: classCode)
        subsystemVendorID = UInt16(truncatingIfNeeded: Self.integer(properties["subsystem-vendor-id"]) ?? 0)
        subsystemID = UInt16(truncatingIfNeeded: Self.integer(properties["subsystem-id"]) ?? 0)
        revision = UInt8(truncatingIfNeeded: Self.integer(properties["revision-id"]) ?? 0)
        location = Self.string(properties["pcidebug"])
        model = Self.string(properties["model"])
        vramBytes = Self.integer(properties["VRAM,totalMB"]).map { UInt64($0) << 20 }
        firmwareVersion = Self.string(properties["ATY,Rom#"]) ?? Self.string(properties["rom-revision"])
        firmwareImage = properties["ATY,bin_image"] as? Data

        // Recent Radeon cards carry their own PCIe switch, so the GPU function only describes the
        // on-card link. The slot link belongs to the outermost AMD bridge.
        var slotDevice = properties
        if vendorID == Vendor.amd.rawValue {
            for parent in ancestors {
                guard Self.integer(parent["vendor-id"]).map({ $0 & 0xffff }) == Int(Vendor.amd.rawValue),
                      Self.integer(parent["class-code"]).map({ $0 >> 8 }) == 0x0604 else { break }
                slotDevice = parent
            }
        }
        linkCapability = Self.integer(slotDevice["IOPCIExpressLinkCapabilities"]).flatMap(PCILink.init(register:))
        linkStatus = Self.integer(slotDevice["IOPCIExpressLinkStatus"]).flatMap(PCILink.init(register:))
    }

    public var isDisplay: Bool { classCode >> 16 == 0x03 }

    /// Registry numbers appear either as numbers or as little-endian data.
    static func integer(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        guard let data = value as? Data, !data.isEmpty, data.count <= 8 else { return nil }
        return Int(truncatingIfNeeded: data.reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
    }

    static func string(_ value: Any?) -> String? {
        let text = (value as? String) ?? (value as? Data).flatMap { String(data: $0.prefix { $0 != 0 }, encoding: .utf8) }
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}

public enum Vendor: UInt16, Sendable {
    case amd = 0x1002, nvidia = 0x10de, intel = 0x8086

    public var name: String {
        switch self {
        case .amd: "AMD"
        case .nvidia: "NVIDIA"
        case .intel: "Intel"
        }
    }
}

/// Card makers, from the vendor section of pci.ids.
func subsystemVendorName(_ id: UInt16) -> String? {
    let names: [UInt16: String] = [
        0x1002: "AMD", 0x1028: "Dell", 0x103c: "HP", 0x1043: "ASUS", 0x106b: "Apple", 0x10de: "NVIDIA",
        0x1458: "Gigabyte", 0x1462: "MSI", 0x148c: "PowerColor", 0x1569: "Palit", 0x1682: "XFX",
        0x174b: "Sapphire", 0x17aa: "Lenovo", 0x1849: "ASRock", 0x196e: "PNY", 0x19da: "Zotac",
        0x1da2: "Sapphire", 0x3842: "EVGA",
    ]
    return names[id]
}

/// Walks the images in a PCI expansion ROM (PCI Firmware Specification, code type 3 is UEFI).
public enum OptionROM {
    /// true when a UEFI image is present, nil when the data is not a complete ROM and so proves nothing.
    public static func hasUEFI(_ data: Data) -> Bool? {
        let bytes = [UInt8](data)
        func word(_ at: Int) -> Int? { at + 1 < bytes.count ? Int(bytes[at]) | Int(bytes[at + 1]) << 8 : nil }
        var base = 0
        while word(base) == 0xaa55, let pointer = word(base + 0x18) {
            let pcir = base + pointer
            guard pcir + 0x15 < bytes.count, bytes[pcir..<pcir + 4].elementsEqual("PCIR".utf8),
                  let blocks = word(pcir + 0x10), blocks > 0 else { return nil }
            if bytes[pcir + 0x14] == 3 { return true }
            if bytes[pcir + 0x15] & 0x80 != 0 { return false }
            base += blocks * 512
        }
        return nil
    }
}
