import CHardware
import Foundation
import Testing
@testable import GPUCore

@Suite struct PCITests {
    @Test func decodesLinkRegisters() {
        #expect(PCILink(register: 0x1104)?.generation == 4)
        #expect(PCILink(register: 0x1104)?.width == 16)
        #expect(PCILink(register: 0) == nil)
    }

    @Test func usesSlotLinkBehindRadeonSwitch() throws {
        let sheet = SpecSheetBuilder.build(SampleData.amd.gpus[0], system: SampleData.amd.system)
        #expect(sheet[.busInterface].value == "PCIe 4.0 ×16 @ ×16 3.0")
    }

    @Test func findsUEFIImage() {
        func image(code: UInt8, last: Bool) -> [UInt8] {
            var bytes = [UInt8](repeating: 0, count: 512)
            bytes[0] = 0x55; bytes[1] = 0xaa; bytes[0x18] = 0x20
            bytes.replaceSubrange(0x20..<0x24, with: Array("PCIR".utf8))
            bytes[0x30] = 1; bytes[0x34] = code; bytes[0x35] = last ? 0x80 : 0
            return bytes
        }
        #expect(OptionROM.hasUEFI(Data(image(code: 0, last: false) + image(code: 3, last: true))) == true)
        #expect(OptionROM.hasUEFI(Data(image(code: 0, last: true))) == false)
        #expect(OptionROM.hasUEFI(Data(image(code: 0, last: false))) == nil, "a truncated ROM proves nothing")
        #expect(OptionROM.hasUEFI(Data([1, 2, 3])) == nil)
    }
}

@Suite struct ReferenceTests {
    @Test func identifiesCards() {
        #expect(ReferenceDatabase.identity(vendor: 0x10de, device: 0x2531) == .init(chip: "GA106", names: "RTX A2000"))
        #expect(ReferenceDatabase.identity(vendor: 0x1002, device: 0x73bf)?.isAmbiguous == true)
        #expect(ReferenceDatabase.identity(vendor: 0x1234, device: 1) == nil)
    }

    @Test func matchesPublishedA2000Figures() throws {
        let sheet = SpecSheetBuilder.build(SampleData.nvidia.gpus[0], system: SampleData.nvidia.system)
        #expect(sheet[.name].value == "NVIDIA RTX A2000")
        #expect(sheet[.pixelFillrate].value == "57.6 GPixel/s")
        #expect(sheet[.textureFillrate].value == "124.8 GTexel/s")
        #expect(sheet[.bandwidth].value == "288.0 GB/s")
        #expect(sheet[.defaultMemoryClock].value == "1500 MHz")
        #expect(sheet[.memorySize].source == .reference)
    }

    @Test func boardLookupIsExact() {
        #expect(ReferenceDatabase.board(named: "AMD Radeon RX 6800 XT")?.shaders == 4608)
        #expect(ReferenceDatabase.board(named: "Radeon RX 6800/6800 XT / 6900 XT") == nil)
        #expect(ReferenceDatabase.board(named: "NVIDIA GeForce RTX 3080")?.bandwidth == 760)
    }
}

@Suite struct CapabilityTests {
    @Test func cardWithoutDriverClaimsNothing() {
        let sheet = SpecSheetBuilder.build(SampleData.nvidia.gpus[0], system: SampleData.nvidia.system)
        #expect(!sheet.capabilities.isEmpty)
        #expect(sheet.capabilities.allSatisfy { $0.supported == false })
        #expect(sheet[.driver].source == .unavailable)
    }

    @Test func vulkanNeedsMoltenVK() {
        let gpu = SampleData.amd.gpus[0]
        var system = SampleData.amd.system
        func vulkan() -> Bool? { SpecSheetBuilder.capabilities(gpu, system).first { $0.name.hasPrefix("Vulkan") }?.supported }
        #expect(vulkan() == false)
        system.moltenVKInstalled = true
        #expect(vulkan() == true)
    }
}

