import CHardware
import Foundation
import IOKit

public enum SensorKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case temperature = "GPU Temperature", hotspot = "GPU Hotspot"
    case coreClock = "GPU Core Clock", memoryClock = "GPU Memory Clock"
    case load = "GPU Load", memoryControllerLoad = "Memory Controller Load"
    case vramUsed = "Memory Used", vramFree = "Memory Free"
    case power = "GPU Power", fanSpeed = "Fan Speed", fanPercent = "Fan Speed (%)"
    case voltage = "GPU Voltage", performanceState = "Performance State"

    public var id: String { rawValue }

    public var unit: String {
        switch self {
        case .temperature, .hotspot: "°C"
        case .coreClock, .memoryClock: "MHz"
        case .load, .memoryControllerLoad, .fanPercent: "%"
        case .vramUsed, .vramFree: "MB"
        case .power: "W"
        case .fanSpeed: "RPM"
        case .voltage: "V"
        case .performanceState: ""
        }
    }

    public func format(_ value: Double) -> String {
        let digits = self == .voltage ? 3 : self == .temperature || self == .hotspot || self == .power ? 1 : 0
        return String(format: "%.\(digits)f", value) + (unit.isEmpty ? "" : " \(unit)")
    }

    public var unavailableReason: String {
        switch self {
        case .hotspot, .memoryControllerLoad, .voltage, .performanceState:
            "No macOS graphics driver is known to report this sensor."
        default: "Neither the graphics driver nor the SMC reports this sensor for this card."
        }
    }
}

public typealias SensorValues = [SensorKind: Double]

/// One place readings can come from. Add a type here to support another driver or chip.
public protocol SensorSource: AnyObject {
    var name: String { get }
    func read() -> SensorValues
}

/// `PerformanceStatistics`, which Metal-era drivers publish on their IOAccelerator service. The
/// key names below are those of AMDRadeonX6000 and match drivers that follow Apple's convention.
public final class DriverSensorSource: SensorSource {
    public let name = "Graphics driver"
    private let service: io_service_t

    public init?(pciID: UInt64) {
        var match: io_service_t = 0
        for candidate in Registry.services(matching: "IOAccelerator") {
            if match == 0, Registry.ancestors(of: candidate, conformingTo: "IOPCIDevice").contains(where: { $0.id == pciID }) {
                match = candidate
            } else {
                IOObjectRelease(candidate)
            }
        }
        guard match != 0 else { return nil }
        service = match
    }

    deinit { IOObjectRelease(service) }

    public func read() -> SensorValues {
        Self.parse(Registry.property("PerformanceStatistics", of: service) as? [String: Any] ?? [:])
    }

    public static func parse(_ statistics: [String: Any]) -> SensorValues {
        func number(_ keys: String...) -> Double? {
            for key in keys { if let value = statistics[key] as? NSNumber { return value.doubleValue } }
            return nil
        }
        var values: SensorValues = [:]
        values[.load] = number("Device Utilization %", "GPU Activity(%)").map { min(max($0, 0), 100) }
        values[.vramUsed] = number("vramUsedBytes", "inUseVidMemoryBytes").map { $0 / 1_048_576 }
        values[.vramFree] = number("vramFreeBytes").map { $0 / 1_048_576 }

        // While a card sleeps the driver publishes zero for every physical sensor. A working GPU is
        // never at 0 °C, so a zero temperature means the whole group is absent, not cold.
        if let temperature = number("Temperature(C)"), temperature > 0 {
            values[.temperature] = temperature
            values[.fanSpeed] = number("Fan Speed(RPM)")
            values[.fanPercent] = number("Fan Speed(%)")
        }
        // Clocks and power are never zero on a running card either; fans legitimately stop.
        for (kind, key) in [(SensorKind.coreClock, "Core Clock(MHz)"), (.memoryClock, "Memory Clock(MHz)"), (.power, "Total Power(W)")] {
            if let value = number(key), value > 0 { values[kind] = value }
        }
        return values
    }
}

/// Apple's SMC, or VirtualSMC with a GPU plug-in. Keys describe "the" GPU, so this source is only
/// used on Macs with a single discrete card.
public final class SMCSensorSource: SensorSource {
    public let name = "SMC"
    private var connection: UInt32 = 0
    private let candidates: [(SensorKind, [String])] = [
        (.temperature, ["TGDD", "TG0D", "TG0P"]),   // die (plug-in), die, proximity
        (.power, ["PG0R"]),
    ]

    public init?() { guard smc_open(&connection) == 0 else { return nil } }
    deinit { smc_close(connection) }

    public func read() -> SensorValues {
        var values: SensorValues = [:]
        for (kind, keys) in candidates {
            values[kind] = keys.lazy.compactMap(self.value(for:)).first { $0 > 0 && $0 < (kind == .temperature ? 130 : 1000) }
        }
        return values
    }

    private func value(for key: String) -> Double? {
        var raw = SMCValue()
        guard smc_read(connection, key, &raw) == 0 else { return nil }
        let bytes = withUnsafeBytes(of: raw.bytes) { Array($0.prefix(Int(raw.size))) }
        return Self.decode(type: raw.type, bytes: bytes)
    }

