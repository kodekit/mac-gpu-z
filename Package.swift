// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacGPUZ",
    platforms: [.macOS("26.0")],
    targets: [
        // Plain C: the SMC wire format and the NVIDIA register decoder shared with the kext.
        .target(name: "CHardware"),
        // Detection, sensors, reference data and reports. No UI, so it can be tested alone.
        .target(
            name: "GPUCore",
            dependencies: ["CHardware"],
            linkerSettings: [
                .linkedFramework("IOKit"), .linkedFramework("Metal"),
                .linkedFramework("OpenCL"), .linkedFramework("VideoToolbox"),
            ]
        ),
        .executableTarget(name: "MacGPUZ", dependencies: ["GPUCore"]),
        .testTarget(name: "GPUCoreTests", dependencies: ["GPUCore", "CHardware"]),
    ],
    swiftLanguageModes: [.v5]
)