@Suite struct SensorTests {
    @Test func parsesDriverStatistics() {
        let values = DriverSensorSource.parse(["Temperature(C)": 61, "Fan Speed(RPM)": 0, "Core Clock(MHz)": 2100,
                                               "Device Utilization %": 140, "vramUsedBytes": 2_097_152])
        #expect(values == [.temperature: 61, .fanSpeed: 0, .coreClock: 2100, .load: 100, .vramUsed: 2])
    }

    @Test func treatsSleepingCardAsUnavailable() {
        let values = DriverSensorSource.parse(["Temperature(C)": 0, "Fan Speed(RPM)": 0, "Core Clock(MHz)": 0, "Total Power(W)": 0, "GPU Activity(%)": 0])
        #expect(values == [.load: 0])
    }

    @Test func decodesSMCTypes() {
        #expect(SMCSensorSource.decode(type: 0x73703738, bytes: [0x2d, 0x80]) == 45.5)      // sp78
        #expect(SMCSensorSource.decode(type: 0x666c7420, bytes: [0, 0, 0x36, 0x42]) == 45.5) // flt
        #expect(SMCSensorSource.decode(type: 0x75693136, bytes: [0, 1]) == nil)              // ui16
    }

    @Test func decodesOnlyConfirmedNVIDIAChips() {
        #expect(NVIDIAProbeSensorSource.parse(["Chipset": 0x166, "TSensorRaw": 0x2000_2d80]) == [.temperature: 45.5])
        #expect(NVIDIAProbeSensorSource.parse(["Chipset": 0x176, "TSensorRaw": 0x2000_2d80]).isEmpty)
        #expect(NVIDIAProbeSensorSource.parse(["Chipset": 0x166, "TSensorRaw": 0x2d80]).isEmpty)
        #expect(NVIDIAProbeSensorSource.parse(["Chipset": 0x166, "TSensorRaw": UInt32.max]).isEmpty)
    }

    @Test func historyKeepsStatisticsAfterSamplesExpire() {
        var history = SensorHistory(capacity: 2)
        for value in [10.0, 40, 20, 30] { history.append(.init(date: .now, values: [.load: value], origins: [:])) }
        #expect(history.samples.count == 2)
        #expect(history.statistics[.load]?.minimum == 10)
        #expect(history.statistics[.load]?.maximum == 40)
        #expect(history.statistics[.load]?.average == 25)
        history.resetStatistics()
        #expect(history.statistics[.load]?.minimum == 30)
    }
}

@Suite struct ReportTests {
    private func report(_ sample: SampleData) -> Report {
        Report(version: "test", sheet: SpecSheetBuilder.build(sample.gpus[0], system: sample.system), system: sample.system,
               sample: SensorSources.sample(sample.sources(for: sample.gpus[0])), isSampleData: true)
    }

    @Test func marksSampleAndMissingData() throws {
        let text = try report(.nvidia).render(.txt)
        #expect(text.contains("SAMPLE DATA"))
        #expect(text.contains("GPU Temperature           Not available"))
    }

    @Test func jsonIsValid() throws {
        let object = try JSONSerialization.jsonObject(with: Data(report(.amd).render(.json).utf8)) as? [String: Any]
        #expect((object?["sensors"] as? [Any])?.count == SensorKind.allCases.count)
    }

    @Test func csvQuotesCommas() {
        #expect(CSV.line(["a,b", "say \"x\""]) == "\"a,b\",\"say \"\"x\"\"\"")
    }
}

@Suite struct LiveMachineTests {
    /// Runs against whatever the test Mac has. It must not crash, and must find a Metal or PCI GPU if one exists.
    @Test func scansThisMac() {
        let system = SystemInfo.current()
        #expect(system.osVersion.hasPrefix("26."))
        #expect(!system.osBuild.isEmpty)
        for gpu in HardwareScanner.scan() {
            let sheet = SpecSheetBuilder.build(gpu, system: system)
            #expect(sheet[.name].value != nil)
            // Metal cannot work without a driver, so the two findings must agree.
            if gpu.pci != nil, gpu.metal != nil { #expect(sheet[.driver].value != nil) }
        }
    }
}