    /// Decodes 'flt ' (little-endian float) and the big-endian fixed-point types 'spXY' and 'fpXY',
    /// where Y is the number of fraction bits in hexadecimal.
    public static func decode(type: UInt32, bytes: [UInt8]) -> Double? {
        let code = (0..<4).map { UInt8(truncatingIfNeeded: type >> UInt32(24 - $0 * 8)) }
        let text = String(decoding: code, as: UTF8.self)
        if text == "flt ", bytes.count == 4 {
            let bits = bytes.reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            let value = Double(Float(bitPattern: bits))
            return value.isFinite ? value : nil
        }
        guard bytes.count == 2, text.hasPrefix("sp") || text.hasPrefix("fp"),
              let fraction = text.last?.hexDigitValue else { return nil }
        let word = UInt16(bytes[0]) << 8 | UInt16(bytes[1])
        let number = text.hasPrefix("sp") ? Double(Int16(bitPattern: word)) : Double(word)
        return number / Double(1 << fraction)
    }
}

/// The optional MacGPUZProbe kext, the only route to a temperature for an NVIDIA card that has no
/// macOS driver. The kext publishes a raw register; decoding happens here.
public final class NVIDIAProbeSensorSource: SensorSource {
    public let name = "MacGPUZProbe"
    private let service: io_service_t

    public init?(pciID: UInt64) {
        var match: io_service_t = 0
        for candidate in Registry.services(matching: "MacGPUZProbe") {
            if match == 0, Registry.ancestors(of: candidate, conformingTo: "IOPCIDevice").first?.id == pciID {
                match = candidate
            } else {
                IOObjectRelease(candidate)
            }
        }
        guard match != 0 else { return nil }
        service = match
    }

    deinit { IOObjectRelease(service) }

    /// Fetching the full property table is what makes the kext take a fresh reading.
    public func read() -> SensorValues { Self.parse(Registry.properties(of: service)) }

    public static func parse(_ properties: [String: Any]) -> SensorValues {
        guard let raw = (properties["TSensorRaw"] as? NSNumber)?.uint32Value,
              let chipset = (properties["Chipset"] as? NSNumber)?.uint32Value, nv_tsensor_supported(chipset) else { return [:] }
        var millidegrees: Int32 = 0
        guard nv_tsensor_decode(raw, &millidegrees), (1..<130_000).contains(millidegrees) else { return [:] }
        return [.temperature: Double(millidegrees) / 1000]
    }
}

public enum SensorSources {
    public static func all(for gpu: GPURecord, among gpus: [GPURecord]) -> [SensorSource] {
        guard gpu.pci != nil else { return [] }
        var sources: [SensorSource] = []
        if let driver = DriverSensorSource(pciID: gpu.id) { sources.append(driver) }
        if gpu.vendor == .nvidia, let probe = NVIDIAProbeSensorSource(pciID: gpu.id) { sources.append(probe) }
        let discrete = gpus.filter { $0.vendor == .amd || $0.vendor == .nvidia }
        if discrete.count == 1, discrete[0].id == gpu.id, let smc = SMCSensorSource() { sources.append(smc) }
        return sources
    }

    /// Merges sources in order: the first one to report a sensor wins.
    public static func sample(_ sources: [SensorSource]) -> SensorSample {
        var sample = SensorSample(date: Date(), values: [:], origins: [:])
        for source in sources {
            for (kind, value) in source.read() where sample.values[kind] == nil {
                sample.values[kind] = value
                sample.origins[kind] = source.name
            }
        }
        return sample
    }
}

public struct SensorSample: Sendable {
    public let date: Date
    public var values: SensorValues
    public var origins: [SensorKind: String]
    public init(date: Date, values: SensorValues, origins: [SensorKind: String]) {
        self.date = date; self.values = values; self.origins = origins
    }
}

/// Recent samples for the graphs, plus running statistics since the last reset.
public struct SensorHistory: Sendable {
    public struct Statistics: Equatable, Sendable {
        public private(set) var current, minimum, maximum: Double
        private var total: Double
        private var count: Double
        public var average: Double { total / count }

        init(_ value: Double) { current = value; minimum = value; maximum = value; total = value; count = 1 }
        mutating func add(_ value: Double) {
            current = value
            minimum = min(minimum, value)
            maximum = max(maximum, value)
            total += value
            count += 1
        }
    }

    public let capacity: Int
    public private(set) var samples: [SensorSample] = []
    public private(set) var statistics: [SensorKind: Statistics] = [:]

    public init(capacity: Int = 300) { self.capacity = capacity }

    public mutating func append(_ sample: SensorSample) {
        if samples.count == capacity { samples.removeFirst() }
        samples.append(sample)
        for (kind, value) in sample.values {
            if statistics[kind] == nil { statistics[kind] = Statistics(value) } else { statistics[kind]?.add(value) }
        }
    }

    public mutating func resetStatistics() {
        statistics = [:]
        for (kind, value) in samples.last?.values ?? [:] { statistics[kind] = Statistics(value) }
    }

    /// nil entries are gaps, drawn as breaks in the line.
    public func series(_ kind: SensorKind) -> [Double?] { samples.map { $0.values[kind] } }
}
