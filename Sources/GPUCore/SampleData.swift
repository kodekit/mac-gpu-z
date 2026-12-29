import Foundation

/// Made-up machines for interface work and tests on Macs without a supported card. They run through
/// the same parsing as real hardware, and the app labels them as sample data wherever they appear.
public enum SampleData: String, CaseIterable, Sendable {
    case nvidia, amd, dual

    public var system: SystemInfo {
        SystemInfo(osVersion: "26.7.3", osBuild: "25G342", model: "MacPro7,1", cpu: "Sample Intel CPU", architecture: "x86_64",
                   hardwareDecoders: ["H.264": true, "HEVC": true, "VP9": false, "AV1": false], moltenVKInstalled: false)
    }

    public var gpus: [GPURecord] {
        switch self {
        case .dual: return Self.nvidia.gpus + Self.amd.gpus
        case .nvidia:
            // An RTX A2000 as macOS 26 sees it: enumerated on the PCI bus, with no driver attached.
            let properties = Self.pci(vendor: 0x10de, device: 0x2531, subvendor: 0x10de, subdevice: 0x151d, revision: 0xa1,
                                      capability: 4 | 16 << 4, status: 1 | 16 << 4)
            return [GPURecord(id: 1, pci: PCIInfo(properties: properties))]
        case .amd:
            var properties = Self.pci(vendor: 0x1002, device: 0x73bf, subvendor: 0x1da2, subdevice: 0xe439, revision: 0xc1,
                                      capability: 4 | 16 << 4, status: 4 | 16 << 4)
            properties["VRAM,totalMB"] = 16384
            properties["ATY,Rom#"] = Data("113-SAMPLE-000\0".utf8)
            let bridge = Self.pci(vendor: 0x1002, device: 0x1478, subvendor: 0, subdevice: 0, revision: 0xc1,
                                  capability: 4 | 16 << 4, status: 3 | 16 << 4, classCode: 0x060400)
            let metal = MetalInfo(name: "AMD Radeon RX 6800 XT", registryID: 3, families: ["Common 1", "Common 2", "Common 3", "Mac 2", "Metal 3"],
                                  version: "Metal 3", supportsRayTracing: true, supportsMeshShaders: true, workingSetBytes: 16 << 30,
                                  maxBufferBytes: 4 << 30, isRemovable: false, isLowPower: false, hasUnifiedMemory: false)
            return [GPURecord(id: 2, pci: PCIInfo(properties: properties, ancestors: [bridge]),
                              driver: DriverInfo(bundleID: "com.apple.kext.AMDRadeonX6000", version: "Sample"),
                              metal: metal, openCLVersion: "OpenCL 1.2")]
        }
    }

    /// Like the real thing, only the card with a driver reports sensors.
    public func sources(for gpu: GPURecord) -> [SensorSource] { gpu.driver == nil ? [] : [SampleSensorSource()] }

    private static func pci(vendor: UInt32, device: UInt32, subvendor: UInt32, subdevice: UInt32, revision: UInt32,
                            capability: Int, status: Int, classCode: UInt32 = 0x030000) -> [String: Any] {
        func data(_ value: UInt32) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        return ["vendor-id": data(vendor), "device-id": data(device), "subsystem-vendor-id": data(subvendor),
                "subsystem-id": data(subdevice), "revision-id": data(revision), "class-code": data(classCode),
                "pcidebug": "3:0:0", "IOPCIExpressLinkCapabilities": capability, "IOPCIExpressLinkStatus": status]
    }
}

/// A repeating load curve in the shape of a driver's `PerformanceStatistics` dictionary.
final class SampleSensorSource: SensorSource {
    let name = "Sample data"
    private var step = 0.0

    func read() -> SensorValues {
        step += 1
        let load = 50 + 38 * sin(step / 9) + 8 * sin(step / 2.3)
        return DriverSensorSource.parse([
            "Device Utilization %": load, "Temperature(C)": 52 + load / 5, "Core Clock(MHz)": 900 + load * 13,
            "Memory Clock(MHz)": 2000, "Total Power(W)": 40 + load * 2.1, "Fan Speed(RPM)": 700 + load * 9,
            "Fan Speed(%)": 20 + load / 4, "vramUsedBytes": (3000 + load * 20) * 1_048_576,
            "vramFreeBytes": (13384 - load * 20) * 1_048_576,
        ])
    }
}
