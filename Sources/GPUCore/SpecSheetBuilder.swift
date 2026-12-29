import Foundation

/// Turns a detected GPU into display fields. Pure, so it is covered by unit tests.
public enum SpecSheetBuilder {
    public static func build(_ gpu: GPURecord, system: SystemInfo) -> SpecSheet {
        var sheet = SpecSheet()
        let identity = gpu.pci.flatMap { ReferenceDatabase.identity(vendor: $0.vendorID, device: $0.deviceID) }
        let name = displayName(gpu, identity)
        sheet[.name] = name
        addIdentity(gpu, identity, to: &sheet)

        // Published figures need an exact model. A name shared by several boards never qualifies.
        let board = name.value.flatMap(ReferenceDatabase.board(named:))
        addSpecifications(board, vendor: gpu.vendor, to: &sheet)
        addMemory(gpu, board, to: &sheet)
        addBus(gpu.pci, to: &sheet)
        addDriver(gpu, system, to: &sheet)
        sheet.capabilities = capabilities(gpu, system)
        return sheet
    }

    private static func displayName(_ gpu: GPURecord, _ identity: ReferenceDatabase.Identity?) -> Field {
        if let metal = gpu.metal { return Field(metal.name, .driver) }
        if let identity, !identity.names.isEmpty {
            let vendor = gpu.vendor.map { $0.name + " " } ?? ""
            let note = identity.isAmbiguous ? "Several models share this device ID, so exact specifications are not shown." : nil
            return Field(vendor + identity.names, .reference, note: note)
        }
        return Field(gpu.pci?.model, .macOS)
    }

    private static func addIdentity(_ gpu: GPURecord, _ identity: ReferenceDatabase.Identity?, to sheet: inout SpecSheet) {
        sheet[.vendor] = Field(gpu.vendor?.name, .hardware)
        if let identity {
            let chip = ReferenceDatabase.chip(identity.chip)
            sheet[.chip] = Field(identity.chip, .reference)
            sheet[.architecture] = Field(chip?.architecture, .reference)
            sheet[.process] = Field(chip?.process, .reference)
            sheet[.dieSize] = Field(chip?.dieSize.map { "\(number($0)) mm²" }, .reference)
            sheet[.transistors] = Field(chip?.transistors.map { "\(number($0)) B" }, .reference)
        }
        guard let pci = gpu.pci else { return }
        sheet[.deviceID] = Field("\(hex(pci.vendorID)) \(hex(pci.deviceID))", .hardware)
        sheet[.subsystemID] = pci.subsystemVendorID == 0
            ? .missing() : Field("\(hex(pci.subsystemVendorID)) \(hex(pci.subsystemID))", .hardware)
        sheet[.subvendor] = pci.subsystemVendorID == 0
            ? .missing() : Field(subsystemVendorName(pci.subsystemVendorID) ?? hex(pci.subsystemVendorID), .hardware)
        sheet[.revision] = Field(String(format: "%02X", pci.revision), .hardware)
        sheet[.classCode] = Field(String(format: "%06X", pci.classCode), .hardware)
        sheet[.location] = Field(pci.location, .macOS)
        sheet[.biosVersion] = Field(pci.firmwareVersion, .hardware, note: "Published only by a loaded graphics driver.")
        if let uefi = pci.firmwareImage.flatMap(OptionROM.hasUEFI) {
            sheet[.uefi] = Field(uefi ? "Yes" : "No", .hardware)
        } else {
            sheet[.uefi] = .missing("The complete card firmware is not exposed.")
        }
    }

    private static func addSpecifications(_ board: BoardSpec?, vendor: Vendor?, to sheet: inout SpecSheet) {
        guard let board else { return }
        let unit = vendor == .nvidia ? " (CUDA)" : vendor == .amd ? " (Stream)" : ""
        sheet[.releaseDate] = Field(board.release, .reference)
        sheet[.shaders] = Field("\(board.shaders)\(unit)", .reference)
        sheet[.rops] = Field("\(board.rops)", .reference)
        sheet[.tmus] = Field("\(board.tmus)", .reference)
        sheet[.rayUnits] = Field(board.rayUnits.map(String.init), .reference)
        sheet[.tensorCores] = Field(board.tensorCores.map(String.init), .reference)
        sheet[.defaultClock] = Field(board.baseClock.map { "\($0) MHz" }, .reference)
        sheet[.boostClock] = Field(board.boostClock.map { "\($0) MHz" }, .reference)
        sheet[.defaultMemoryClock] = Field(board.memoryClock.map { "\(Int($0.rounded())) MHz" }, .reference)
        if let boost = board.boostClock {
            let note = "Units × published boost clock."
            sheet[.pixelFillrate] = Field(rate(board.rops * boost, "GPixel/s"), .calculated, note: note)
            sheet[.textureFillrate] = Field(rate(board.tmus * boost, "GTexel/s"), .calculated, note: note)
        }
    }

