import CoreMedia
import Foundation
import IOKit
import IOKit.kext
import Metal
import OpenCL
import VideoToolbox

/// Builds `GPURecord`s from the I/O Registry, Metal and OpenCL. Needs no elevated privileges.
public enum HardwareScanner {
    public static func scan() -> [GPURecord] {
        var records = displayDevices()
        for accelerator in Registry.services(matching: "IOAccelerator") {
            attach(accelerator, to: &records)
            IOObjectRelease(accelerator)
        }
        for device in MTLCopyAllDevices() { attach(device, to: &records) }
        attachOpenCL(to: &records)
        return records
    }

    private static func displayDevices() -> [GPURecord] {
        Registry.services(matching: "IOPCIDevice").compactMap { service in
            defer { IOObjectRelease(service) }
            // Check the class code alone first: copying every property of every device is slow.
            guard let classCode = PCIInfo.integer(Registry.property("class-code", of: service)),
                  classCode >> 16 == 0x03 else { return nil }
            let ancestors = Registry.ancestors(of: service, conformingTo: "IOPCIDevice").map(\.properties)
            guard let pci = PCIInfo(properties: Registry.properties(of: service), ancestors: ancestors) else { return nil }
            return GPURecord(id: Registry.id(of: service), pci: pci)
        }
    }

    private static func attach(_ accelerator: io_service_t, to records: inout [GPURecord]) {
        let parents = Registry.ancestors(of: accelerator, conformingTo: "IOPCIDevice").map(\.id)
        guard let index = records.firstIndex(where: { parents.contains($0.id) }) else { return }
        // An accelerator service means a driver is running, even if it does not name its bundle.
        let bundleID = Registry.property("CFBundleIdentifier", of: accelerator) as? String
        records[index].driver = DriverInfo(bundleID: bundleID ?? Registry.className(of: accelerator),
                                           version: bundleID.flatMap(kextVersion))
        records[index].driverVRAMBytes = PCIInfo.integer(Registry.property("VRAM,totalMB", of: accelerator))
            .map { UInt64($0) << 20 }
    }

    private static func attach(_ device: MTLDevice, to records: inout [GPURecord]) {
        let info = MetalInfo(device)
        var parents = [device.registryID]
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(device.registryID))
        if service != 0 {
            parents += Registry.ancestors(of: service, conformingTo: "IOPCIDevice").map(\.id)
            IOObjectRelease(service)
        }
        if let index = records.firstIndex(where: { parents.contains($0.id) }) {
            records[index].metal = info
        } else {
            // Virtual machines expose a Metal device with no PCI card behind it.
            records.append(GPURecord(id: device.registryID, metal: info))
        }
    }

    private static func attachOpenCL(to records: inout [GPURecord]) {
        for device in OpenCLDevice.all() {
            // Apple names OpenCL GPUs "<Metal name> Compute Engine".
            guard let index = records.firstIndex(where: { record in
                record.openCLVersion == nil && record.metal.map { device.name.hasPrefix($0.name) } == true
            }) else { continue }
            records[index].openCLVersion = device.version
        }
    }

    private static func kextVersion(_ bundleID: String) -> String? {
        let info = KextManagerCopyLoadedKextInfo([bundleID] as CFArray, ["CFBundleVersion"] as CFArray)?
            .takeRetainedValue() as? [String: [String: Any]]
        return info?[bundleID]?["CFBundleVersion"] as? String
    }
}

extension MetalInfo {
    init(_ device: MTLDevice) {
        let known: [(MTLGPUFamily, String)] = [
            (.common1, "Common 1"), (.common2, "Common 2"), (.common3, "Common 3"),
            (.mac2, "Mac 2"), (.metal3, "Metal 3"), (.metal4, "Metal 4"),
        ]
        let supported = known.filter { device.supportsFamily($0.0) }.map(\.1)
        self.init(
            name: device.name,
            registryID: device.registryID,
            families: supported,
            version: supported.contains("Metal 4") ? "Metal 4" : supported.contains("Metal 3") ? "Metal 3" : "Metal",
            supportsRayTracing: device.supportsRaytracing,
            supportsMeshShaders: supported.contains("Metal 3"),
            workingSetBytes: device.recommendedMaxWorkingSetSize,
            maxBufferBytes: UInt64(device.maxBufferLength),
            isRemovable: device.isRemovable, isLowPower: device.isLowPower, hasUnifiedMemory: device.hasUnifiedMemory
        )
    }
}

private struct OpenCLDevice {
    let name, version: String

    static func all() -> [OpenCLDevice] {
        var platform: cl_platform_id?
        var count: cl_uint = 0
        let gpu = cl_device_type(CL_DEVICE_TYPE_GPU)
        guard clGetPlatformIDs(1, &platform, nil) == CL_SUCCESS,
              clGetDeviceIDs(platform, gpu, 0, nil, &count) == CL_SUCCESS, count > 0 else { return [] }
        var devices = [cl_device_id?](repeating: nil, count: Int(count))
        guard clGetDeviceIDs(platform, gpu, count, &devices, nil) == CL_SUCCESS else { return [] }
        return devices.compactMap { device in
            guard let name = text(device, CL_DEVICE_NAME), let version = text(device, CL_DEVICE_VERSION) else { return nil }
            return OpenCLDevice(name: name, version: version)
        }
    }

    private static func text(_ device: cl_device_id?, _ key: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 256)
        guard clGetDeviceInfo(device, cl_device_info(key), buffer.count, &buffer, nil) == CL_SUCCESS else { return nil }
        return String(cString: buffer).trimmingCharacters(in: .whitespaces)
    }
}

extension SystemInfo {
    public static func current() -> SystemInfo {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let patch = version.patchVersion == 0 ? "" : ".\(version.patchVersion)"
        #if arch(x86_64)
        let architecture = "x86_64"
        #else
        let architecture = "arm64"
        #endif
        let codecs: [(String, CMVideoCodecType)] = [
            ("H.264", kCMVideoCodecType_H264), ("HEVC", kCMVideoCodecType_HEVC),
            ("VP9", kCMVideoCodecType_VP9), ("AV1", kCMVideoCodecType_AV1),
        ]
        let moltenVK = ["/usr/local/lib/libMoltenVK.dylib", "/opt/homebrew/lib/libMoltenVK.dylib"]
        return SystemInfo(
            osVersion: "\(version.majorVersion).\(version.minorVersion)\(patch)",
            osBuild: sysctl("kern.osversion") ?? "Unknown",
            model: sysctl("hw.model") ?? "Unknown",
            cpu: sysctl("machdep.cpu.brand_string") ?? "Unknown",
            architecture: architecture,
            hardwareDecoders: Dictionary(uniqueKeysWithValues: codecs.map { ($0.0, VTIsHardwareDecodeSupported($0.1)) }),
            moltenVKInstalled: moltenVK.contains { FileManager.default.fileExists(atPath: $0) }
        )
    }

    private static func sysctl(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }
}