    private static func addMemory(_ gpu: GPURecord, _ board: BoardSpec?, to sheet: inout SpecSheet) {
        if let bytes = gpu.pci?.vramBytes ?? gpu.driverVRAMBytes, bytes > 0 {
            sheet[.memorySize] = Field(memory(bytes), .driver)
        } else {
            sheet[.memorySize] = Field(board?.memoryGB.map { "\($0) GB" }, .reference)
        }
        guard let board else { return }
        sheet[.memoryType] = Field(board.memoryType, .reference)
        sheet[.busWidth] = Field("\(board.busWidth)-bit", .reference)
        sheet[.memorySpeed] = Field(board.memorySpeed.map { "\($0) MT/s" }, .reference)
        sheet[.bandwidth] = Field(board.bandwidth.map { String(format: "%.1f GB/s", $0) }, .calculated)
    }

    private static func addBus(_ pci: PCIInfo?, to sheet: inout SpecSheet) {
        func text(_ link: PCILink) -> String { "PCIe \(link.generation).0 ×\(link.width)" }
        let note = "Link recorded by macOS when the card was detected. Cards lower the link speed when idle."
        switch (pci?.linkCapability, pci?.linkStatus) {
        case let (max?, now?): sheet[.busInterface] = Field("\(text(max)) @ ×\(now.width) \(now.generation).0", .hardware, note: note)
        case let (max?, nil): sheet[.busInterface] = Field(text(max), .hardware, note: "Maximum. The current link was not reported.")
        default: break
        }
    }

    private static func addDriver(_ gpu: GPURecord, _ system: SystemInfo, to sheet: inout SpecSheet) {
        if let driver = gpu.driver {
            sheet[.driver] = Field(driver.version.map { "\($0) (macOS \(system.osVersion))" } ?? "macOS \(system.osVersion)", .driver)
            sheet[.driverBundle] = Field(driver.bundleID, .driver)
        } else if gpu.pci != nil {
            sheet[.driver] = .missing("macOS \(system.osVersion) has not loaded a graphics driver for this card.")
        }
        sheet[.metalSupport] = gpu.metal.map { Field($0.version, .driver) } ?? .missing("No Metal driver is loaded for this card.")
    }

    static func capabilities(_ gpu: GPURecord, _ system: SystemInfo) -> [Capability] {
        let metal = gpu.metal
        let noDriver = "Needs a Metal driver, and none is loaded for this card."
        var result = [
            Capability(group: .computing, name: "Metal", supported: metal != nil, note: metal?.families.joined(separator: ", ") ?? noDriver),
            Capability(group: .computing, name: "OpenCL", supported: gpu.openCLVersion != nil,
                       note: gpu.openCLVersion ?? "No OpenCL device was found for this card."),
            Capability(group: .computing, name: "Vulkan (MoltenVK)", supported: metal != nil && system.moltenVKInstalled,
                       note: metal == nil ? noDriver : system.moltenVKInstalled
                           ? "Translated to Metal by MoltenVK. macOS has no native Vulkan."
                           : "MoltenVK is not installed. macOS has no native Vulkan."),
        ]
        if gpu.vendor == .nvidia {
            result.append(Capability(group: .computing, name: "CUDA", supported: false, note: "NVIDIA does not ship CUDA for this version of macOS."))
        }
        result += [
            Capability(group: .graphics, name: "Ray Tracing API", supported: metal?.supportsRayTracing ?? false,
                       note: metal == nil ? noDriver : "Metal ray tracing. macOS does not say whether dedicated hardware is used."),
            Capability(group: .graphics, name: "Mesh Shaders", supported: metal?.supportsMeshShaders ?? false,
                       note: metal == nil ? noDriver : "Part of the Metal 3 GPU family."),
            Capability(group: .graphics, name: "Tessellation", supported: metal?.families.contains("Mac 2") ?? false,
                       note: metal == nil ? noDriver : "Part of the Mac 2 GPU family."),
            Capability(group: .graphics, name: "Compute Shaders", supported: metal != nil, note: metal == nil ? noDriver : "Available on every Metal device."),
        ]
        for codec in ["H.264", "HEVC", "VP9", "AV1"] {
            result.append(Capability(group: .video, name: codec, supported: metal != nil && system.hardwareDecoders[codec] == true,
                                     note: metal == nil ? noDriver : "Reported by VideoToolbox for this Mac as a whole, not per GPU."))
        }
        return result
    }

    static func hex(_ value: UInt16) -> String { String(format: "%04X", value) }
    static func number(_ value: Double) -> String { String(format: "%g", value) }
    private static func rate(_ megaUnits: Int, _ unit: String) -> String { String(format: "%.1f %@", Double(megaUnits) / 1000, unit) }

    public static func memory(_ bytes: UInt64) -> String {
        let megabytes = bytes >> 20
        return megabytes >= 1024 && megabytes % 1024 == 0 ? "\(megabytes / 1024) GB" : "\(megabytes) MB"
    }
}
